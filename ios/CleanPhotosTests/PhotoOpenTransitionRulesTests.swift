import CoreGraphics
import XCTest

final class PhotoOpenTransitionRulesTests: XCTestCase {
    func testNoInitialPressDelayForExpandAndCollapse() {
        let earlyExpand = PhotoOpenTransitionRules.frame(for: .expand, elapsed: 0.01)
        XCTAssertGreaterThan(earlyExpand.flightProgress, 0)
        XCTAssertGreaterThan(earlyExpand.openness, 0)
        XCTAssertLessThan(earlyExpand.backdropScale, 1)
        XCTAssertGreaterThan(earlyExpand.scrimAlpha, 0)
        XCTAssertFalse(earlyExpand.finished)

        let earlyCollapse = PhotoOpenTransitionRules.frame(for: .collapse, elapsed: 0.01)
        XCTAssertGreaterThan(earlyCollapse.flightProgress, 0)
        XCTAssertLessThan(earlyCollapse.openness, 1)
        XCTAssertGreaterThan(earlyCollapse.backdropScale, PhotoOpenTransitionRules.gridScale)
        XCTAssertLessThan(earlyCollapse.scrimAlpha, 1)
        XCTAssertFalse(earlyCollapse.finished)
    }

    func testExpandBoundariesAndMidpoint() {
        let start = PhotoOpenTransitionRules.frame(for: .expand, elapsed: -0.05)
        XCTAssertEqual(start.flightProgress, 0, accuracy: 1e-6)
        XCTAssertEqual(start.openness, 0, accuracy: 1e-6)
        XCTAssertEqual(start.backdropScale, 1, accuracy: 1e-6)
        XCTAssertEqual(start.scrimAlpha, 0, accuracy: 1e-6)
        XCTAssertFalse(start.finished)

        let mid = PhotoOpenTransitionRules.frame(for: .expand, elapsed: 0.16)
        XCTAssertGreaterThan(mid.flightProgress, 0.5)
        XCTAssertGreaterThan(mid.openness, 0.5)
        XCTAssertGreaterThan(mid.backdropScale, PhotoOpenTransitionRules.gridScale)
        XCTAssertLessThan(mid.backdropScale, 1)
        XCTAssertGreaterThan(mid.scrimAlpha, 0.5)
        XCTAssertLessThan(mid.scrimAlpha, 1)
        XCTAssertFalse(mid.finished)

        let end = PhotoOpenTransitionRules.frame(for: .expand, elapsed: PhotoOpenTransitionRules.expandDuration)
        XCTAssertEqual(end.flightProgress, 1, accuracy: 1e-6)
        XCTAssertEqual(end.openness, 1, accuracy: 1e-6)
        XCTAssertEqual(end.backdropScale, PhotoOpenTransitionRules.gridScale, accuracy: 1e-6)
        XCTAssertEqual(end.scrimAlpha, 1, accuracy: 1e-6)
        XCTAssertTrue(end.finished)
        XCTAssertTrue(end.showsFlight, "展开终止帧仍保留照片，直到清理页接手")

        let pastEnd = PhotoOpenTransitionRules.frame(for: .expand, elapsed: 0.5)
        XCTAssertEqual(pastEnd, end)
    }

