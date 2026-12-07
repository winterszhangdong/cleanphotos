import CoreGraphics
import Foundation

/// 放大超过 1× 时给当前这一张另解的清楚图（Android `zoomAddsDetail` + `sharpStillSize`）。
/// 目标是放大到上限时照片在屏幕上的像素大小，不超过原图。按照片自己的显示矩形算，
/// 不能按屏幕长边的方框算：长截图 Fit 后只剩一条，方框给的宽度和一倍那张差不多，放大还是糊。
enum ZoomDecode {
    /// 原图至少比一倍那张大这么多倍才另解，差得少解出来看不出区别。
    static let minGain: CGFloat = 1.2

    /// `fit` 是一倍显示大小（点），`scale` 是屏幕倍数。不值得另解时返回 nil。
    static func target(pixelWidth: Int, pixelHeight: Int, fit: CGSize, scale: CGFloat, zoomMax: CGFloat) -> CGSize? {
        guard pixelWidth > 0, pixelHeight > 0, fit.width > 0, fit.height > 0, scale > 0 else { return nil }
        let shownW = fit.width * scale
        let shownH = fit.height * scale
        let original = CGSize(width: pixelWidth, height: pixelHeight)
        guard max(original.width, original.height) >= max(shownW, shownH) * minGain else { return nil }
        let k = min(max(1, zoomMax), original.width / shownW, original.height / shownH)
        return CGSize(width: (shownW * k).rounded(.up), height: (shownH * k).rounded(.up))
    }
}
/// 垃圾桶预览邻页。先把下标夹进当前列表，空列表不产生区间。
/// Swift 闭区间要求下界 ≤ 上界；列表被系统相册一次删短时，不能用旧下标直接拼 `...`。
enum TrashPreviewWindow {
    static func clampedIndex(_ index: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return min(max(0, index), count - 1)
    }

    /// 当前张和左右各一张。空列表为空数组，下标永远落在 `0..<count`。
    static func neighbors(index: Int, count: Int) -> [Int] {
        span(index: index, count: count, radius: 1)
    }

    static func span(index: Int, count: Int, radius: Int) -> [Int] {
        guard let i = clampedIndex(index, count: count) else { return [] }
        let lower = max(0, i - radius)
        let upper = min(count - 1, i + radius)
        return Array(lower...upper)
    }
}

/// 垃圾桶预览的照片槽。状态栏之下 144pt 起的正方形，宽 = 安全区宽。
/// 文件信息在方框下沿再往下 16pt，所以 Fit 进去的照片碰不到字。
enum TrashPreviewWell {
    static let top: CGFloat = 144
    static let metaGap: CGFloat = 16
    static let actionBottom: CGFloat = 40
    static let side: CGFloat = 24

    struct Box: Equatable {
        var top: CGFloat
        var size: CGFloat
        var metaTop: CGFloat
        var bottom: CGFloat { top + size }
    }

    static func box(width: CGFloat) -> Box {
        Box(top: top, size: width, metaTop: top + width + metaGap)
    }
}

/// 清理页松手时要不要用最终 translation。捏合单独收尾，不并进平移或上下滑。
enum ReviewGestureEnd {
    enum Axis: Equatable { case horizontal, vertical, pan }
    enum Finish: Equatable {
        /// 方向已定，或抬手时才补定方向：调用方用这次的 translation 重算位移再释放。
        case sample
        /// 放大后的平移。偏移是 panBase + 最终 translation，还没按视口夹取。
        case pan(CGSize)
        /// 这次触摸里捏合过。clearPan 表示拖动轴还停在平移上，调用方只清轴，不提交滑动。
        case pinch(clearPan: Bool)
    }

    static func finish(pinched: Bool, axis: Axis?, translation: CGSize, panBase: CGSize) -> Finish {
        if pinched { return .pinch(clearPan: axis == .pan) }
        if axis == .pan { return .pan(panOffset(base: panBase, translation: translation)) }
        return .sample
    }

    /// 跟手位移：总 translation 减去定方向时扣掉的死区。松手和拖动中用同一个式子。
    static func displacement(raw: CGFloat, slop: CGFloat) -> CGFloat { raw - slop }

    static func panOffset(base: CGSize, translation: CGSize) -> CGSize {
        CGSize(width: base.width + translation.width, height: base.height + translation.height)
    }
}

/// 左右翻页时先把位移接上，再把位移弹回 0。画面停在松手那一帧，不跳。
enum ReviewPageShift {
    /// direction -1 下一张：加上屏宽。direction +1 上一张：减去屏宽。
    static func connectedOffset(dx: CGFloat, direction: Int, width: CGFloat) -> CGFloat {
        dx + CGFloat(direction < 0 ? 1 : -1) * width
    }
}

