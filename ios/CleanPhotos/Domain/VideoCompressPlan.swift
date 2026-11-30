import Foundation

enum VideoCompressPreset: String, CaseIterable, Hashable, Sendable {
    case clear
    case compact

    var maxShortSide: Int {
        switch self {
        case .clear: return 1080
        case .compact: return 720
        }
    }

    var maxLongSide: Int {
        switch self {
        case .clear: return 1920
        case .compact: return 1280
        }
    }

    var maxFrameRate: Double {
        switch self {
        case .clear: return 60
        case .compact: return 30
        }
    }

    var hevcBaseBitrate: Double {
        switch self {
        case .clear: return 4_800_000
        case .compact: return 2_200_000
        }
    }

    var h264BaseBitrate: Double {
        switch self {
        case .clear: return 7_500_000
        case .compact: return 3_500_000
        }
    }

    var fileTag: String {
        switch self {
        case .clear: return "1080p"
        case .compact: return "720p"
        }
    }
}

enum VideoCompressCodec: Equatable, Hashable, Sendable {
    case hevc
    case h264
}

enum VideoHdrHandling: Equatable, Hashable, Sendable {
    case none
    case keepHdr
    case toneMapToSdr
}

enum VideoHdrTransfer: Equatable, Hashable, Sendable {
    case sdr
    case hlg
    case pq
}

/// 视频压缩预设、目标码率与收益评估，不依赖 PhotoKit / AVFoundation。
enum VideoCompressPlan {
    static let unknownFrameRate = 30.0
    static let audioBitrate = 160_000
    static let minVideoBitrate = 500_000
    static let headroomBytes: Int64 = 64 * 1024 * 1024
    static let maxOutputSizePercent: Int64 = 85

    private static let hdrBitrateMultiplier = 1.15
    private static let bitrateCapTriggerRatio = 0.80
    private static let bitrateCapTargetRatio = 0.65

    struct Request: Equatable, Sendable {
        var width: Int
        var height: Int
        var framesPerSecond: Double?
        var byteSize: Int64
        var duration: TimeInterval
        var isHdr: Bool = false
        var hdrTransfer: VideoHdrTransfer = .sdr
        var isDolbyVision: Bool = false
        var preset: VideoCompressPreset = .clear
        var supportsHevcEncode: Bool = true
        var supportsHevc10BitHdr: Bool = true
    }

    struct Output: Equatable, Sendable {
        var preset: VideoCompressPreset
        var codec: VideoCompressCodec
        var width: Int
        var height: Int
        var framesPerSecond: Double
        var videoBitrate: Int
        var hdrHandling: VideoHdrHandling
        var hdrTransfer: VideoHdrTransfer
    }

    enum Decision: Equatable, Sendable {
        case proceed(Output)
        case alreadySmall
    }

    struct PresetEstimate: Equatable, Sendable {
        var preset: VideoCompressPreset
        var runnableCount: Int
        var skippedCount: Int
        var totalOriginalBytes: Int64
        var totalEstimatedOutputBytes: Int64
        var knownSizeCount: Int
        var hasToneMapToSdr: Bool
        var usesH264Fallback: Bool

        var estimatedSavedBytes: Int64 {
            max(0, totalOriginalBytes - totalEstimatedOutputBytes)
        }
    }

    struct PreviewSummary: Equatable, Sendable {
        var requestedCount: Int
        var estimates: [VideoCompressPreset: PresetEstimate]
    }

    /// 清理页和批量选中是否给出压缩入口。实况照片和已经在 App 垃圾桶里的不给。
    static func offersEntry(isVideo: Bool, isLivePhoto: Bool, isTrashed: Bool) -> Bool {
        isVideo && !isLivePhoto && !isTrashed
    }

    /// 清理页右上「压缩」跟返回钮一起出现。播放中轻点只抬控件、不打开详情，这时也要出现。
    static func showsReviewPill(
        backVisible: Bool,
        tutorial: Bool,
        offered: Bool,
        runningHere: Bool,
        queuedHere: Bool
    ) -> Bool {
        backVisible && !tutorial && (offered || runningHere || queuedHere)
    }

    static func frameRate(_ playback: Double?, preset: VideoCompressPreset = .clear) -> Double {
        guard let playback, playback > 0, playback.isFinite else { return unknownFrameRate }
        return min(playback, preset.maxFrameRate)
    }

    /// 等比缩小。短边与长边不超过预设框，不放大。宽高向下取偶数，至少 2。
    static func fittedSize(width: Int, height: Int, preset: VideoCompressPreset = .clear) -> (width: Int, height: Int) {
        let w0 = max(width, 1)
        let h0 = max(height, 1)
        let shortSide = min(w0, h0)
        let longSide = max(w0, h0)
        var scale = 1.0
        if shortSide > preset.maxShortSide {
            scale = min(scale, Double(preset.maxShortSide) / Double(shortSide))
        }
        if longSide > preset.maxLongSide {
            scale = min(scale, Double(preset.maxLongSide) / Double(longSide))
        }
        scale = min(scale, 1)
        return (evenDown(Double(w0) * scale), evenDown(Double(h0) * scale))
    }

