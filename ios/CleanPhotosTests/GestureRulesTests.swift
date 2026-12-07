import XCTest

final class GestureRulesTests: XCTestCase {
    // MARK: I1 垃圾桶预览邻页

    func testNeighborsStayInsideAfterListShrinks() {
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 5, count: 6), [4, 5])
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 5, count: 2), [0, 1])
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 5, count: 1), [0])
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 5, count: 0), [])
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 0, count: 0), [])
        XCTAssertEqual(TrashPreviewWindow.span(index: 5, count: 0, radius: 2), [])
    }

    func testTrashWellKeepsMetaBelowThePhoto() {
        let well = TrashPreviewWell.box(width: 402)
        XCTAssertEqual(well.top, 144)
        XCTAssertEqual(well.size, 402)
        XCTAssertEqual(well.metaTop, 144 + 402 + 16)
        XCTAssertEqual(well.metaTop, well.bottom + TrashPreviewWell.metaGap)
    }

    func testNeighborsForOrdinaryPaging() {
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 0, count: 6), [0, 1])
        XCTAssertEqual(TrashPreviewWindow.neighbors(index: 3, count: 6), [2, 3, 4])
        XCTAssertEqual(TrashPreviewWindow.clampedIndex(3, count: 6), 3)
        XCTAssertEqual(TrashPreviewWindow.clampedIndex(-1, count: 4), 0)
    }

    // MARK: I2 松手合并最终 translation

    func testReviewPageShiftKeepsTheIncomingPageStill() {
        // 下一张原先在 width + dx，接上后当前页的位移等于这个位置。
        XCTAssertEqual(ReviewPageShift.connectedOffset(dx: -180, direction: -1, width: 400), 220)
        XCTAssertEqual(ReviewPageShift.connectedOffset(dx: 180, direction: 1, width: 400), -220)
        XCTAssertEqual(ReviewPageShift.connectedOffset(dx: 0, direction: -1, width: 390), 390)
    }

    func testFinalSegmentCrossesVerticalThreshold() {
        let slop: CGFloat = 8
        let stale = ReviewGestureEnd.displacement(raw: 108, slop: slop)
        let final = ReviewGestureEnd.displacement(raw: 148, slop: slop)
        XCTAssertEqual(stale, 100)
        XCTAssertEqual(final, 140)
        XCTAssertLessThanOrEqual(abs(stale), 120)
        XCTAssertGreaterThan(abs(final), 120)
        let end = ReviewGestureEnd.finish(pinched: false, axis: .vertical, translation: CGSize(width: 0, height: 148), panBase: .zero)
        XCTAssertEqual(end, .sample)
    }

    func testReverseDragUsesFinalTranslationUnderThreshold() {
        let final = ReviewGestureEnd.displacement(raw: 108, slop: 8)
        XCTAssertEqual(final, 100)
        XCTAssertLessThanOrEqual(abs(final), 120)
        XCTAssertEqual(
            ReviewGestureEnd.finish(pinched: false, axis: .vertical, translation: CGSize(width: 0, height: 108), panBase: .zero),
            .sample)
    }

    func testHorizontalFinalSegmentCrossesPageThreshold() {
        let slop: CGFloat = -8
        let stale = ReviewGestureEnd.displacement(raw: -40, slop: slop)
        let final = ReviewGestureEnd.displacement(raw: -80, slop: slop)
        XCTAssertEqual(stale, -32)
        XCTAssertEqual(final, -72)
        XCTAssertLessThanOrEqual(abs(stale), 48)
        XCTAssertGreaterThan(abs(final), 48)
    }

    func testNilAxisStillSamplesAndPinchDoesNotMovePan() {
        XCTAssertEqual(
            ReviewGestureEnd.finish(pinched: false, axis: nil, translation: CGSize(width: 0, height: 148), panBase: .zero),
            .sample)
        let base = CGSize(width: 12, height: -3)
        let pan = ReviewGestureEnd.finish(pinched: false, axis: .pan, translation: CGSize(width: 30, height: 4), panBase: base)
        XCTAssertEqual(pan, .pan(CGSize(width: 42, height: 1)))
        let pinch = ReviewGestureEnd.finish(pinched: true, axis: .pan, translation: CGSize(width: 30, height: 4), panBase: base)
        XCTAssertEqual(pinch, .pinch(clearPan: true))
        let pinchOnly = ReviewGestureEnd.finish(pinched: true, axis: .vertical, translation: CGSize(width: 0, height: 200), panBase: .zero)
        XCTAssertEqual(pinchOnly, .pinch(clearPan: false))
    }

    // MARK: I3 安全区 fit

    // MARK: 放大另解的清楚图

    private let zoomScreen = CGSize(width: 430, height: 932)

    private func zoomFit(_ w: Int, _ h: Int) -> CGSize {
        ZoomClamp.fit(pixelWidth: w, pixelHeight: h, screen: zoomScreen, top: 59, bottom: 34).size
    }

    func testZoomDecodeLongScreenshotFollowsItsOwnRectNotScreenBox() {
        let fit = zoomFit(1290, 20_000)
        let t = ZoomDecode.target(pixelWidth: 1290, pixelHeight: 20_000, fit: fit, scale: 3, zoomMax: 3)
        XCTAssertNotNil(t)
        XCTAssertEqual(t!.height, (fit.height * 9).rounded(.up), accuracy: 1)
        XCTAssertEqual(t!.width, (fit.width * 9).rounded(.up), accuracy: 1)
        // 按屏幕长边方框（932×3）解只有 2796 高，宽度和一倍那张差不多
        XCTAssertGreaterThan(t!.height, 932 * 3 * 2)
    }

    func testZoomDecodeCameraPhotoStopsAtZoomMaxAndOriginal() {
        let fit = zoomFit(4032, 3024)
        let t = ZoomDecode.target(pixelWidth: 4032, pixelHeight: 3024, fit: fit, scale: 3, zoomMax: 3)!
        XCTAssertEqual(t.width, 3870, accuracy: 1)
        // 4800 万像素也只解到放大上限需要的大小
        let big = ZoomDecode.target(pixelWidth: 8064, pixelHeight: 6048, fit: zoomFit(8064, 6048), scale: 3, zoomMax: 3)!
        XCTAssertEqual(big.width, 3870, accuracy: 1)
        // 原图不到 3 倍：解到原图为止
        let mid = ZoomDecode.target(pixelWidth: 2000, pixelHeight: 1500, fit: zoomFit(2000, 1500), scale: 3, zoomMax: 3)!
        XCTAssertEqual(mid.width, 2000, accuracy: 1)
        XCTAssertEqual(mid.height, 1500, accuracy: 1)
    }

    func testZoomDecodeSkipsWhenOriginalIsBarelyBigger() {
        XCTAssertNil(ZoomDecode.target(pixelWidth: 1290, pixelHeight: 2796, fit: zoomFit(1290, 2796), scale: 3, zoomMax: 3))
        XCTAssertNil(ZoomDecode.target(pixelWidth: 640, pixelHeight: 480, fit: zoomFit(640, 480), scale: 3, zoomMax: 3))
        XCTAssertNil(ZoomDecode.target(pixelWidth: 0, pixelHeight: 3024, fit: .zero, scale: 3, zoomMax: 3))
    }

    func testClampUsesSafeAreaPhotoNotFullScreen() {
        let screen = CGSize(width: 390, height: 844)
        let fitted = ZoomClamp.fit(pixelWidth: 1170, pixelHeight: 2532, screen: screen, top: 59, bottom: 34)
        XCTAssertEqual(fitted.size.width, 347.027, accuracy: 0.01)
        XCTAssertEqual(fitted.size.height, 751, accuracy: 0.01)
        XCTAssertEqual(fitted.centerShiftY, 12.5, accuracy: 0.01)
        let right = ZoomClamp.offset(proposed: CGSize(width: 9_999, height: 0), zoom: 2, fit: fitted.size, screen: screen, centerShiftY: fitted.centerShiftY)
        let expected = (fitted.size.width * 2 - screen.width) / 2
        XCTAssertEqual(right.width, expected, accuracy: 0.01)
        XCTAssertGreaterThan(abs(right.width - 195), 1, "整屏 fit 会把横向极限算成 195pt")
        let left = ZoomClamp.offset(proposed: CGSize(width: -9_999, height: 0), zoom: 2, fit: fitted.size, screen: screen, centerShiftY: fitted.centerShiftY)
        XCTAssertEqual(left.width, -expected, accuracy: 0.01)
        let limitY = (fitted.size.height * 2 - screen.height) / 2
        let shift = fitted.centerShiftY * 2
        let down = ZoomClamp.offset(proposed: CGSize(width: 0, height: 9_999), zoom: 2, fit: fitted.size, screen: screen, centerShiftY: fitted.centerShiftY)
        let up = ZoomClamp.offset(proposed: CGSize(width: 0, height: -9_999), zoom: 2, fit: fitted.size, screen: screen, centerShiftY: fitted.centerShiftY)
        XCTAssertEqual(down.height, limitY - shift, accuracy: 0.01)
        XCTAssertEqual(up.height, -limitY - shift, accuracy: 0.01)
        let triple = ZoomClamp.offset(proposed: CGSize(width: 9_999, height: 0), zoom: 3, fit: fitted.size, screen: screen, centerShiftY: fitted.centerShiftY)
        XCTAssertEqual(triple.width, (fitted.size.width * 3 - screen.width) / 2, accuracy: 0.01)
        let short = ZoomClamp.offset(proposed: CGSize(width: 40, height: 40), zoom: 1.05, fit: fitted.size, screen: screen, centerShiftY: fitted.centerShiftY)
        XCTAssertEqual(short.height, 0)
        XCTAssertEqual(short.width, 0)
    }

    func testUndersizedAxisCannotPan() {
        let screen = CGSize(width: 390, height: 844)
        let wide = ZoomClamp.fit(pixelWidth: 4000, pixelHeight: 800, screen: screen, top: 59, bottom: 34)
        let moved = ZoomClamp.offset(proposed: CGSize(width: 999, height: 999), zoom: 2, fit: wide.size, screen: screen, centerShiftY: wide.centerShiftY)
        XCTAssertEqual(moved.height, 0)
        XCTAssertGreaterThan(moved.width, 0)
    }

    // MARK: I4 选择范围

    func testPruneKeepsPhotosPastTheDrawnGrid() {
        let scope = Set((0..<20).map { "p\($0)" })
        let drawn = Set((0..<8).map { "p\($0)" })
        let kept = SelectionPrune.remaining(selected: scope, scope: scope)
        XCTAssertEqual(kept, scope)
        XCTAssertEqual(SelectionPrune.remaining(selected: scope, scope: drawn).count, 8)
        XCTAssertEqual(SelectionPrune.remaining(selected: ["p0", "p19", "gone"], scope: scope), ["p0", "p19"])
    }

    // MARK: I5 未读完不打开会话

    func testPartialLibraryDoesNotOpenAndOpenSessionIsNotReplaced() {
        XCTAssertFalse(ReviewOpenGate.allows(partial: true, sessionOpen: false))
        XCTAssertFalse(ReviewOpenGate.allows(partial: true, sessionOpen: true))
        XCTAssertTrue(ReviewOpenGate.allows(partial: false, sessionOpen: false))
        XCTAssertFalse(ReviewOpenGate.allows(partial: false, sessionOpen: true))
    }

    // MARK: I6 iOS 左侧边缘返回

    func testEdgeZoneBoundary() {
        XCTAssertFalse(EdgeSwipeBackRules.isInEdgeZone(startX: -0.1))
        XCTAssertTrue(EdgeSwipeBackRules.isInEdgeZone(startX: 0))
        XCTAssertTrue(EdgeSwipeBackRules.isInEdgeZone(startX: 12))
        XCTAssertTrue(EdgeSwipeBackRules.isInEdgeZone(startX: 24))
        XCTAssertFalse(EdgeSwipeBackRules.isInEdgeZone(startX: 24.1))
        XCTAssertFalse(EdgeSwipeBackRules.isInEdgeZone(startX: 100))
    }

    func testEdgeDirectionDecision() {
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: 3, dy: 0), .undecided)
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: 6, dy: 5.5), .undecided)
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: 6, dy: 5), .accept)
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: 12, dy: -4), .accept)
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: -4, dy: 0), .reject)
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: 4, dy: 6), .reject)
        XCTAssertEqual(EdgeSwipeBackRules.decideDirection(dx: 4, dy: -6), .reject)
    }

    func testEdgeCommitAndCancel() {
        let w: CGFloat = 400
        XCTAssertFalse(EdgeSwipeBackRules.shouldCommit(translationX: 100, velocityX: 100, width: 0))
        XCTAssertFalse(EdgeSwipeBackRules.shouldCommit(translationX: 0, velocityX: 600, width: w))
        XCTAssertFalse(EdgeSwipeBackRules.shouldCommit(translationX: -20, velocityX: 600, width: w))
        XCTAssertTrue(EdgeSwipeBackRules.shouldCommit(translationX: 140, velocityX: 0, width: w))
        XCTAssertFalse(EdgeSwipeBackRules.shouldCommit(translationX: 139, velocityX: 0, width: w))
        XCTAssertTrue(EdgeSwipeBackRules.shouldCommit(translationX: 24, velocityX: 500, width: w))
        XCTAssertFalse(EdgeSwipeBackRules.shouldCommit(translationX: 200, velocityX: -500, width: w))
    }

    func testEdgeProgressParallaxScrimAndShadow() {
        XCTAssertEqual(EdgeSwipeBackRules.progress(translationX: -10, width: 400), 0)
        XCTAssertEqual(EdgeSwipeBackRules.progress(translationX: 200, width: 400), 0.5, accuracy: 0.0001)
        XCTAssertEqual(EdgeSwipeBackRules.progress(translationX: 500, width: 400), 1)
        XCTAssertEqual(EdgeSwipeBackRules.progress(translationX: 100, width: 0), 0)

        XCTAssertEqual(EdgeSwipeBackRules.backdropOffset(progress: 0, width: 400), -112, accuracy: 0.001)
        XCTAssertEqual(EdgeSwipeBackRules.backdropOffset(progress: 0.5, width: 400), -56, accuracy: 0.001)
        XCTAssertEqual(EdgeSwipeBackRules.backdropOffset(progress: 1, width: 400), 0, accuracy: 0.001)

        XCTAssertEqual(EdgeSwipeBackRules.scrimOpacity(progress: 0), EdgeSwipeBackRules.maxScrimOpacity, accuracy: 0.0001)
        XCTAssertEqual(EdgeSwipeBackRules.scrimOpacity(progress: 0.5), EdgeSwipeBackRules.maxScrimOpacity * 0.5, accuracy: 0.0001)
        XCTAssertEqual(EdgeSwipeBackRules.scrimOpacity(progress: 1), 0, accuracy: 0.0001)

        XCTAssertEqual(EdgeSwipeBackRules.shadowOpacity(progress: 0), EdgeSwipeBackRules.maxShadowOpacity, accuracy: 0.0001)
        XCTAssertEqual(EdgeSwipeBackRules.shadowOpacity(progress: 0.5), EdgeSwipeBackRules.maxShadowOpacity * 0.5, accuracy: 0.0001)
        XCTAssertEqual(EdgeSwipeBackRules.shadowOpacity(progress: 1), 0, accuracy: 0.0001)
    }

    // MARK: - GridDragSelectRules

    func testGridDragDirectionLocksHorizontalOnlyAboveRatioAndSlop() {
        XCTAssertEqual(
            GridDragSelectRules.decideDirection(dx: 6, dy: 4, slop: 10),
            .undecided
        )
        XCTAssertEqual(
            GridDragSelectRules.decideDirection(dx: 15, dy: 10, slop: 10),
            .horizontalSelect
        )
        XCTAssertEqual(
            GridDragSelectRules.decideDirection(dx: -18, dy: -12, slop: 10),
            .horizontalSelect
        )
        XCTAssertEqual(
            GridDragSelectRules.decideDirection(dx: 14, dy: 10, slop: 10),
            .verticalScroll
        )
        XCTAssertEqual(
            GridDragSelectRules.decideDirection(dx: 0, dy: 24, slop: 10),
            .verticalScroll
        )
    }

    func testGridDragApplyRangeSupportsAddRemoveReverseAndBounds() {
        let order = ["a", "b", "c", "d", "e"]
        let addRange = GridDragSelectRules.applyRange(
            base: ["a"],
            order: order,
            anchorIndex: 1,
            currentIndex: 3,
            selecting: true
        )
        XCTAssertEqual(addRange, ["a", "b", "c", "d"])

        let reverseRemove = GridDragSelectRules.applyRange(
            base: ["a", "b", "c", "d"],
            order: order,
            anchorIndex: 3,
            currentIndex: 1,
            selecting: false
        )
        XCTAssertEqual(reverseRemove, ["a"])

        let outOfBounds = GridDragSelectRules.applyRange(
            base: ["a", "b"],
            order: order,
            anchorIndex: -1,
            currentIndex: 2,
            selecting: true
        )
        XCTAssertEqual(outOfBounds, ["a", "b"])
    }

    func testGridDragSelectAllToggle() {
        let allIds = ["1", "2", "3"]
        XCTAssertFalse(GridDragSelectRules.isAllSelected(selected: [], allIds: allIds))
        XCTAssertFalse(GridDragSelectRules.isAllSelected(selected: ["1", "2"], allIds: allIds))
        XCTAssertFalse(GridDragSelectRules.isAllSelected(selected: [], allIds: []))
        XCTAssertTrue(GridDragSelectRules.isAllSelected(selected: ["1", "2", "3"], allIds: allIds))

        XCTAssertEqual(
            GridDragSelectRules.toggleSelectAll(selected: ["1"], allIds: allIds),
            ["1", "2", "3"]
        )
        XCTAssertEqual(
            GridDragSelectRules.toggleSelectAll(selected: ["1", "2", "3"], allIds: allIds),
            []
        )
    }
}

