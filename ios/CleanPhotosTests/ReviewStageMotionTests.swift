import CoreGraphics
import XCTest

final class ReviewStageMotionTests: XCTestCase {
    func testIsVerticalPastRespectsThresholdAndSummary() {
        XCTAssertFalse(ReviewStageMotionRules.isVerticalPast(dy: 120, threshold: 120, isSummary: false))
        XCTAssertFalse(ReviewStageMotionRules.isVerticalPast(dy: -120, threshold: 120, isSummary: false))
        XCTAssertTrue(ReviewStageMotionRules.isVerticalPast(dy: 121, threshold: 120, isSummary: false))
        XCTAssertTrue(ReviewStageMotionRules.isVerticalPast(dy: -121, threshold: 120, isSummary: false))
        XCTAssertFalse(ReviewStageMotionRules.isVerticalPast(dy: 220, threshold: 120, isSummary: true))
        XCTAssertTrue(ReviewStageMotionRules.isVerticalPast(dy: 40, threshold: 120, isSummary: false, dockUnlocked: true))
        XCTAssertFalse(ReviewStageMotionRules.isVerticalPast(dy: 0, threshold: 120, isSummary: false, dockUnlocked: true))
        XCTAssertFalse(ReviewStageMotionRules.isVerticalPast(dy: 40, threshold: 120, isSummary: true, dockUnlocked: true))
    }

    func testIsZoomedThreshold() {
        XCTAssertFalse(ReviewStageMotionRules.isZoomed(1.0))
        XCTAssertFalse(ReviewStageMotionRules.isZoomed(1.01))
        XCTAssertTrue(ReviewStageMotionRules.isZoomed(1.011))
    }

    func testUnitlessSpringStepAnimatesSmallZoomReboundWithoutImmediateSnap() {
        let early = ReviewStageMotionRules.unitlessSpringStep(
            from: 0.85,
            to: 1.0,
            elapsed: 0.016,
            dampingRatio: 0.5,
            stiffness: 400
        )
        XCTAssertFalse(early.settled)
        XCTAssertGreaterThan(early.value, 0.85)
        XCTAssertLessThan(early.value, 1.0)

        let end = ReviewStageMotionRules.unitlessSpringStep(
            from: 0.85,
            to: 1.0,
            elapsed: 1.2,
            dampingRatio: 0.5,
            stiffness: 400
        )
        XCTAssertTrue(end.settled)
        XCTAssertEqual(end.value, 1.0, accuracy: 1e-6)
    }

    func testCuePopStepRisesToOvershootAndSettlesBackToOne() {
        let midRise = ReviewStageMotionRules.cuePopStep(
            elapsed: 0.05,
            riseDuration: 0.15,
            overshoot: 1.14,
            settleDamping: 0.75,
            settleStiffness: 400
        )
        XCTAssertFalse(midRise.settled)
        XCTAssertGreaterThan(midRise.scale, 1.0)
        XCTAssertLessThan(midRise.scale, 1.14)

        let peak = ReviewStageMotionRules.cuePopStep(
            elapsed: 0.15,
            riseDuration: 0.15,
            overshoot: 1.14,
            settleDamping: 0.75,
            settleStiffness: 400
        )
        XCTAssertFalse(peak.settled)
        XCTAssertEqual(peak.scale, 1.14, accuracy: 1e-4)

        let settled = ReviewStageMotionRules.cuePopStep(
            elapsed: 1.35,
            riseDuration: 0.15,
            overshoot: 1.14,
            settleDamping: 0.75,
            settleStiffness: 400
        )
        XCTAssertTrue(settled.settled)
        XCTAssertEqual(settled.scale, 1.0, accuracy: 1e-6)
    }

    func testReleaseFadeAlphaLinearProgression() {
        let start = ReviewStageMotionRules.releaseFadeAlpha(elapsed: 0, duration: 0.266)
        XCTAssertFalse(start.finished)
        XCTAssertEqual(start.alpha, 1.0, accuracy: 1e-6)

        let half = ReviewStageMotionRules.releaseFadeAlpha(elapsed: 0.133, duration: 0.266)
        XCTAssertFalse(half.finished)
        XCTAssertEqual(half.alpha, 0.5, accuracy: 1e-6)

        let done = ReviewStageMotionRules.releaseFadeAlpha(elapsed: 0.266, duration: 0.266)
        XCTAssertTrue(done.finished)
        XCTAssertEqual(done.alpha, 0, accuracy: 1e-6)
    }
}