    static func decide(_ request: Request) -> Decision {
        guard request.width > 0, request.height > 0 else { return .alreadySmall }
        let preset = request.preset
        let (boxW, boxH) = request.width >= request.height
            ? (preset.maxLongSide, preset.maxShortSide)
            : (preset.maxShortSide, preset.maxLongSide)
        let size = fittedSize(width: request.width, height: request.height, preset: preset)
        let sourceFps: Double = {
            if let fps = request.framesPerSecond, fps > 0, fps.isFinite { return fps }
            return unknownFrameRate
        }()
        let outFps = min(sourceFps, preset.maxFrameRate)
        let codec: VideoCompressCodec = request.supportsHevcEncode ? .hevc : .h264
        let hdrHandling: VideoHdrHandling = {
            guard request.isHdr else { return .none }
            if codec == .hevc, request.supportsHevc10BitHdr, !request.isDolbyVision {
                return .keepHdr
            }
            return .toneMapToSdr
        }()

        let bitrate = videoBitrate(
            preset: preset,
            codec: codec,
            hdrHandling: hdrHandling,
            outWidth: size.width,
            outHeight: size.height,
            outFps: outFps,
            byteSize: request.byteSize,
            duration: request.duration
        )

        let inTargetBox = request.width <= boxW && request.height <= boxH && sourceFps <= preset.maxFrameRate + 0.5
        if inTargetBox, request.byteSize > 0, request.duration > 0, request.duration.isFinite {
            let est = estimatedBytes(videoBitrate: bitrate, duration: request.duration)
            if !sizeAccepted(originalBytes: request.byteSize, outputBytes: est) {
                return .alreadySmall
            }
        }

        return .proceed(
            Output(
                preset: preset,
                codec: codec,
                width: size.width,
                height: size.height,
                framesPerSecond: outFps,
                videoBitrate: bitrate,
                hdrHandling: hdrHandling,
                hdrTransfer: hdrHandling == .keepHdr ? request.hdrTransfer : .sdr
            )
        )
    }

    static func previewSummary(requests: [Request]) -> PreviewSummary {
        var estimates: [VideoCompressPreset: PresetEstimate] = [:]
        for preset in VideoCompressPreset.allCases {
            var runnable = 0
            var skipped = 0
            var totalOriginal: Int64 = 0
            var totalEstimated: Int64 = 0
            var knownSizeCount = 0
            var hasToneMap = false
            var usesH264 = false

            for var base in requests {
                base.preset = preset
                switch decide(base) {
                case .proceed(let output):
                    runnable += 1
                    if output.hdrHandling == .toneMapToSdr { hasToneMap = true }
                    if output.codec == .h264 { usesH264 = true }
                    if base.byteSize > 0, base.duration > 0, base.duration.isFinite {
                        knownSizeCount += 1
                        totalOriginal += base.byteSize
                        let est = estimatedBytes(videoBitrate: output.videoBitrate, duration: base.duration)
                        totalEstimated += min(est, base.byteSize)
                    }
                case .alreadySmall:
                    skipped += 1
                }
            }

            estimates[preset] = PresetEstimate(
                preset: preset,
                runnableCount: runnable,
                skippedCount: skipped,
                totalOriginalBytes: totalOriginal,
                totalEstimatedOutputBytes: totalEstimated,
                knownSizeCount: knownSizeCount,
                hasToneMapToSdr: hasToneMap,
                usesH264Fallback: usesH264
            )
        }
        return PreviewSummary(requestedCount: requests.count, estimates: estimates)
    }

    static func videoBitrate(
        preset: VideoCompressPreset = .clear,
        codec: VideoCompressCodec = .hevc,
        hdrHandling: VideoHdrHandling = .none,
        outWidth: Int,
        outHeight: Int,
        outFps: Double,
        byteSize: Int64,
        duration: TimeInterval
    ) -> Int {
        let baseRate = codec == .hevc ? preset.hevcBaseBitrate : preset.h264BaseBitrate
        let refPixels = Double(preset.maxLongSide * preset.maxShortSide)
        let pixelFactor = min(1.0, Double(max(outWidth, 1) * max(outHeight, 1)) / refPixels)
        let fpsFactor = sqrt(max(15.0, outFps) / unknownFrameRate)
        var target = baseRate * pixelFactor * fpsFactor
        if hdrHandling == .keepHdr { target *= hdrBitrateMultiplier }

        if byteSize > 0, duration > 0, duration.isFinite {
            let sourceBitrate = Double(byteSize) * 8.0 / duration
            let audio = Double(audioBitrate)
            if target + audio > sourceBitrate * bitrateCapTriggerRatio {
                target = max(Double(minVideoBitrate), sourceBitrate * bitrateCapTargetRatio - audio)
            }
        }
        return max(minVideoBitrate, Int(target.rounded()))
    }

