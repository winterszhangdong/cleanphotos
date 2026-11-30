import AVFoundation
import Foundation
import Photos
import SwiftUI
import UIKit

private struct CompressQueueKey: EnvironmentKey {
    static let defaultValue: VideoCompressQueue? = nil
}

extension EnvironmentValues {
    var compressQueue: VideoCompressQueue? {
        get { self[CompressQueueKey.self] }
        set { self[CompressQueueKey.self] = newValue }
    }
}

enum CompressOrigin: Equatable, Sendable {
    case review
    case batch
}

enum CompressQueueStatus: Equatable, Sendable {
    case pending
    case running(Int)
    case paused
    case succeeded(createdId: String, originalBytes: Int64, outputBytes: Int64)
    case failed(VideoCompressFailure)
    case cancelled
}

struct CompressQueueEntry: Identifiable, Equatable {
    let id: String
    let photo: PhotoItem
    var filename: String
    var byteSize: Int64
    let preset: VideoCompressPreset
    let origin: CompressOrigin
    var status: CompressQueueStatus
}

struct CompressAdoptionEvent: Equatable {
    let generation: Int
    let sourcePhoto: PhotoItem
    let created: PhotoItem
    let originalBytes: Int64
    let outputBytes: Int64
}

struct CompressCompletionBanner: Equatable {
    let generation: Int
    let isSingle: Bool
    let succeededCount: Int
    let skippedCount: Int
    let totalOriginalBytes: Int64
    let totalOutputBytes: Int64
    let sampleId: String?
    let sourceId: String?

    var savedBytes: Int64 {
        max(0, totalOriginalBytes - totalOutputBytes)
    }
}

struct CompressErrorEvent: Equatable {
    let generation: Int
    let failure: VideoCompressFailure
}

struct CompressConfirmInspection: Equatable {
    var requests: [VideoCompressPlan.Request]
    var summary: VideoCompressPlan.PreviewSummary
    var singleFilename: String?
    var notOnDeviceCount: Int
    var unsupportedCount: Int
}

struct CompressConfirmRequest: Identifiable {
    let id = UUID()
    let photos: [PhotoItem]
    let origin: CompressOrigin
    let scope: UnlockPresentationScope
    let initialFilename: String?
    var inspection: CompressConfirmInspection?
    let onEnqueued: () -> Void
}

/// 全局串行视频压缩队列。离开清理页或切回照片页不中断任务；前台常亮，切后台申请系统窗口，到期保留已完成项并可续传。
@MainActor
final class VideoCompressQueue: ObservableObject {
    /// 确认托盘呈现状态拆出，开关与异步预估更新不触发 `VideoCompressQueue` 订阅者重算。
    @MainActor
    final class ConfirmPresentation: ObservableObject {
        @Published fileprivate(set) var request: CompressConfirmRequest?
    }

    /// 队列抽屉显隐拆出，打开/关闭不广播给底层页面或无关浮层。
    @MainActor
    final class DrawerPresentation: ObservableObject {
        @Published fileprivate(set) var isOpen: Bool = false
    }

    @Published private(set) var entries: [CompressQueueEntry] = []
    @Published private(set) var lastAdoption: CompressAdoptionEvent?
    @Published private(set) var completionBanner: CompressCompletionBanner?
    @Published private(set) var lastError: CompressErrorEvent?

    let confirmPresentation = ConfirmPresentation()
    let drawerPresentation = DrawerPresentation()

    var confirmRequest: CompressConfirmRequest? {
        get { confirmPresentation.request }
        set { confirmPresentation.request = newValue }
    }

    var drawerOpen: Bool {
        get { drawerPresentation.isOpen }
        set { drawerPresentation.isOpen = newValue }
    }

    private weak var library: PhotoLibraryService?
    private var inspectTask: Task<Void, Never>?
    private var workerTask: Task<Void, Never>?
    private var activeCancelFlag: CompressCancelFlag?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var pausedByBackground = false
    private var eventGeneration = 0
    private var focusedReviewPhotoId: String?
    private var adoptedInRunIds: Set<String> = []

    func attach(library: PhotoLibraryService) {
        self.library = library
    }

    var currentEntry: CompressQueueEntry? {
        entries.first {
            if case .running = $0.status { return true }
            return false
        }
    }

    var pendingEntries: [CompressQueueEntry] {
        entries.filter { $0.status == .pending || $0.status == .paused }
    }

