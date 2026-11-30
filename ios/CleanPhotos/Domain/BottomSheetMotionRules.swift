import CoreGraphics
import Foundation

/// 底部抽屉 120Hz 原生进出场动画的纯时长与位移规则，供 Domain 单元测试与 `DarkroomBottomSheet` 共用。
enum BottomSheetMotionRules {
    static let enterDuration: Double = 0.280
    static let exitDuration: Double = 0.180
    static let minInterruptedDuration: Double = 0.080
    /// 覆盖顶部 24pt + -6pt 投影范围，保证收回终态彻底离开屏幕底边。
    static let shadowClearance: CGFloat = 36

    static func dismissOffset(sheetHeight: CGFloat) -> CGFloat {
        max(0, sheetHeight) + shadowClearance
    }

    static func enterDuration(from currentY: CGFloat, dismissY: CGFloat) -> Double {
        guard dismissY > 1 else { return enterDuration }
        let fraction = min(1, max(0, Double(currentY / dismissY)))
        return max(minInterruptedDuration, enterDuration * fraction)
    }

    static func exitDuration(from currentY: CGFloat, dismissY: CGFloat) -> Double {
        guard dismissY > 1 else { return exitDuration }
        let fraction = min(1, max(0, Double((dismissY - currentY) / dismissY)))
        return max(minInterruptedDuration, exitDuration * fraction)
    }
}
