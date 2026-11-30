import Foundation

enum VideoCompressWriteError: Error, Equatable {
    case unsupported
    case cancelled
    case failed
}

enum VideoCompressFailure: Error, Equatable, Sendable {
    case notOnDevice
    case unsupported
    case alreadySmall
    case notWorthwhile
    case notEnoughSpace
    case durationMismatch
    case cancelled
    case failed
}

struct VideoCompressSource: Equatable, Sendable {
    var id: String
    var creationDate: Date?
    var latitude: Double?
    var longitude: Double?
    var originalFilename: String?
    var appFavorite: Bool
    var systemFavorite: Bool
    var userAlbumIds: [String] = []
}

struct VideoCompressMediaFacts: Equatable, Sendable {
    var width: Int
    var height: Int
    /// 播放帧率。nil 或 ≤0 按 30。
    var framesPerSecond: Double?
    var byteSize: Int64
    var duration: TimeInterval
    var isHdr: Bool = false
    var hdrTransfer: VideoHdrTransfer = .sdr
    var isDolbyVision: Bool = false
    var supportsHevcEncode: Bool = true
    var supportsHevc10BitHdr: Bool = true
}

enum VideoCompressMedia: Equatable, Sendable {
    case notOnDevice
    case unsupported
    case ready(VideoCompressMediaFacts)
}

struct VideoCompressSaveRequest: Equatable, Sendable {
    var fileURL: URL
    var filename: String
    var creationDate: Date?
    var latitude: Double?
    var longitude: Double?
    var systemFavorite: Bool
    var userAlbumIds: [String] = []
}

struct VideoCompressJobOutput: Equatable, Sendable {
    var localIdentifier: String
    var originalBytes: Int64
    var outputBytes: Int64
}

/// 假 writer 能测的编排：通过时长与至少省 15% 空间双校验才入库，成功才收藏、记看过、移入垃圾桶。
enum VideoCompressJob {
    @MainActor
    static func run(
        source: VideoCompressSource,
        media: VideoCompressMedia,
        preset: VideoCompressPreset = .clear,
        freeBytes: Int64,
        makeTemp: () -> URL,
        fileSize: (URL) -> Int64 = { url in
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            return Int64(values?.fileSize ?? 0)
        },
        write: (_ plan: VideoCompressPlan.Output, _ url: URL, _ onProgress: @escaping @Sendable (Double) -> Void) async throws -> TimeInterval,
        save: (VideoCompressSaveRequest) async throws -> String,
        addFavorite: (String) -> Void,
        markSeen: (String) -> Void,
        moveToTrash: (String) -> Void,
        deleteFile: (URL) -> Void,
        isCancelled: () -> Bool,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Result<VideoCompressJobOutput, VideoCompressFailure> {
        if isCancelled() { return .failure(.cancelled) }
        let facts: VideoCompressMediaFacts
        switch media {
        case .notOnDevice:
            return .failure(.notOnDevice)
        case .unsupported:
            return .failure(.unsupported)
        case .ready(let ready):
            facts = ready
        }
        guard facts.duration > 0, facts.duration.isFinite, facts.width > 0, facts.height > 0 else {
            return .failure(.unsupported)
        }
        let decision = VideoCompressPlan.decide(
            VideoCompressPlan.Request(
                width: facts.width,
                height: facts.height,
                framesPerSecond: facts.framesPerSecond,
                byteSize: facts.byteSize,
                duration: facts.duration,
                isHdr: facts.isHdr,
                hdrTransfer: facts.hdrTransfer,
                isDolbyVision: facts.isDolbyVision,
                preset: preset,
                supportsHevcEncode: facts.supportsHevcEncode,
                supportsHevc10BitHdr: facts.supportsHevc10BitHdr
            )
        )
        let plan: VideoCompressPlan.Output
        switch decision {
        case .proceed(let resolved):
            plan = resolved
        case .alreadySmall:
            return .failure(.alreadySmall)
        }

        let estimate = VideoCompressPlan.estimatedBytes(videoBitrate: plan.videoBitrate, duration: facts.duration)
        guard VideoCompressPlan.hasRoom(freeBytes: freeBytes, estimated: estimate) else {
            return .failure(.notEnoughSpace)
        }
        if isCancelled() { return .failure(.cancelled) }

        let url = makeTemp()
        let outputDuration: TimeInterval
        do {
            outputDuration = try await write(plan, url) { fraction in
                onProgress(min(1, max(0, fraction)))
            }
        } catch VideoCompressWriteError.cancelled {
            deleteFile(url)
            return .failure(.cancelled)
        } catch is CancellationError {
            deleteFile(url)
            return .failure(.cancelled)
        } catch VideoCompressWriteError.unsupported {
            deleteFile(url)
            return .failure(.unsupported)
        } catch {
            deleteFile(url)
            return .failure(.failed)
        }
        if isCancelled() {
            deleteFile(url)
            return .failure(.cancelled)
        }
        guard VideoCompressPlan.durationAccepted(original: facts.duration, output: outputDuration) else {
            deleteFile(url)
            return .failure(.durationMismatch)
        }
        let outputBytes = fileSize(url)
        guard outputBytes > 0 else {
            deleteFile(url)
            return .failure(.failed)
        }
        guard VideoCompressPlan.sizeAccepted(originalBytes: facts.byteSize, outputBytes: outputBytes) else {
            deleteFile(url)
            return .failure(.notWorthwhile)
        }
        let request = VideoCompressSaveRequest(
            fileURL: url,
            filename: VideoCompressPlan.outputFilename(source.originalFilename, preset: preset),
            creationDate: source.creationDate,
            latitude: source.latitude,
            longitude: source.longitude,
            systemFavorite: source.systemFavorite,
            userAlbumIds: source.userAlbumIds
        )
        let newId: String
        do {
            newId = try await save(request)
        } catch VideoCompressWriteError.cancelled {
            deleteFile(url)
            return .failure(.cancelled)
        } catch is CancellationError {
            deleteFile(url)
            return .failure(.cancelled)
        } catch {
            deleteFile(url)
            return .failure(.failed)
        }
        deleteFile(url)
        if source.appFavorite { addFavorite(newId) }
        markSeen(newId)
        moveToTrash(source.id)
        let effectiveOrig = facts.byteSize > 0 ? facts.byteSize : outputBytes
        return .success(VideoCompressJobOutput(localIdentifier: newId, originalBytes: effectiveOrig, outputBytes: outputBytes))
    }
}