    var completedEntries: [CompressQueueEntry] {
        entries.filter {
            switch $0.status {
            case .succeeded, .failed, .cancelled: return true
            case .pending, .running, .paused: return false
            }
        }
    }

    var isRunning: Bool {
        currentEntry != nil || entries.contains { $0.status == .pending }
    }

    var isPaused: Bool {
        !isRunning && entries.contains { $0.status == .paused }
    }

    var showQueuePill: Bool {
        isRunning || isPaused
    }

    var remainingPausedCount: Int {
        entries.filter { $0.status == .paused }.count
    }

    var activeSourceId: String? {
        currentEntry?.id
    }

    var currentPercent: Int {
        guard case .running(let percent) = currentEntry?.status else { return 0 }
        return percent
    }

    var currentIndex: Int {
        if entries.isEmpty { return 0 }
        return max(1, completedEntries.count + (currentEntry != nil ? 1 : 0))
    }

    var totalCount: Int {
        entries.count
    }

    func isQueuedOrRunning(_ photoId: String) -> Bool {
        entries.contains {
            guard $0.id == photoId else { return false }
            switch $0.status {
            case .pending, .running, .paused: return true
            case .succeeded, .failed, .cancelled: return false
            }
        }
    }

    func setReviewFocusedPhoto(_ photoId: String?) {
        focusedReviewPhotoId = photoId
    }

    func markAdoptedInReview(_ sourceId: String) {
        adoptedInRunIds.insert(sourceId)
        if let banner = completionBanner, banner.isSingle, banner.sourceId == sourceId {
            completionBanner = nil
        }
    }

    func dismissBanner() {
        completionBanner = nil
    }

    func dismissError() {
        lastError = nil
    }

    func openDrawer() {
        guard !entries.isEmpty else { return }
        drawerOpen = true
    }

    func closeDrawer() {
        drawerOpen = false
    }

    func presentConfirm(
        photos: [PhotoItem],
        origin: CompressOrigin,
        scope: UnlockPresentationScope,
        onEnqueued: @escaping () -> Void = {}
    ) {
        let candidates = eligibleVideos(from: photos)
        guard !candidates.isEmpty else { return }
        inspectTask?.cancel()
        let initialFilename: String? = candidates.count == 1
            ? AssetSizeCache.shared.cachedInfo(candidates[0].id).flatMap { $0.originalFilename ?? $0.name }
            : nil
        let request = CompressConfirmRequest(
            photos: candidates,
            origin: origin,
            scope: scope,
            initialFilename: initialFilename,
            inspection: nil,
            onEnqueued: onEnqueued
        )
        let requestId = request.id
        confirmRequest = request
        inspectTask = Task.detached(priority: .userInitiated) { [weak self] in
            var requests: [VideoCompressPlan.Request] = []
            var singleFilename: String?
            var notOnDeviceCount = 0
            var unsupportedCount = 0
            for (index, photo) in candidates.enumerated() {
                if Task.isCancelled { return }
                let info = AssetSizeCache.shared.info(for: photo.asset)
                if index == 0, candidates.count == 1 {
                    singleFilename = info.originalFilename ?? info.name
                }
                let loaded = await VideoCompressor.load(photo.asset, byteSize: info.bytes)
                switch loaded {
                case .notOnDevice:
                    notOnDeviceCount += 1
                case .unsupported:
                    unsupportedCount += 1
                case .ready(let facts, _):
                    requests.append(
                        VideoCompressPlan.Request(
                            width: facts.width,
                            height: facts.height,
                            framesPerSecond: facts.framesPerSecond,
                            byteSize: facts.byteSize,
                            duration: facts.duration,
                            isHdr: facts.isHdr,
                            hdrTransfer: facts.hdrTransfer,
                            isDolbyVision: facts.isDolbyVision,
                            preset: .clear,
                            supportsHevcEncode: facts.supportsHevcEncode,
                            supportsHevc10BitHdr: facts.supportsHevc10BitHdr
                        )
                    )
                }
            }
            guard !Task.isCancelled else { return }
            let summary = VideoCompressPlan.previewSummary(requests: requests)
            let inspection = CompressConfirmInspection(
                requests: requests,
                summary: summary,
                singleFilename: singleFilename,
                notOnDeviceCount: notOnDeviceCount,
                unsupportedCount: unsupportedCount
            )
            await MainActor.run {
                guard let self, var current = self.confirmRequest, current.id == requestId else { return }
                current.inspection = inspection
                self.confirmRequest = current
            }
        }
    }

