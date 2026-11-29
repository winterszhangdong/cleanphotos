import Foundation

/// 清空后溶解的时间表（对齐 Android TrashDissolveGrid / MotionDurations / dissolveClockMillis）。
enum DissolveTiming {
    static let item = 0.38       // DISSOLVE_ITEM
    static let stagger = 0.06    // DISSOLVE_STAGGER
    static let bytesRollDuration: Double = 0.9
    /// Android 只数可见项；一屏约 5 行 × 3
    static let maxVisible = 15
    /// 第 i 张的起点：第 0 项是 header，所以从 (i+1)·60ms 起
    static func start(index i: Int) -> Double { Double(i + 1) * stagger }
    /// 时钟总长 = 最后一张可见格子的起点 + 一整格（之前少一个步长，最后一张停在半溶解）
    static func clockEnd(count: Int) -> Double {
        let visible = min(count, maxVisible)
        return visible > 0 ? start(index: visible - 1) + item : item
    }
    static func effectiveIndex(visibleOrder: Int) -> Int {
        min(max(0, visibleOrder), maxVisible - 1)
    }
    /// 「可释放」900ms 三次减速滚到 0。
    static func remainingBytes(initial: Int64, elapsed: Double) -> Int64 {
        let clampedInitial = max(0, initial)
        guard bytesRollDuration > 0, clampedInitial > 0 else { return 0 }
        let p = min(1, max(0, elapsed / bytesRollDuration))
        if p >= 1 { return 0 }
        return Int64(Double(clampedInitial) * pow(1 - p, 3))
    }
    /// 第 i 张的线性进度 0…1（视图里再套加速离场曲线）
    static func linearProgress(index i: Int, clock: Double) -> Double {
        min(1, max(0, (clock - start(index: i)) / item))
    }
}