extension GestureRulesTests {
    func testReviewFilingGestureDirectionActivationAndCancelWindow() {
        XCTAssertEqual(ReviewFilingGesture.action(dy: -70), .trash)
        XCTAssertEqual(ReviewFilingGesture.action(dy: 70), .file)
        XCTAssertNil(ReviewFilingGesture.action(dy: 0))
        XCTAssertFalse(ReviewFilingGesture.showsTargets(dy: -28))
        XCTAssertFalse(ReviewFilingGesture.showsTargets(dy: 24))
        XCTAssertTrue(ReviewFilingGesture.showsTargets(dy: 25))
        // 解锁后轻度上漂仍保持托盘可见，推回 8pt 以内才收起
        XCTAssertTrue(ReviewFilingGesture.showsTargets(dy: 15, unlocked: true))
        XCTAssertFalse(ReviewFilingGesture.showsTargets(dy: 8, unlocked: true))
    }

    private func dockTracker(start: Int, startX: CGFloat = 200, width: CGFloat = 400, count: Int = 5) -> ReviewFilingGesture.DockSelectionTracker {
        var tracker = ReviewFilingGesture.DockSelectionTracker()
        tracker.reset(startIndex: start, targetCount: count, startX: startX, width: width)
        return tracker
    }

    func testFilingSelectionIgnoresDriftBeforeDockAppears() {
        var t = dockTracker(start: 1)
        XCTAssertFalse(t.onMove(dxDelta: 50, dyDelta: 20, dy: 20))
        XCTAssertFalse(t.unlocked)
        XCTAssertEqual(t.activeIndex, 1)
    }