    func hasActiveModal(in scope: UnlockPresentationScope) -> Bool {
        confirmRequest?.scope == scope || drawerOpen
    }

    func dismissConfirm(scope: UnlockPresentationScope) {
        guard confirmRequest?.scope == scope else { return }
        dismissConfirm()
    }

    func dismissConfirm() {
        inspectTask?.cancel()
        inspectTask = nil
        confirmRequest = nil
    }

    func confirmAndEnqueue(preset: VideoCompressPreset) {
        guard let request = confirmRequest else { return }
        confirmRequest = nil
        inspectTask?.cancel()
        inspectTask = nil
        enqueue(photos: request.photos, preset: preset, origin: request.origin)
        request.onEnqueued()
    }

    func enqueue(photos: [PhotoItem], preset: VideoCompressPreset, origin: CompressOrigin) {
        let candidates = eligibleVideos(from: photos)
        guard !candidates.isEmpty else { return }

        let wasIdle = !isRunning && !isPaused
        if wasIdle {
            adoptedInRunIds = []
            entries = []
            completionBanner = nil
        }

        let activeIds = Set(entries.compactMap { entry -> String? in
            switch entry.status {
            case .pending, .running, .paused: return entry.id
            case .succeeded, .failed, .cancelled: return nil
            }
        })
        let fresh = candidates.compactMap { photo -> CompressQueueEntry? in
            guard !activeIds.contains(photo.id) else { return nil }
            let info = AssetSizeCache.shared.cachedInfo(photo.id)
            let name = info?.originalFilename ?? info?.name ?? "Video"
            return CompressQueueEntry(
                id: photo.id,
                photo: photo,
                filename: name,
                byteSize: info?.bytes ?? 0,
                preset: preset,
                origin: origin,
                status: pausedByBackground ? .paused : .pending
            )
        }
        guard !fresh.isEmpty else { return }
        entries.append(contentsOf: fresh)
        lastError = nil

        if !pausedByBackground {
            startWorkerIfNeeded()
        }
    }

    func cancelCurrent() {
        guard let currentId = activeSourceId else { return }
        if workerTask != nil {
            activeCancelFlag?.cancel()
            workerTask?.cancel()
        } else {
            updateStatus(id: currentId, status: .cancelled)
            finishRunIfIdle()
        }
    }

    func removePending(_ photoId: String) {
        entries.removeAll { entry in
            entry.id == photoId && (entry.status == .pending || entry.status == .paused)
        }
        if entries.isEmpty { drawerOpen = false }
        if !isRunning && !isPaused {
            finalizeRun()
        }
    }

    func resumePaused() {
        guard isPaused else { return }
        pausedByBackground = false
        for idx in entries.indices where entries[idx].status == .paused {
            entries[idx].status = .pending
        }
        startWorkerIfNeeded()
    }

    func stopRemaining() {
        pausedByBackground = false
        entries.removeAll { $0.status == .pending || $0.status == .paused }
        drawerOpen = false
        if workerTask != nil {
            activeCancelFlag?.cancel()
            workerTask?.cancel()
        } else {
            finalizeRun()
        }
    }

    // MARK: - Private Worker

    private func eligibleVideos(from photos: [PhotoItem]) -> [PhotoItem] {
        var seen = Set<String>()
        return photos.filter { photo in
            guard seen.insert(photo.id).inserted else { return false }
            let isLive = photo.asset.mediaSubtypes.contains(.photoLive)
            return VideoCompressPlan.offersEntry(isVideo: photo.isVideo, isLivePhoto: isLive, isTrashed: photo.isTrashed)
        }
    }

    private func startWorkerIfNeeded() {
        guard workerTask == nil else { return }
        guard entries.contains(where: { $0.status == .pending }) else {
            finalizeRun()
            return
        }
        pausedByBackground = false
        updateIdleTimer()
        beginBackgroundTask()
        workerTask = Task { @MainActor [weak self] in
            await self?.runQueueLoop()
        }
    }

    private func runQueueLoop() async {
        while !pausedByBackground {
            guard let next = entries.first(where: { $0.status == .pending }) else { break }
            updateStatus(id: next.id, status: .running(0))
            updateIdleTimer()

            let flag = CompressCancelFlag()
            activeCancelFlag = flag
            let outcome = await runSingleEntry(next, flag: flag)
            activeCancelFlag = nil

            if pausedByBackground {
                break
            }
            applyEntryOutcome(entry: next, outcome: outcome)
        }
        workerTask = nil
        if pausedByBackground {
            updateIdleTimer()
            endBackgroundTask()
        } else if !entries.contains(where: { $0.status == .pending }) {
            finalizeRun()
        } else {
            startWorkerIfNeeded()
        }
    }

