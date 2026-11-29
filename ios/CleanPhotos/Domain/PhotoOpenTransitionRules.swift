import CoreGraphics
import Foundation

/// 照片打开 / 关闭共享元素转场（iOS 方案 A：无开头 80ms 按压停顿，点击即刻展开、返回即刻收回）的纯数学规则。
enum PhotoOpenTransitionRules {
    static let expandDuration: Double = 0.320
    static let collapseDuration: Double = 0.320
    static let chromeFadeInDuration: Double = 0.120
    static let chromeFadeOutDuration: Double = 0.100
    static let gridScale: CGFloat = 0.96
    static let gridDimAlpha: Double = 0.75
    static let fallbackCollapseEndScale: CGFloat = 0.92
    static let settleDamping: Double = 0.75
    static let settleStiffness: Double = 400

    enum Kind: Equatable, Sendable {
        case expand
        case collapse
    }

    struct Sample: Equatable, Sendable {
        let flightProgress: Double
        let openness: Double
        let backdropScale: CGFloat
        let scrimAlpha: Double
        let showsFlight: Bool
        let finished: Bool
    }

    /// 对应 `SpringToken.settle.asEasing`：弹簧衰减到 0.001 的时间归一化到 `[0, 1]`。
    static func settleEase(_ fraction: Double) -> Double {
        if fraction <= 0 { return 0 }
        if fraction >= 1 { return 1 }
        let d = min(settleDamping, 1)
        let w = settleStiffness.squareRoot()
        func valueAt(_ t: Double) -> Double {
            if d < 1 {
                let wd = w * (1 - d * d).squareRoot()
                return 1 - exp(-d * w * t) * (cos(wd * t) + d * w / wd * sin(wd * t))
            }
            return 1 - (1 + w * t) * exp(-w * t)
        }
        let span = log(1000) / (d * w)
        return valueAt(fraction * span) / valueAt(span)
    }

    /// 标准三次贝塞尔 `(0.2, 0, 0, 1)`。
    static func standardBezier(_ x: Double) -> Double {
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
            let v = bez(t, 0.2, 0.0)
            if abs(v - clamped) < 1e-5 { break }
            if v < clamped { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return bez(t, 0.0, 1.0)
    }

    static func frame(for kind: Kind, elapsed: Double) -> Sample {
        let t = max(0, elapsed)
        let flightProgress: Double
        let openness: Double
        let finished: Bool

        switch kind {
        case .expand:
            let p = min(1, t / expandDuration)
            flightProgress = settleEase(p)
            openness = standardBezier(p)
            finished = t >= expandDuration
        case .collapse:
            let p = min(1, t / collapseDuration)
            flightProgress = standardBezier(p)
            openness = 1 - flightProgress
            finished = t >= collapseDuration
        }

        let backdropScale = 1 - (1 - gridScale) * CGFloat(openness)
        // 单层暗室幕叠加在背景上，逐像素等价于「背景压暗 (1 - 0.75 * openness) + 清理页淡入 openness」。
        let scrimAlpha = 1 - (1 - gridDimAlpha * openness) * (1 - openness)
        return Sample(
            flightProgress: flightProgress,
            openness: openness,
            backdropScale: backdropScale,
            scrimAlpha: scrimAlpha,
            showsFlight: kind == .expand || !finished,
            finished: finished
        )
    }

    static func interpolateRect(from: CGRect, to: CGRect, progress: Double) -> CGRect {
        let q = CGFloat(progress)
        return CGRect(
            x: from.minX + (to.minX - from.minX) * q,
            y: from.minY + (to.minY - from.minY) * q,
            width: max(1, from.width + (to.width - from.width) * q),
            height: max(1, from.height + (to.height - from.height) * q)
        )
    }

    /// 收回时目标格子不在视口内：从当前大图轻缩到 0.92 并淡出。
    static func fallbackCollapsePose(elapsed: Double) -> (scale: CGFloat, alpha: Double) {
        let t = max(0, elapsed)
        let q = standardBezier(min(1, t / collapseDuration))
        return (
            scale: 1 - (1 - fallbackCollapseEndScale) * CGFloat(q),
            alpha: 1 - q
        )
    }
}