    func testCollapseBoundariesAndMidpoint() {
        let start = PhotoOpenTransitionRules.frame(for: .collapse, elapsed: 0)
        XCTAssertEqual(start.flightProgress, 0, accuracy: 1e-6)
        XCTAssertEqual(start.openness, 1, accuracy: 1e-6)
        XCTAssertEqual(start.backdropScale, PhotoOpenTransitionRules.gridScale, accuracy: 1e-6)
        XCTAssertEqual(start.scrimAlpha, 1, accuracy: 1e-6)
        XCTAssertFalse(start.finished)

        let mid = PhotoOpenTransitionRules.frame(for: .collapse, elapsed: 0.16)
        XCTAssertGreaterThan(mid.flightProgress, 0.5)
        XCTAssertLessThan(mid.openness, 0.5)
        XCTAssertGreaterThan(mid.backdropScale, PhotoOpenTransitionRules.gridScale)
        XCTAssertLessThan(mid.backdropScale, 1)
        XCTAssertGreaterThan(mid.scrimAlpha, 0)
        XCTAssertLessThan(mid.scrimAlpha, 1)
        XCTAssertFalse(mid.finished)

        let end = PhotoOpenTransitionRules.frame(for: .collapse, elapsed: PhotoOpenTransitionRules.collapseDuration)
        XCTAssertEqual(end.flightProgress, 1, accuracy: 1e-6)
        XCTAssertEqual(end.openness, 0, accuracy: 1e-6)
        XCTAssertEqual(end.backdropScale, 1, accuracy: 1e-6)
        XCTAssertEqual(end.scrimAlpha, 0, accuracy: 1e-6)
        XCTAssertTrue(end.finished)
        let beforeEnd = PhotoOpenTransitionRules.frame(for: .collapse, elapsed: PhotoOpenTransitionRules.collapseDuration - 0.001)
        XCTAssertTrue(beforeEnd.showsFlight)
        XCTAssertFalse(end.showsFlight, "收回终止帧必须在全屏容器关闭前移除飞行图")

        let pastEnd = PhotoOpenTransitionRules.frame(for: .collapse, elapsed: 0.5)
        XCTAssertEqual(pastEnd, end)
    }

    func testSettleEaseEndpointsAndSmoothness() {
        XCTAssertEqual(PhotoOpenTransitionRules.settleEase(-0.2), 0, accuracy: 1e-6)
        XCTAssertEqual(PhotoOpenTransitionRules.settleEase(0), 0, accuracy: 1e-6)
        XCTAssertEqual(PhotoOpenTransitionRules.settleEase(1), 1, accuracy: 1e-6)
        XCTAssertEqual(PhotoOpenTransitionRules.settleEase(1.4), 1, accuracy: 1e-6)

        var prev = 0.0
        for step in 1...20 {
            let v = PhotoOpenTransitionRules.settleEase(Double(step) / 20.0)
            XCTAssertGreaterThanOrEqual(v, 0)
            XCTAssertLessThanOrEqual(v, 1.05)
            if step <= 10 {
                XCTAssertGreaterThan(v, prev)
            }
            prev = v
        }
    }

    func testInterpolateRectAndMinimumSizeClamp() {
        let from = CGRect(x: 10, y: 20, width: 100, height: 100)
        let to = CGRect(x: 0, y: 100, width: 400, height: 600)
        XCTAssertEqual(PhotoOpenTransitionRules.interpolateRect(from: from, to: to, progress: 0), from)
        XCTAssertEqual(PhotoOpenTransitionRules.interpolateRect(from: from, to: to, progress: 1), to)

        let half = PhotoOpenTransitionRules.interpolateRect(from: from, to: to, progress: 0.5)
        XCTAssertEqual(half.minX, 5, accuracy: 1e-5)
        XCTAssertEqual(half.minY, 60, accuracy: 1e-5)
        XCTAssertEqual(half.width, 250, accuracy: 1e-5)
        XCTAssertEqual(half.height, 350, accuracy: 1e-5)

        let tiny = PhotoOpenTransitionRules.interpolateRect(
            from: CGRect(x: 0, y: 0, width: 0, height: 0),
            to: CGRect(x: 10, y: 10, width: 0, height: 0),
            progress: 0.5
        )
        XCTAssertEqual(tiny.width, 1, accuracy: 1e-5)
        XCTAssertEqual(tiny.height, 1, accuracy: 1e-5)
    }

    func testFallbackCollapsePose() {
        let start = PhotoOpenTransitionRules.fallbackCollapsePose(elapsed: 0)
        XCTAssertEqual(start.scale, 1, accuracy: 1e-6)
        XCTAssertEqual(start.alpha, 1, accuracy: 1e-6)

        let end = PhotoOpenTransitionRules.fallbackCollapsePose(elapsed: PhotoOpenTransitionRules.collapseDuration)
        XCTAssertEqual(end.scale, PhotoOpenTransitionRules.fallbackCollapseEndScale, accuracy: 1e-6)
        XCTAssertEqual(end.alpha, 0, accuracy: 1e-6)
    }
}