/// 放大后拖动的边界。fit 用扣除上下安全区后的方框，和清理页照片的实际矩形一致。
enum ZoomClamp {
    struct Fit: Equatable {
        var size: CGSize
        var centerShiftY: CGFloat
    }

    static func fit(pixelWidth: Int, pixelHeight: Int, screen: CGSize, top: CGFloat, bottom: CGFloat) -> Fit {
        let box = CGSize(width: screen.width, height: screen.height - top - bottom)
        let shift = (top - bottom) / 2
        guard pixelWidth > 0, pixelHeight > 0, box.width > 0, box.height > 0 else {
            return Fit(size: .zero, centerShiftY: shift)
        }
        let s = min(box.width / CGFloat(pixelWidth), box.height / CGFloat(pixelHeight))
        return Fit(size: CGSize(width: CGFloat(pixelWidth) * s, height: CGFloat(pixelHeight) * s), centerShiftY: shift)
    }

    /// 屏幕坐标里把缩放后的照片边限制在视口内。某一轴缩放后仍不比视口宽/高，这一轴不能拖。
    /// 竖直方向要扣掉安全区造成的中心偏移（渲染时先偏移再绕屏幕中心缩放）。
    static func offset(proposed: CGSize, zoom: CGFloat, fit: CGSize, screen: CGSize, centerShiftY: CGFloat) -> CGSize {
        guard zoom > 1, fit.width > 0, fit.height > 0 else { return .zero }
        let visualW = fit.width * zoom
        let visualH = fit.height * zoom
        let ox: CGFloat
        if visualW <= screen.width {
            ox = 0
        } else {
            let limit = (visualW - screen.width) / 2
            ox = min(limit, max(-limit, proposed.width))
        }
        let oy: CGFloat
        if visualH <= screen.height {
            oy = 0
        } else {
            let shift = centerShiftY * zoom
            let limit = (visualH - screen.height) / 2
            oy = min(limit - shift, max(-limit - shift, proposed.height))
        }
        return CGSize(width: ox, height: oy)
    }
}

/// 多选刷新后保留的 id。范围是当天完整列表，不是格子上画出来的前几张。
enum SelectionPrune {
    static func remaining(selected: Set<String>, scope: Set<String>) -> Set<String> {
        selected.intersection(scope)
    }
}

/// 图库还在吐首屏时不打开清理会话，避免把不完整队列写进账本。已打开的会话也不换一批照片重建。
enum ReviewOpenGate {
    static func allows(partial: Bool, sessionOpen: Bool) -> Bool {
        !partial && !sessionOpen
    }
}

/// iOS 左侧边缘向右滑动返回的纯数学判定：热区、方向锁、提交/取消、视差与暗幕/阴影进度。
enum EdgeSwipeBackRules {
    static let edgeWidth: CGFloat = 24
    static let directionRatio: CGFloat = 1.2
    static let activationSlop: CGFloat = 6
    static let commitFraction: CGFloat = 0.35
    static let commitVelocity: CGFloat = 500
    static let cancelVelocity: CGFloat = -500
    static let parallaxFraction: CGFloat = 0.28
    static let maxScrimOpacity: Double = 0.32
    static let maxShadowOpacity: Double = 0.32
    static let shadowWidth: CGFloat = 18

    enum DirectionDecision: Equatable {
        case undecided
        case accept
        case reject
    }

    static func isInEdgeZone(startX: CGFloat, edgeWidth: CGFloat = edgeWidth) -> Bool {
        startX >= 0 && startX <= edgeWidth
    }

    static func decideDirection(dx: CGFloat, dy: CGFloat) -> DirectionDecision {
        if dx < -activationSlop * 0.5 {
            return .reject
        }
        let absX = abs(dx)
        let absY = abs(dy)
        if absY >= activationSlop && absY >= absX * directionRatio {
            return .reject
        }
        if dx >= activationSlop && dx >= absY * directionRatio {
            return .accept
        }
        return .undecided
    }

    static func progress(translationX: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return min(1, max(0, translationX / width))
    }

    static func shouldCommit(translationX: CGFloat, velocityX: CGFloat, width: CGFloat) -> Bool {
        guard width > 0 else { return false }
        let tx = max(0, translationX)
        if tx > 0 && velocityX >= commitVelocity {
            return true
        }
        if velocityX <= cancelVelocity {
            return false
        }
        return tx >= width * commitFraction
    }

    static func backdropOffset(progress: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let p = min(1, max(0, progress))
        return -width * parallaxFraction * (1 - p)
    }

    static func scrimOpacity(progress: CGFloat) -> Double {
        let p = min(1, max(0, progress))
        return maxScrimOpacity * Double(1 - p)
    }

    static func shadowOpacity(progress: CGFloat) -> Double {
        let p = min(1, max(0, progress))
        return maxShadowOpacity * Double(1 - p)
    }
}