    /// `abs(输出 - 原时长) > max(500ms, 原时长的 3%)` 时不入库。
    static func durationAccepted(original: TimeInterval, output: TimeInterval) -> Bool {
        guard original > 0, output > 0, original.isFinite, output.isFinite else { return false }
        return abs(output - original) <= max(0.5, original * 0.03)
    }

    /// 成品必须比原片至少小 15%（≤ 原大小 85%）。
    static func sizeAccepted(originalBytes: Int64, outputBytes: Int64) -> Bool {
        guard outputBytes > 0 else { return false }
        if originalBytes <= 0 { return true }
        return outputBytes * 100 <= originalBytes * maxOutputSizePercent
    }

    static func estimatedBytes(videoBitrate: Int, duration: TimeInterval) -> Int64 {
        guard duration > 0, duration.isFinite else { return 0 }
        let bits = (Double(videoBitrate) + Double(audioBitrate)) * duration
        return Int64((bits / 8.0).rounded(.up))
    }

    static func hasRoom(freeBytes: Int64, estimated: Int64) -> Bool {
        freeBytes >= estimated + headroomBytes
    }

    /// `IMG_0001.MOV` → `IMG_0001_1080p.mp4` / `IMG_0001_720p.mp4`。
    static func outputFilename(_ original: String?, preset: VideoCompressPreset = .clear) -> String {
        let trimmed = original?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stem: String
        if trimmed.isEmpty {
            stem = "video"
        } else {
            let ns = trimmed as NSString
            stem = ns.pathExtension.isEmpty ? trimmed : ns.deletingPathExtension
        }
        let base = stem.isEmpty ? "video" : stem
        return "\(base)_\(preset.fileTag).mp4"
    }

    private static func evenDown(_ value: Double) -> Int {
        let floored = Int(value.rounded(.down))
        let even = floored - (floored % 2)
        return max(even, 2)
    }
}

/// preferredTransform 之后再缩进目标宽高。分量与 CGAffineTransform 一致，Domain 不 import CoreGraphics。
struct VideoCompressAffine: Equatable, Sendable {
    var a, b, c, d, tx, ty: Double

    static let identity = VideoCompressAffine(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    func apply(x: Double, y: Double) -> (x: Double, y: Double) {
        (a * x + c * y + tx, b * x + d * y + ty)
    }

    /// 先自己，再 `next`。和 `CGAffineTransform.concatenating` 同一顺序。
    func concatenated(with next: VideoCompressAffine) -> VideoCompressAffine {
        VideoCompressAffine(
            a: next.a * a + next.c * b,
            b: next.b * a + next.d * b,
            c: next.a * c + next.c * d,
            d: next.b * c + next.d * d,
            tx: next.a * tx + next.c * ty + next.tx,
            ty: next.b * tx + next.d * ty + next.ty
        )
    }
}

enum VideoCompressGeometry {
    struct Box: Equatable {
        var x, y, width, height: Double
    }

    static func boundingBox(naturalWidth: Double, naturalHeight: Double, transform: VideoCompressAffine) -> Box {
        let corners = [(0.0, 0.0), (naturalWidth, 0.0), (0.0, naturalHeight), (naturalWidth, naturalHeight)]
        let mapped = corners.map { transform.apply(x: $0.0, y: $0.1) }
        let minX = mapped.map(\.x).min() ?? 0
        let minY = mapped.map(\.y).min() ?? 0
        let maxX = mapped.map(\.x).max() ?? 0
        let maxY = mapped.map(\.y).max() ?? 0
        return Box(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func displaySize(naturalWidth: Double, naturalHeight: Double, transform: VideoCompressAffine) -> (width: Double, height: Double) {
        let box = boundingBox(naturalWidth: naturalWidth, naturalHeight: naturalHeight, transform: transform)
        return (abs(box.width), abs(box.height))
    }

    /// 把轨道自然尺寸经 preferredTransform 摆正，再缩放到输出尺寸。输出原点在左上，不额外旋转。
    static func outputTransform(
        naturalWidth: Double,
        naturalHeight: Double,
        preferred: VideoCompressAffine,
        outWidth: Double,
        outHeight: Double
    ) -> VideoCompressAffine {
        let box = boundingBox(naturalWidth: naturalWidth, naturalHeight: naturalHeight, transform: preferred)
        let dw = abs(box.width)
        let dh = abs(box.height)
        let sx = dw > 0 ? outWidth / dw : 1
        let sy = dh > 0 ? outHeight / dh : 1
        let translated = preferred.concatenated(with: VideoCompressAffine(a: 1, b: 0, c: 0, d: 1, tx: -box.x, ty: -box.y))
        return translated.concatenated(with: VideoCompressAffine(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0))
    }
}