    func testFilingSelectionLocksDefaultOnCurvedThumbSwipe() {
        var t = dockTracker(start: 2, startX: 340)
        var dy: CGFloat = 0
        for _ in 0..<16 {
            dy += 10
            XCTAssertFalse(t.onMove(dxDelta: -3, dyDelta: 10, dy: dy))
            XCTAssertFalse(t.unlocked)
            XCTAssertEqual(t.activeIndex, 2)
        }
        var edge = dockTracker(start: 0, startX: 370)
        dy = 0
        for _ in 0..<10 {
            dy += 10
            XCTAssertFalse(edge.onMove(dxDelta: 1.5, dyDelta: 10, dy: dy))
            XCTAssertEqual(edge.activeIndex, 0)
        }
    }

    func testFilingSelectionNearEdgeDoesNotCompressUnlockThreshold() {
        var t = dockTracker(start: 0, startX: 370)
        t.onMove(dxDelta: 0, dyDelta: 50, dy: 50)
        XCTAssertFalse(t.onMove(dxDelta: 20, dyDelta: 0, dy: 50))
        XCTAssertFalse(t.unlocked)
        XCTAssertEqual(t.activeIndex, 0)
        XCTAssertTrue(t.onMove(dxDelta: 16, dyDelta: 0, dy: 50))
        XCTAssertTrue(t.unlocked)
        XCTAssertEqual(t.activeIndex, 1)
    }