/// 网格多选免长按拖选与垃圾桶全选的纯规则。
enum GridDragSelectRules {
    static let horizontalRatio: CGFloat = 1.5
    static let activationSlop: CGFloat = 10
    static let edgeZone: CGFloat = 64
    static let maxAutoScrollStep: CGFloat = 14

    enum DirectionDecision: Equatable {
        case undecided
        case horizontalSelect
        case verticalScroll
    }

    static func decideDirection(dx: CGFloat, dy: CGFloat, slop: CGFloat = activationSlop) -> DirectionDecision {
        if hypot(dx, dy) < slop { return .undecided }
        let absX = abs(dx)
        let absY = abs(dy)
        return absX >= absY * horizontalRatio ? .horizontalSelect : .verticalScroll
    }

    static func applyRange(
        base: Set<String>,
        order: [String],
        anchorIndex: Int,
        currentIndex: Int,
        selecting: Bool
    ) -> Set<String> {
        guard order.indices.contains(anchorIndex), order.indices.contains(currentIndex) else {
            return base
        }
        let lo = min(anchorIndex, currentIndex)
        let hi = max(anchorIndex, currentIndex)
        var next = base
        if selecting {
            next.reserveCapacity(base.count + (hi - lo + 1))
            for idx in lo...hi {
                next.insert(order[idx])
            }
        } else {
            for idx in lo...hi {
                next.remove(order[idx])
            }
        }
        return next
    }

    static func isAllSelected(selected: Set<String>, allIds: [String]) -> Bool {
        !allIds.isEmpty && allIds.allSatisfy { selected.contains($0) }
    }

    static func toggleSelectAll(selected: Set<String>, allIds: [String]) -> Set<String> {
        guard !allIds.isEmpty else { return [] }
        return isAllSelected(selected: selected, allIds: allIds) ? [] : Set(allIds)
    }
}

enum ReviewFilingGesture {
    /// 托盘浮现阈值（与最小甩动位移一致，24pt），未到此深度前不累计横向选袋意图。
    static let activation: CGFloat = 24
    /// 解锁选袋后的取消回推高度（8pt）：低于托盘浮现阈值，避免横扫拇指轻微上弧误收托盘；推回此处以内收起托盘并取消提交。
    static let cancelHeight: CGFloat = 8
    /// 直滑保护锥斜率：每往下拉 1pt 允许 0.35pt（约 19.3°）的拇指自然弧线漂移，不计入切袋意图。
    static let straightConeSlope: CGFloat = 0.35
    /// 仍在直滑保护锥内继续下拉时，既有少量横向意图朝 0 衰减的比例，防止偶发抖动累积成误切。
    static let intentDecay: CGFloat = 0.5
    /// 突破默认袋锁定所需的净横向意图位移（恒定值，靠屏幕边缘起手也不压缩）。
    static let unlockDistance: CGFloat = 36
    /// 解锁进入选袋态后，手边有余量时每格的横移步长。
    static let step: CGFloat = 46
    /// 解锁后靠屏幕边缘时步长压缩的下限，避免贴边连跳多格。
    static let minStep: CGFloat = 24
    /// 解锁后每格边界的回滞比例（占单格步长，双侧共 0.36 格防抖）。
    static let hysteresisFraction: CGFloat = 0.18
    /// 解锁后计算靠边剩余步长时保留的屏幕左右安全边距。
    static let edgeMargin: CGFloat = 20

    enum Action: Equatable { case trash, file }

    static func action(dy: CGFloat) -> Action? {
        if dy == 0 { return nil }
        return dy < 0 ? .trash : .file
    }

    static func showsTargets(dy: CGFloat, unlocked: Bool = false) -> Bool {
        unlocked ? dy > cancelHeight : dy > activation
    }

    /// 下滑收入底片袋的「直滑锁定 + 意图解锁」状态机，与安卓 `DockSelectionTracker` 同一套算法（单位全部是 pt）。
    /// 不能按绝对横移直接切袋，也不能靠屏幕边缘时压缩初始死区：单手右手大拇指天然靠右起手且下拉带弧线，
    /// 那样会把正常直滑默认相册频繁判成误切隔壁相册。
    struct DockSelectionTracker {
        private(set) var activeIndex: Int = 0
        private(set) var unlocked: Bool = false
        private(set) var lastUnlockOverflow: CGFloat = 0

        private var startIndex: Int = 0
        private var targetCount: Int = 0
        private var width: CGFloat = 1
        private var currentX: CGFloat = 0
        private var intentDx: CGFloat = 0
        private var slotPos: CGFloat = 0
        private var stepRight: CGFloat = ReviewFilingGesture.step
        private var stepLeft: CGFloat = ReviewFilingGesture.step

