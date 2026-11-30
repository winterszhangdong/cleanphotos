import CoreGraphics
import XCTest

final class BottomSheetMotionRulesTests: XCTestCase {
    func testDismissOffsetIncludesShadowClearanceAndClampsNegativeHeight() {
        XCTAssertEqual(BottomSheetMotionRules.dismissOffset(sheetHeight: 320), 320 + BottomSheetMotionRules.shadowClearance)
        XCTAssertEqual(BottomSheetMotionRules.dismissOffset(sheetHeight: 0), BottomSheetMotionRules.shadowClearance)
        XCTAssertEqual(BottomSheetMotionRules.dismissOffset(sheetHeight: -40), BottomSheetMotionRules.shadowClearance)
    }

    func testFullTravelDurationsMatchMotionTokens() {
        let dismissY = BottomSheetMotionRules.dismissOffset(sheetHeight: 360)
        XCTAssertEqual(
            BottomSheetMotionRules.enterDuration(from: dismissY, dismissY: dismissY),
            BottomSheetMotionRules.enterDuration,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.exitDuration(from: 0, dismissY: dismissY),
            BottomSheetMotionRules.exitDuration,
            accuracy: 1e-6
        )
    }

    func testDegenerateDismissOffsetFallsBackToFullDuration() {
        XCTAssertEqual(
            BottomSheetMotionRules.enterDuration(from: 0, dismissY: 0),
            BottomSheetMotionRules.enterDuration,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.exitDuration(from: 0, dismissY: 1),
            BottomSheetMotionRules.exitDuration,
            accuracy: 1e-6
        )
    }

    func testInterruptedTravelScalesProportionallyWithMinimumFloor() {
        let dismissY: CGFloat = 400
        XCTAssertEqual(
            BottomSheetMotionRules.enterDuration(from: 200, dismissY: dismissY),
            BottomSheetMotionRules.enterDuration * 0.5,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.exitDuration(from: 200, dismissY: dismissY),
            BottomSheetMotionRules.exitDuration * 0.5,
            accuracy: 1e-6
        )

        // 极小剩余位移与越界位置都应受限于下限/上限区间。
        XCTAssertEqual(
            BottomSheetMotionRules.enterDuration(from: 5, dismissY: dismissY),
            BottomSheetMotionRules.minInterruptedDuration,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.enterDuration(from: -20, dismissY: dismissY),
            BottomSheetMotionRules.minInterruptedDuration,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.enterDuration(from: 520, dismissY: dismissY),
            BottomSheetMotionRules.enterDuration,
            accuracy: 1e-6
        )

        XCTAssertEqual(
            BottomSheetMotionRules.exitDuration(from: 395, dismissY: dismissY),
            BottomSheetMotionRules.minInterruptedDuration,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.exitDuration(from: 460, dismissY: dismissY),
            BottomSheetMotionRules.minInterruptedDuration,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            BottomSheetMotionRules.exitDuration(from: -30, dismissY: dismissY),
            BottomSheetMotionRules.exitDuration,
            accuracy: 1e-6
        )
    }
}