    func testFilingSelectionUnlocksAt36AndStepsUniformlyBy46() {
        var t = dockTracker(start: 0, startX: 120, width: 400, count: 5)
        t.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        XCTAssertFalse(t.onMove(dxDelta: 35, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 0)
        XCTAssertTrue(t.onMove(dxDelta: 1, dyDelta: 0, dy: 60))
        XCTAssertTrue(t.unlocked)
        XCTAssertEqual(t.activeIndex, 1)
        XCTAssertFalse(t.onMove(dxDelta: 45, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 1)
        XCTAssertTrue(t.onMove(dxDelta: 1.5, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 2)
        XCTAssertTrue(t.onMove(dxDelta: 46, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 3)
        XCTAssertTrue(t.onMove(dxDelta: 46, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 4)
        XCTAssertFalse(t.onMove(dxDelta: 300, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 4)
    }

    func testFilingSelectionUnlocksOnDeliberateDiagonalDrag() {
        var t = dockTracker(start: 1, startX: 200)
        t.onMove(dxDelta: 0, dyDelta: 30, dy: 30)
        var dy: CGFloat = 30
        for _ in 0..<5 {
            dy += 10
            XCTAssertFalse(t.onMove(dxDelta: 10, dyDelta: 10, dy: dy))
        }
        dy += 10
        XCTAssertTrue(t.onMove(dxDelta: 10, dyDelta: 10, dy: dy))
        XCTAssertTrue(t.unlocked)
        XCTAssertEqual(t.activeIndex, 2)
    }

    func testFilingSelectionDecaysStrayJitterDuringVerticalPull() {
        var t = dockTracker(start: 1)
        t.onMove(dxDelta: 0, dyDelta: 30, dy: 30)
        var dy: CGFloat = 30
        for _ in 0..<4 {
            XCTAssertFalse(t.onMove(dxDelta: 15, dyDelta: 0, dy: dy))
            dy += 90
            XCTAssertFalse(t.onMove(dxDelta: 0, dyDelta: 90, dy: dy))
        }
        XCTAssertFalse(t.unlocked)
        XCTAssertEqual(t.activeIndex, 1)
    }

    func testFilingSelectionHysteresisResistsJitterAndAllowsReverseSweep() {
        var t = dockTracker(start: 2, startX: 200, width: 400, count: 5)
        t.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        XCTAssertTrue(t.onMove(dxDelta: 36, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 3)
        XCTAssertFalse(t.onMove(dxDelta: -12, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 3)
        XCTAssertTrue(t.onMove(dxDelta: -8, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 2)
        XCTAssertTrue(t.onMove(dxDelta: -46, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 1)
        XCTAssertTrue(t.onMove(dxDelta: -46, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 0)
    }

    func testFilingSelectionDoesNotAccumulateDebtOutOfBounds() {
        var t = dockTracker(start: 0, startX: 200)
        t.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        XCTAssertFalse(t.onMove(dxDelta: -80, dyDelta: 0, dy: 60))
        XCTAssertFalse(t.unlocked)
        XCTAssertEqual(t.activeIndex, 0)
        XCTAssertTrue(t.onMove(dxDelta: 36, dyDelta: 0, dy: 60))
        XCTAssertEqual(t.activeIndex, 1)
    }

    func testFilingSelectionMatchesBetweenSingleAndSplitFrames() {
        var single = dockTracker(start: 0, startX: 120, width: 400, count: 5)
        single.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        single.onMove(dxDelta: 100, dyDelta: 0, dy: 60)

        var multi = dockTracker(start: 0, startX: 120, width: 400, count: 5)
        multi.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        for _ in 0..<10 {
            multi.onMove(dxDelta: 10, dyDelta: 0, dy: 60)
        }

        XCTAssertEqual(single.unlocked, multi.unlocked)
        XCTAssertEqual(single.activeIndex, multi.activeIndex)
    }

    func testFilingSelectionKeepsUnlockedOnSlightUpDriftAndCancelsAt8Pt() {
        var t = dockTracker(start: 1)
        t.onMove(dxDelta: 0, dyDelta: 40, dy: 40)
        XCTAssertTrue(t.onMove(dxDelta: 36, dyDelta: 0, dy: 40))
        XCTAssertTrue(t.unlocked)
        XCTAssertEqual(t.activeIndex, 2)
        XCTAssertFalse(t.onMove(dxDelta: 5, dyDelta: -25, dy: 15))
        XCTAssertTrue(t.unlocked)
        XCTAssertEqual(t.activeIndex, 2)
        XCTAssertTrue(t.onMove(dxDelta: 0, dyDelta: -7, dy: 8))
        XCTAssertFalse(t.unlocked)
        XCTAssertEqual(t.activeIndex, 1)
    }

    func testFilingSelectionSingleOrNoSlotIsZero() {
        var one = dockTracker(start: 0, count: 1)
        one.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        XCTAssertFalse(one.onMove(dxDelta: 200, dyDelta: 0, dy: 60))
        XCTAssertEqual(one.activeIndex, 0)

        var empty = dockTracker(start: 0, count: 0)
        empty.onMove(dxDelta: 0, dyDelta: 60, dy: 60)
        XCTAssertFalse(empty.onMove(dxDelta: 200, dyDelta: 0, dy: 60))
        XCTAssertEqual(empty.activeIndex, 0)
    }
}