        mutating func reset(startIndex: Int, targetCount: Int, startX: CGFloat, width: CGFloat) {
            self.targetCount = max(0, targetCount)
            self.startIndex = self.targetCount > 0 ? min(max(0, startIndex), self.targetCount - 1) : 0
            self.activeIndex = self.startIndex
            self.width = max(1, width)
            self.currentX = startX
            self.unlocked = false
            self.lastUnlockOverflow = 0
            self.intentDx = 0
            self.slotPos = CGFloat(self.startIndex)
            self.stepRight = ReviewFilingGesture.step
            self.stepLeft = ReviewFilingGesture.step
        }

        /// 推进一帧竖拖位移（pt），返回本帧选中格是否发生变化。
        /// `dy` 为累计向下位移；解锁后推回 `cancelHeight` 以内或未解锁推回 0 及以上时复位回锁定默认袋。
        @discardableResult
        mutating func onMove(dxDelta: CGFloat, dyDelta: CGFloat, dy: CGFloat) -> Bool {
            lastUnlockOverflow = 0
            currentX += dxDelta
            guard targetCount > 1 else {
                activeIndex = 0
                unlocked = false
                return false
            }
            if unlocked && dy <= ReviewFilingGesture.cancelHeight {
                let changed = activeIndex != startIndex
                activeIndex = startIndex
                unlocked = false
                intentDx = 0
                slotPos = CGFloat(startIndex)
                return changed
            }
            if dy <= 0 {
                let changed = activeIndex != startIndex
                activeIndex = startIndex
                unlocked = false
                intentDx = 0
                slotPos = CGFloat(startIndex)
                return changed
            }
            if !unlocked {
                // 托盘尚未升起前不累计横向意图，滤掉刚按下锁轴后的起手漂移。
                guard dy > ReviewFilingGesture.activation else { return false }
                let coneAllowance: CGFloat = dyDelta > 0 ? dyDelta * ReviewFilingGesture.straightConeSlope : 0
                let absDx = abs(dxDelta)
                if absDx > coneAllowance {
                    intentDx += (dxDelta >= 0 ? 1 : -1) * (absDx - coneAllowance)
                } else if coneAllowance > absDx && intentDx != 0 {
                    let decay = (coneAllowance - absDx) * ReviewFilingGesture.intentDecay
                    if abs(intentDx) <= decay {
                        intentDx = 0
                    } else {
                        intentDx -= (intentDx >= 0 ? 1 : -1) * decay
                    }
                }
                // 在最左或最右格时不向无格一侧累积反向债务，避免漂向边界后再往内侧横拨变沉。
                if startIndex == 0 && intentDx < 0 { intentDx = 0 }
                if startIndex == targetCount - 1 && intentDx > 0 { intentDx = 0 }

                guard abs(intentDx) >= ReviewFilingGesture.unlockDistance else { return false }
                let dir = intentDx > 0 ? 1 : -1
                let next = startIndex + dir
                guard next >= 0 && next < targetCount else { return false }

                let overflow = (abs(intentDx) - ReviewFilingGesture.unlockDistance) * CGFloat(dir)
                let unlockX = currentX - overflow
                unlocked = true
                lastUnlockOverflow = overflow
                activeIndex = next
                let h = ReviewFilingGesture.hysteresisFraction
                slotPos = CGFloat(startIndex) + CGFloat(dir) * (0.5 + h)

                let remRight = targetCount - 1 - activeIndex
                let roomRight = max(0, width - ReviewFilingGesture.edgeMargin - unlockX)
                if remRight > 0 {
                    stepRight = min(ReviewFilingGesture.step, max(ReviewFilingGesture.minStep, roomRight / CGFloat(remRight)))
                } else {
                    stepRight = ReviewFilingGesture.step
                }
                let remLeft = activeIndex
                let roomLeft = max(0, unlockX - ReviewFilingGesture.edgeMargin)
                if remLeft > 0 {
                    stepLeft = min(ReviewFilingGesture.step, max(ReviewFilingGesture.minStep, roomLeft / CGFloat(remLeft)))
                } else {
                    stepLeft = ReviewFilingGesture.step
                }
                if overflow != 0 {
                    advanceSlots(dx: overflow)
                }
                return true
            }

            let prev = activeIndex
            advanceSlots(dx: dxDelta)
            return activeIndex != prev
        }

        private mutating func advanceSlots(dx: CGFloat) {
            let startPos = CGFloat(startIndex)
            let step = (slotPos > startPos || (slotPos == startPos && dx >= 0)) ? stepRight : stepLeft
            slotPos = min(CGFloat(targetCount - 1), max(0, slotPos + dx / step))
            let h = ReviewFilingGesture.hysteresisFraction
            while activeIndex < targetCount - 1 && slotPos >= CGFloat(activeIndex) + 0.5 + h {
                activeIndex += 1
            }
            while activeIndex > 0 && slotPos <= CGFloat(activeIndex) - 0.5 - h {
                activeIndex -= 1
            }
        }
    }
}
