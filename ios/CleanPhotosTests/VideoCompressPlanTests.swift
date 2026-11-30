import XCTest

final class VideoCompressPlanTests: XCTestCase {
    func testFittedSizeScales4KAndPortraitAcrossPresets() {
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 3840, height: 2160, preset: .clear)), [1920, 1080])
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 2160, height: 3840, preset: .clear)), [1080, 1920])
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 3840, height: 2160, preset: .compact)), [1280, 720])
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 2160, height: 3840, preset: .compact)), [720, 1280])
    }

    func testDoesNotUpscale() {
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 1280, height: 720, preset: .clear)), [1280, 720])
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 640, height: 360, preset: .compact)), [640, 360])
    }

    func testDimensionsRoundDownToEvenAtLeastTwo() {
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 1919, height: 1080)), [1918, 1080])
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 100, height: 101)), [100, 100])
        XCTAssertEqual(pair(VideoCompressPlan.fittedSize(width: 3, height: 5)), [2, 4])
    }

    func testFrameRateClear60Compact30AndUnknown30() {
        XCTAssertEqual(VideoCompressPlan.frameRate(120, preset: .clear), 60)
        XCTAssertEqual(VideoCompressPlan.frameRate(120, preset: .compact), 30)
        XCTAssertEqual(VideoCompressPlan.frameRate(24, preset: .clear), 24)
        XCTAssertEqual(VideoCompressPlan.frameRate(24, preset: .compact), 24)
        XCTAssertEqual(VideoCompressPlan.frameRate(nil, preset: .clear), 30)
        XCTAssertEqual(VideoCompressPlan.frameRate(0, preset: .clear), 30)

        guard case .proceed(let clear60) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 60, byteSize: 80_000_000, duration: 10, preset: .clear
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(clear60.framesPerSecond, 60)

        guard case .proceed(let compact30) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 60, byteSize: 80_000_000, duration: 10, preset: .compact
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(compact30.framesPerSecond, 30)
    }

    func testBitrateLadderHevcH264AndCap() {
        guard case .proceed(let clearHevc) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 30, byteSize: 40_000_000, duration: 10, preset: .clear, supportsHevcEncode: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(clearHevc.codec, .hevc)
        XCTAssertEqual(clearHevc.videoBitrate, 4_800_000)

        guard case .proceed(let sixtyHevc) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 60, byteSize: 80_000_000, duration: 10, preset: .clear, supportsHevcEncode: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(sixtyHevc.videoBitrate, Int((4_800_000.0 * sqrt(60.0 / 30.0)).rounded()))

        guard case .proceed(let compactHevc) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 30, byteSize: 40_000_000, duration: 10, preset: .compact, supportsHevcEncode: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(compactHevc.codec, .hevc)
        XCTAssertEqual(compactHevc.videoBitrate, 2_200_000)

        guard case .proceed(let clearH264) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 30, byteSize: 40_000_000, duration: 10, preset: .clear, supportsHevcEncode: false
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(clearH264.codec, .h264)
        XCTAssertEqual(clearH264.videoBitrate, 7_500_000)

        // 10s, 7 MB -> source 5.6 Mbps; 4.8M + 160k > 5.6M * 0.80 -> capped at 5.6M * 0.65 - 160k = 3_480_000
        guard case .proceed(let capped) = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 30, byteSize: 7_000_000, duration: 10, preset: .clear, supportsHevcEncode: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(capped.videoBitrate, 3_480_000)

        guard case .proceed(let floored) = VideoCompressPlan.decide(.init(
            width: 3840, height: 2160, framesPerSecond: 30, byteSize: 800_000, duration: 10, preset: .clear, supportsHevcEncode: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(floored.videoBitrate, 500_000)
    }

    func testHdrKeepVsToneMapAndDolbyVision() {
        guard case .proceed(let keepHdr) = VideoCompressPlan.decide(.init(
            width: 3840, height: 2160, framesPerSecond: 30, byteSize: 80_000_000, duration: 10,
            isHdr: true, hdrTransfer: .hlg, isDolbyVision: false, preset: .clear,
            supportsHevcEncode: true, supportsHevc10BitHdr: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(keepHdr.hdrHandling, .keepHdr)
        XCTAssertEqual(keepHdr.hdrTransfer, .hlg)
        XCTAssertEqual(keepHdr.videoBitrate, Int((4_800_000.0 * 1.15).rounded()))

        guard case .proceed(let dv) = VideoCompressPlan.decide(.init(
            width: 3840, height: 2160, framesPerSecond: 30, byteSize: 80_000_000, duration: 10,
            isHdr: true, hdrTransfer: .pq, isDolbyVision: true, preset: .clear,
            supportsHevcEncode: true, supportsHevc10BitHdr: true
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(dv.hdrHandling, .toneMapToSdr)
        XCTAssertEqual(dv.hdrTransfer, .sdr)
        XCTAssertEqual(dv.videoBitrate, 4_800_000)

        guard case .proceed(let no10Bit) = VideoCompressPlan.decide(.init(
            width: 3840, height: 2160, framesPerSecond: 30, byteSize: 80_000_000, duration: 10,
            isHdr: true, hdrTransfer: .pq, isDolbyVision: false, preset: .clear,
            supportsHevcEncode: true, supportsHevc10BitHdr: false
        )) else { return XCTFail("Expected proceed") }
        XCTAssertEqual(no10Bit.hdrHandling, .toneMapToSdr)
    }

    func testSkipOnlyWhenInsideBoxAndSavingsBelow15Percent() {
        let small = VideoCompressPlan.decide(.init(
            width: 1280, height: 720, framesPerSecond: 30, byteSize: 400_000, duration: 10, preset: .clear
        ))
        XCTAssertEqual(small, .alreadySmall)

        guard case .proceed = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 30, byteSize: 20_000_000, duration: 10, preset: .clear
        )) else { return XCTFail("Expected proceed") }

        guard case .proceed = VideoCompressPlan.decide(.init(
            width: 3840, height: 2160, framesPerSecond: 30, byteSize: 100_000, duration: 10, preset: .clear
        )) else { return XCTFail("Expected proceed for 4K downscale") }

        guard case .proceed = VideoCompressPlan.decide(.init(
            width: 1920, height: 1080, framesPerSecond: 60, byteSize: 1_000_000, duration: 10, preset: .compact
        )) else { return XCTFail("Expected proceed for 1080p60 -> compact 720p30") }
    }

    func testPreviewSummaryAggregatesBothPresetsAndFlagsHdrFallback() {
        let summary = VideoCompressPlan.previewSummary(requests: [
            .init(
                width: 3840, height: 2160, framesPerSecond: 30, byteSize: 60_000_000, duration: 10,
                isHdr: true, hdrTransfer: .pq, isDolbyVision: false,
                supportsHevcEncode: true, supportsHevc10BitHdr: false
            ),
            .init(
                width: 1280, height: 720, framesPerSecond: 30, byteSize: 400_000, duration: 10
            ),
        ])
        XCTAssertEqual(summary.requestedCount, 2)
        let clear = summary.estimates[.clear]!
        XCTAssertEqual(clear.runnableCount, 1)
        XCTAssertEqual(clear.skippedCount, 1)
        XCTAssertEqual(clear.totalOriginalBytes, 60_000_000)
        XCTAssertTrue(clear.hasToneMapToSdr)
        XCTAssertGreaterThan(clear.estimatedSavedBytes, 0)

        let compact = summary.estimates[.compact]!
        XCTAssertGreaterThan(compact.totalEstimatedOutputBytes, 0)
        XCTAssertLessThan(compact.totalEstimatedOutputBytes, clear.totalEstimatedOutputBytes)
    }

    func testDurationSizeRoomAndFilenameHelpers() {
        XCTAssertTrue(VideoCompressPlan.durationAccepted(original: 10, output: 10.5))
        XCTAssertFalse(VideoCompressPlan.durationAccepted(original: 10, output: 10.5 + 0.001))
        XCTAssertTrue(VideoCompressPlan.durationAccepted(original: 100, output: 103))
        XCTAssertFalse(VideoCompressPlan.durationAccepted(original: 100, output: 103.01))
        XCTAssertTrue(VideoCompressPlan.durationAccepted(original: 2, output: 2.5))
        XCTAssertFalse(VideoCompressPlan.durationAccepted(original: 2, output: 2.51))

        XCTAssertTrue(VideoCompressPlan.sizeAccepted(originalBytes: 1000, outputBytes: 850))
        XCTAssertFalse(VideoCompressPlan.sizeAccepted(originalBytes: 1000, outputBytes: 851))
        XCTAssertFalse(VideoCompressPlan.sizeAccepted(originalBytes: 1000, outputBytes: 0))

        XCTAssertEqual(VideoCompressPlan.headroomBytes, 64 * 1024 * 1024)
        XCTAssertTrue(VideoCompressPlan.hasRoom(freeBytes: 64 * 1024 * 1024 + 1000, estimated: 1000))
        XCTAssertFalse(VideoCompressPlan.hasRoom(freeBytes: 64 * 1024 * 1024 + 999, estimated: 1000))

        XCTAssertEqual(VideoCompressPlan.outputFilename("IMG_0001.MOV", preset: .clear), "IMG_0001_1080p.mp4")
        XCTAssertEqual(VideoCompressPlan.outputFilename("IMG_0001.MOV", preset: .compact), "IMG_0001_720p.mp4")
        XCTAssertEqual(VideoCompressPlan.outputFilename("clip", preset: .clear), "clip_1080p.mp4")
        XCTAssertEqual(VideoCompressPlan.outputFilename(nil, preset: .compact), "video_720p.mp4")
        XCTAssertEqual(VideoCompressPlan.outputFilename("  ", preset: .clear), "video_1080p.mp4")
    }

    func testEntryHiddenForLivePhotoAndTrash() {
        XCTAssertTrue(VideoCompressPlan.offersEntry(isVideo: true, isLivePhoto: false, isTrashed: false))
        XCTAssertFalse(VideoCompressPlan.offersEntry(isVideo: false, isLivePhoto: true, isTrashed: false))
        XCTAssertFalse(VideoCompressPlan.offersEntry(isVideo: true, isLivePhoto: false, isTrashed: true))
        XCTAssertFalse(VideoCompressPlan.offersEntry(isVideo: false, isLivePhoto: false, isTrashed: false))
    }

    func testReviewPillFollowsBackWhilePlaying() {
        XCTAssertTrue(VideoCompressPlan.showsReviewPill(
            backVisible: true, tutorial: false, offered: true, runningHere: false, queuedHere: false))
        XCTAssertFalse(VideoCompressPlan.showsReviewPill(
            backVisible: false, tutorial: false, offered: true, runningHere: false, queuedHere: false))
        XCTAssertFalse(VideoCompressPlan.showsReviewPill(
            backVisible: true, tutorial: true, offered: true, runningHere: true, queuedHere: false))
        XCTAssertTrue(VideoCompressPlan.showsReviewPill(
            backVisible: true, tutorial: false, offered: false, runningHere: true, queuedHere: false))
        XCTAssertTrue(VideoCompressPlan.showsReviewPill(
            backVisible: true, tutorial: false, offered: false, runningHere: false, queuedHere: true))
    }

    func testPortraitTransformLandsInsideTheOutputBox() {
        let preferred = VideoCompressAffine(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        let display = VideoCompressGeometry.displaySize(naturalWidth: 1920, naturalHeight: 1080, transform: preferred)
        XCTAssertEqual(display.width, 1080, accuracy: 0.001)
        XCTAssertEqual(display.height, 1920, accuracy: 0.001)
        let mapped = VideoCompressGeometry.outputTransform(
            naturalWidth: 1920, naturalHeight: 1080, preferred: preferred, outWidth: 540, outHeight: 960
        )
        let corners = [(0.0, 0.0), (1920.0, 0.0), (0.0, 1080.0), (1920.0, 1080.0)]
        for point in corners {
            let out = mapped.apply(x: point.0, y: point.1)
            XCTAssertGreaterThanOrEqual(out.x, -0.01)
            XCTAssertGreaterThanOrEqual(out.y, -0.01)
            XCTAssertLessThanOrEqual(out.x, 540.01)
            XCTAssertLessThanOrEqual(out.y, 960.01)
        }
    }

    func testIdentityScaleDoesNotMoveTheOrigin() {
        let mapped = VideoCompressGeometry.outputTransform(
            naturalWidth: 3840, naturalHeight: 2160,
            preferred: .identity,
            outWidth: 1920, outHeight: 1080
        )
        XCTAssertEqual(mapped.a, 0.5, accuracy: 0.0001)
        XCTAssertEqual(mapped.d, 0.5, accuracy: 0.0001)
        XCTAssertEqual(mapped.tx, 0, accuracy: 0.0001)
        XCTAssertEqual(mapped.ty, 0, accuracy: 0.0001)
    }

    private func pair(_ size: (width: Int, height: Int)) -> [Int] { [size.width, size.height] }
}

final class VideoCompressJobTests: XCTestCase {
    private func source(
        favorite: Bool = true,
        system: Bool = true,
        albums: [String] = ["alb-1", "alb-2"]
    ) -> VideoCompressSource {
        VideoCompressSource(
            id: "old",
            creationDate: Date(timeIntervalSince1970: 1_700_000_000),
            latitude: 35.0,
            longitude: 139.0,
            originalFilename: "IMG_0001.MOV",
            appFavorite: favorite,
            systemFavorite: system,
            userAlbumIds: albums
        )
    }

    private func fourK() -> VideoCompressMedia {
        .ready(VideoCompressMediaFacts(width: 3840, height: 2160, framesPerSecond: 30, byteSize: 50_000_000, duration: 10))
    }

    func testSuccessMigratesFavoriteSeenAlbumsAndTrashesOriginal() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), log: log, outputBytes: 12_000_000) { _ in 10 }
        guard case .success(let output) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(output.localIdentifier, "new-id")
        XCTAssertEqual(output.originalBytes, 50_000_000)
        XCTAssertEqual(output.outputBytes, 12_000_000)
        XCTAssertEqual(log.favorites, ["new-id"])
        XCTAssertEqual(log.seen, ["new-id"])
        XCTAssertEqual(log.trashed, ["old"])
        XCTAssertEqual(log.saved?.filename, "IMG_0001_1080p.mp4")
        XCTAssertEqual(log.saved?.systemFavorite, true)
        XCTAssertEqual(log.saved?.latitude, 35)
        XCTAssertEqual(log.saved?.creationDate, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(log.saved?.userAlbumIds, ["alb-1", "alb-2"])
        XCTAssertEqual(log.deleted, 1)
        XCTAssertTrue(log.wrote)
    }

    func testCompactPresetTags720pFilename() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), preset: .compact, log: log, outputBytes: 6_000_000) { _ in 10 }
        guard case .success = result else { return XCTFail("\(result)") }
        XCTAssertEqual(log.saved?.filename, "IMG_0001_720p.mp4")
    }

    func testNotAppFavoriteDoesNotAddFavoriteButStillMarksSeenAndTrashes() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(favorite: false, system: false), log: log) { _ in 10 }
        guard case .success = result else { return XCTFail("\(result)") }
        XCTAssertTrue(log.favorites.isEmpty)
        XCTAssertEqual(log.seen, ["new-id"])
        XCTAssertEqual(log.trashed, ["old"])
        XCTAssertEqual(log.saved?.systemFavorite, false)
    }

    func testNotWorthwhileWhenSavingsUnder15PercentDiscardsTempWithoutSaving() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), log: log, outputBytes: 43_000_000) { _ in 10 }
        guard case .failure(.notWorthwhile) = result else { return XCTFail("\(result)") }
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.favorites.isEmpty)
        XCTAssertTrue(log.seen.isEmpty)
        XCTAssertTrue(log.trashed.isEmpty)
        XCTAssertEqual(log.deleted, 1)
    }

    func testExportFailureDoesNotSaveOrTrash() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), log: log) { _ in
            throw VideoCompressWriteError.failed
        }
        guard case .failure(.failed) = result else { return XCTFail("\(result)") }
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.favorites.isEmpty)
        XCTAssertTrue(log.seen.isEmpty)
        XCTAssertTrue(log.trashed.isEmpty)
        XCTAssertEqual(log.deleted, 1)
    }

    func testCancelDoesNotSaveOrTrash() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), log: log, cancelled: true) { _ in 10 }
        guard case .failure(.cancelled) = result else { return XCTFail("\(result)") }
        XCTAssertFalse(log.wrote)
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.trashed.isEmpty)
        XCTAssertEqual(log.deleted, 0)
    }

    func testCancelDuringWriteDoesNotSaveOrTrash() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), log: log) { _ in
            throw VideoCompressWriteError.cancelled
        }
        guard case .failure(.cancelled) = result else { return XCTFail("\(result)") }
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.trashed.isEmpty)
        XCTAssertEqual(log.deleted, 1)
    }

    func testDurationMismatchDoesNotSaveOrTrash() async {
        let log = SideEffects()
        let result = await run(media: fourK(), source: source(), log: log) { _ in 8 }
        guard case .failure(.durationMismatch) = result else { return XCTFail("\(result)") }
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.favorites.isEmpty)
        XCTAssertTrue(log.seen.isEmpty)
        XCTAssertTrue(log.trashed.isEmpty)
        XCTAssertEqual(log.deleted, 1)
    }

    func testNotOnDeviceDoesNotSaveOrTrash() async {
        let log = SideEffects()
        let result = await run(media: .notOnDevice, source: source(), log: log) { _ in 10 }
        guard case .failure(.notOnDevice) = result else { return XCTFail("\(result)") }
        XCTAssertFalse(log.wrote)
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.trashed.isEmpty)
        XCTAssertEqual(log.deleted, 0)
    }

    func testUnsupportedDoesNotSaveOrTrash() async {
        let log = SideEffects()
        let result = await run(media: .unsupported, source: source(), log: log) { _ in 10 }
        guard case .failure(.unsupported) = result else { return XCTFail("\(result)") }
        XCTAssertFalse(log.wrote)
        XCTAssertNil(log.saved)
        XCTAssertTrue(log.trashed.isEmpty)
    }

    private func run(
        media: VideoCompressMedia,
        source: VideoCompressSource,
        preset: VideoCompressPreset = .clear,
        log: SideEffects,
        outputBytes: Int64 = 10_000_000,
        cancelled: Bool = false,
        write: @escaping @Sendable (VideoCompressPlan.Output) async throws -> TimeInterval
    ) async -> Result<VideoCompressJobOutput, VideoCompressFailure> {
        await VideoCompressJob.run(
            source: source,
            media: media,
            preset: preset,
            freeBytes: 5_000_000_000,
            makeTemp: { URL(fileURLWithPath: "/tmp/compress-test.mp4") },
            fileSize: { _ in outputBytes },
            write: { @Sendable plan, _, _ in
                log.wrote = true
                return try await write(plan)
            },
            save: { @Sendable request in
                log.saved = request
                return "new-id"
            },
            addFavorite: { @Sendable in log.favorites.append($0) },
            markSeen: { @Sendable in log.seen.append($0) },
            moveToTrash: { @Sendable in log.trashed.append($0) },
            deleteFile: { @Sendable _ in log.deleted += 1 },
            isCancelled: { @Sendable in cancelled },
            onProgress: { @Sendable _ in }
        )
    }
}

private final class SideEffects: @unchecked Sendable {
    var wrote = false
    var saved: VideoCompressSaveRequest?
    var favorites: [String] = []
    var seen: [String] = []
    var trashed: [String] = []
    var deleted = 0
}