    private enum SingleOutcome {
        case succeeded(created: PhotoItem, originalBytes: Int64, outputBytes: Int64)
        case failed(VideoCompressFailure)
        case cancelled
    }

    private func runSingleEntry(_ entry: CompressQueueEntry, flag: CompressCancelFlag) async -> SingleOutcome {
        guard let library else { return .failed(.failed) }
        if flag.isCancelled || Task.isCancelled { return .cancelled }

        let photo = entry.photo
        let assetBox = UncheckedBox(photo.asset)
        let prep = await Task.detached(priority: .userInitiated) { () -> (info: AssetSizeCache.Info, albumIds: [String]) in
            let asset = assetBox.value
            let info = AssetSizeCache.shared.info(for: asset)
            let albumIds = VideoCompressor.userAlbumIds(for: asset)
            return (info, albumIds)
        }.value
        if flag.isCancelled || Task.isCancelled { return .cancelled }

        let info = prep.info
        let resolvedName = info.originalFilename ?? info.name
        if entry.byteSize != info.bytes || (resolvedName != nil && entry.filename == "Video") {
            updateEntryMetadata(id: entry.id, filename: resolvedName ?? entry.filename, byteSize: info.bytes)
        }
        let location = photo.asset.location?.coordinate
        let source = VideoCompressSource(
            id: photo.id,
            creationDate: photo.asset.creationDate,
            latitude: location?.latitude,
            longitude: location?.longitude,
            originalFilename: info.originalFilename,
            appFavorite: library.favorites.contains(photo.id),
            systemFavorite: photo.asset.isFavorite,
            userAlbumIds: prep.albumIds
        )
        let loaded = await VideoCompressor.load(photo.asset, byteSize: info.bytes)
        let media: VideoCompressMedia
        let av: AVAsset?
        switch loaded {
        case .notOnDevice:
            media = .notOnDevice
            av = nil
        case .unsupported:
            media = .unsupported
            av = nil
        case .ready(let facts, let asset):
            media = .ready(facts)
            av = asset
        }

        let hold = CreatedAsset()
        let writeMeta = VideoCompressWriteMetadata(
            creationDate: source.creationDate,
            latitude: source.latitude,
            longitude: source.longitude
        )
        let result = await VideoCompressJob.run(
            source: source,
            media: media,
            preset: entry.preset,
            freeBytes: VideoCompressor.freeBytes(),
            makeTemp: { VideoCompressor.makeTempURL() },
            write: { plan, url, progress in
                guard let av else { throw VideoCompressWriteError.unsupported }
                nonisolated(unsafe) let asset = av
                return try await VideoCompressor.write(
                    asset,
                    plan: plan,
                    to: url,
                    metadata: writeMeta,
                    isCancelled: { flag.isCancelled }
                ) { fraction in
                    progress(fraction)
                }
            },
            save: { request in
                let id = try await VideoCompressor.save(request)
                if let created = VideoCompressor.fetch(id) { hold.set(created) }
                return id
            },
            addFavorite: { library.favorites.add([$0]) },
            markSeen: { library.markSeen([$0]) },
            moveToTrash: { _ = library.moveToTrash(ids: [$0], showUndo: false) },
            deleteFile: { VideoCompressor.deleteTemp($0) },
            isCancelled: { flag.isCancelled || Task.isCancelled },
            onProgress: { [weak self] fraction in
                let percent = min(99, max(0, Int((fraction * 100).rounded(.down))))
                Task { @MainActor in
                    self?.updateProgress(id: entry.id, percent: percent)
                }
            }
        )

        switch result {
        case .success(let output):
            guard let asset = hold.take() ?? VideoCompressor.fetch(output.localIdentifier) else {
                return .failed(.failed)
            }
            var item = library.insertCreated(asset)
            item.isFavorite = library.favorites.contains(output.localIdentifier)
            item.isUnseen = !library.seen.seenIds.contains(output.localIdentifier)
            return .succeeded(created: item, originalBytes: output.originalBytes, outputBytes: output.outputBytes)
        case .failure(.cancelled):
            return .cancelled
        case .failure(let failure):
            return .failed(failure)
        }
    }

