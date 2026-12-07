import CoreGraphics
import Foundation

/// 清理页与相似对比页共享的高频手势 / 缩放 / 提示圆纯数学规则（Domain 层直接单测）。
enum ReviewStageMotionRules {
    static let zoomActiveThreshold: CGFloat = 1.01

    static func isZoomed(_ zoom: CGFloat) -> Bool {
        zoom > zoomActiveThreshold
    }

    static func isVerticalPast(dy: CGFloat, threshold: CGFloat, isSummary: Bool, dockUnlocked: Bool = false) -> Bool {
        !isSummary && (abs(dy) > threshold || (dy > 0 && dockUnlocked))
    }

    /// `ScopePagerMath.springStep` 按屏幕 pt 尺度设计（< 0.25 判定静止）；
    /// 无量纲缩放倍率 / 弹性倍率先放大 1000 倍计算，避免 0.85 → 1.0 等小幅回弹首帧直接跳过弹簧。
    static func unitlessSpringStep(
        from: CGFloat,
        to: CGFloat,
        elapsed: Double,
        dampingRatio: Double,
        stiffness: Double
    ) -> (value: CGFloat, settled: Bool) {
        let step = ScopePagerMath.springStep(
            from: from * 1000,
            to: to * 1000,
            initialVelocity: 0,
            elapsed: elapsed,
            dampingRatio: dampingRatio,
            stiffness: stiffness
        )
        if step.settled {
            return (to, true)
        }
        return (step.x / 1000, false)
    }

    static func releaseFadeAlpha(elapsed: Double, duration: Double) -> (alpha: CGFloat, finished: Bool) {
        guard duration > 0 else { return (0, true) }
        let p = min(1, max(0, elapsed / duration))
        if p >= 1 {
            return (0, true)
        }
        return (CGFloat(1 - p), false)
    }

    static func cuePopStep(
        elapsed: Double,
        riseDuration: Double,
        overshoot: CGFloat,
        settleDamping: Double,
        settleStiffness: Double
    ) -> (scale: CGFloat, settled: Bool) {
        let t = max(0, elapsed)
        if riseDuration > 0 && t < riseDuration {
            let q = CGFloat(decelerateCurve(t / riseDuration))
            return (1 + (overshoot - 1) * q, false)
        }
        let step = unitlessSpringStep(
            from: overshoot,
            to: 1,
            elapsed: t - max(0, riseDuration),
            dampingRatio: settleDamping,
            stiffness: settleStiffness
        )
        return (step.value, step.settled)
    }

    private static func decelerateCurve(_ x: Double) -> Double {
        let clamped = min(max(x, 0), 1)
        if clamped == 0 || clamped == 1 { return clamped }
        func bez(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var lo = 0.0
        var hi = 1.0
        var t = clamped
        for _ in 0..<24 {
            let v = bez(t, 0.05, 0.1)
            if abs(v - clamped) < 1e-5 { break }
            if v < clamped { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return bez(t, 0.7, 1.0)
    }
}