    private func applyEntryOutcome(entry: CompressQueueEntry, outcome: SingleOutcome) {
        switch outcome {
        case .succeeded(let created, let orig, let out):
            updateStatus(id: entry.id, status: .succeeded(createdId: created.id, originalBytes: orig, outputBytes: out))
            eventGeneration += 1
            lastAdoption = CompressAdoptionEvent(
                generation: eventGeneration,
                sourcePhoto: entry.photo,
                created: created,
                originalBytes: orig,
                outputBytes: out
            )
            if entry.origin == .review && focusedReviewPhotoId == entry.id {
                adoptedInRunIds.insert(entry.id)
            }
        case .cancelled:
            updateStatus(id: entry.id, status: .cancelled)
        case .failed(let failure):
            updateStatus(id: entry.id, status: .failed(failure))
            let isSingleRun = entries.count <= 1
            let shouldEmitImmediateError = isSingleRun || (failure != .alreadySmall && failure != .notWorthwhile)
            if shouldEmitImmediateError {
                eventGeneration += 1
                lastError = CompressErrorEvent(generation: eventGeneration, failure: failure)
            }
        }
    }

    private func updateEntryMetadata(id: String, filename: String, byteSize: Int64) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].filename = filename
        entries[idx].byteSize = byteSize
    }

    private func updateStatus(id: String, status: CompressQueueStatus) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        if entries[idx].status == .paused && status == .cancelled { return }
        entries[idx].status = status
    }

    private func updateProgress(id: String, percent: Int) {
        guard let idx = entries.firstIndex(where: { $0.id == id }),
              case .running = entries[idx].status else { return }
        entries[idx].status = .running(percent)
    }

    private func finishRunIfIdle() {
        if !isRunning && !isPaused {
            finalizeRun()
        }
    }

    private func finalizeRun() {
        var succeededCount = 0
        var totalOriginal: Int64 = 0
        var totalOutput: Int64 = 0
        var sampleCreatedId: String?
        var skippedCount = 0
        var firstSkippedFailure: VideoCompressFailure?

        for entry in entries {
            switch entry.status {
            case .succeeded(let createdId, let orig, let out):
                succeededCount += 1
                totalOriginal += orig
                totalOutput += out
                sampleCreatedId = createdId
            case .failed(let reason) where reason == .alreadySmall || reason == .notWorthwhile:
                skippedCount += 1
                if firstSkippedFailure == nil { firstSkippedFailure = reason }
            default:
                break
            }
        }

        if succeededCount > 0 {
            let adoptedSingleReview = entries.count == 1 &&
                entries.first?.origin == .review &&
                (entries.first.map { adoptedInRunIds.contains($0.id) } ?? false)
            if !adoptedSingleReview {
                eventGeneration += 1
                let isSingle = entries.count == 1 && succeededCount == 1
                completionBanner = CompressCompletionBanner(
                    generation: eventGeneration,
                    isSingle: isSingle,
                    succeededCount: succeededCount,
                    skippedCount: skippedCount,
                    totalOriginalBytes: totalOriginal,
                    totalOutputBytes: totalOutput,
                    sampleId: sampleCreatedId,
                    sourceId: isSingle ? entries.first?.id : nil
                )
            }
        } else if skippedCount > 0, let reason = firstSkippedFailure, lastError == nil {
            eventGeneration += 1
            lastError = CompressErrorEvent(generation: eventGeneration, failure: reason)
        }

        drawerOpen = false
        updateIdleTimer()
        endBackgroundTask()
    }

    private func pauseForBackgroundExpiration() {
        guard isRunning else {
            endBackgroundTask()
            return
        }
        pausedByBackground = true
        activeCancelFlag?.cancel()
        workerTask?.cancel()
        for idx in entries.indices {
            switch entries[idx].status {
            case .running, .pending:
                entries[idx].status = .paused
            case .paused, .succeeded, .failed, .cancelled:
                break
            }
        }
        updateIdleTimer()
        endBackgroundTask()
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isRunning
    }

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "compress-video-queue") { [weak self] in
            Task { @MainActor in
                self?.pauseForBackgroundExpiration()
            }
        }
    }

    private func endBackgroundTask() {
        let id = backgroundTask
        backgroundTask = .invalid
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
    }
}

private final class CompressCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func cancel() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

private final class CreatedAsset: @unchecked Sendable {
    private let lock = NSLock()
    private var value: PHAsset?

    func set(_ asset: PHAsset) {
        lock.lock()
        value = asset
        lock.unlock()
    }

    func take() -> PHAsset? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
