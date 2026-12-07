package com.winters.cleanphotos.feature.review

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size

import com.winters.cleanphotos.core.design.GestureTokens
import kotlin.math.abs
import kotlin.math.sign

/**
 * 清理页手势的纯计算（interaction.md「滑动手感硬性要求」），单位全部是 px / px·s⁻¹，
 * 由调用处按 density 把 GestureTokens 的 dp 换算好传进来。
 */
internal data class ReviewThresholds(
    val vertical: Float,
    val verticalFlingVelocity: Float,
    val minFlingDistance: Float,
    val horizontal: Float,
    val horizontalFlingVelocity: Float,
    val effectCap: Float,
    val edgeLength: Float,
)

internal enum class DragAxis { None, Horizontal, Vertical, Pan }

internal enum class VerticalRelease { Up, Down, None }

/**
 * 下滑收入底片袋的「直滑锁定 + 意图解锁」状态机（单位全部是 dp）。
 * 不能按绝对横移直接切袋，也不能靠屏幕边缘时压缩初始死区：单手右手大拇指天然靠右起手且下拉带弧线，
 * 那样会把正常直滑默认相册频繁判成误切隔壁相册。
 */
internal class DockSelectionTracker {
    var activeIndex: Int = 0
        private set
    var unlocked: Boolean = false
        private set
    /** 刚解锁这一帧超出解锁门槛的横向位移（带符号，dp），供照片横向微移无跳变衔接。 */
    var lastUnlockOverflowDp: Float = 0f
        private set

    private var startIndex: Int = 0
    private var targetCount: Int = 0
    private var widthDp: Float = 1f
    private var currentXDp: Float = 0f
    private var intentDxDp: Float = 0f
    private var slotPos: Float = 0f
    private var stepRightDp: Float = GestureTokens.DOCK_STEP_DP
    private var stepLeftDp: Float = GestureTokens.DOCK_STEP_DP

    fun reset(startIndex: Int, targetCount: Int, startXDp: Float, widthDp: Float) {
        this.targetCount = targetCount.coerceAtLeast(0)
        this.startIndex = if (this.targetCount > 0) startIndex.coerceIn(0, this.targetCount - 1) else 0
        this.activeIndex = this.startIndex
        this.widthDp = widthDp.coerceAtLeast(1f)
        this.currentXDp = startXDp
        this.unlocked = false
        this.lastUnlockOverflowDp = 0f
        this.intentDxDp = 0f
        this.slotPos = this.startIndex.toFloat()
        this.stepRightDp = GestureTokens.DOCK_STEP_DP
        this.stepLeftDp = GestureTokens.DOCK_STEP_DP
    }

    /**
     * 推进一帧竖拖位移（dp），返回本帧选中格是否发生变化。
     * [dyDp] 为累计向下位移；回到 0 及以上（转上滑垃圾桶）时立即复位回锁定默认袋。
     */
    fun onMove(dxDeltaDp: Float, dyDeltaDp: Float, dyDp: Float): Boolean {
        lastUnlockOverflowDp = 0f
        currentXDp += dxDeltaDp
        if (targetCount <= 1) {
            activeIndex = 0
            unlocked = false
            return false
        }
        if (unlocked && dyDp <= GestureTokens.DOCK_CANCEL_DP) {
            val changed = activeIndex != startIndex
            activeIndex = startIndex
            unlocked = false
            intentDxDp = 0f
            slotPos = startIndex.toFloat()
            return changed
        }
        if (dyDp <= 0f) {
            val changed = activeIndex != startIndex
            activeIndex = startIndex
            unlocked = false
            intentDxDp = 0f
            slotPos = startIndex.toFloat()
            return changed
        }
        if (!unlocked) {
            // 托盘尚未升起前不累计横向意图，滤掉刚按下锁轴后的起手漂移。
            if (dyDp <= GestureTokens.DOCK_ACTIVATION_DP) return false
            val coneAllowance = if (dyDeltaDp > 0f) dyDeltaDp * GestureTokens.DOCK_STRAIGHT_CONE_SLOPE else 0f
            val absDx = abs(dxDeltaDp)
            if (absDx > coneAllowance) {
                intentDxDp += sign(dxDeltaDp) * (absDx - coneAllowance)
            } else if (coneAllowance > absDx && intentDxDp != 0f) {
                val decay = (coneAllowance - absDx) * GestureTokens.DOCK_INTENT_DECAY
                intentDxDp = if (abs(intentDxDp) <= decay) 0f else intentDxDp - sign(intentDxDp) * decay
            }
            // 在最左或最右格时不向无格一侧累积反向债务，避免漂向边界后再往内侧横拨变沉。
            if (startIndex == 0 && intentDxDp < 0f) intentDxDp = 0f
            if (startIndex == targetCount - 1 && intentDxDp > 0f) intentDxDp = 0f

            if (abs(intentDxDp) < GestureTokens.DOCK_UNLOCK_DP) return false
            val dir = if (intentDxDp > 0f) 1 else -1
            val next = startIndex + dir
            if (next !in 0 until targetCount) return false

            val overflow = (abs(intentDxDp) - GestureTokens.DOCK_UNLOCK_DP) * dir
            val unlockXDp = currentXDp - overflow
            unlocked = true
            lastUnlockOverflowDp = overflow
            activeIndex = next
            val h = GestureTokens.DOCK_HYSTERESIS_FRACTION
            slotPos = startIndex + dir * (0.5f + h)

            val remRight = targetCount - 1 - activeIndex
            val roomRight = maxOf(0f, widthDp - GestureTokens.DOCK_EDGE_MARGIN_DP - unlockXDp)
            stepRightDp = if (remRight > 0) {
                (roomRight / remRight).coerceIn(GestureTokens.DOCK_MIN_STEP_DP, GestureTokens.DOCK_STEP_DP)
            } else {
                GestureTokens.DOCK_STEP_DP
            }
            val remLeft = activeIndex
            val roomLeft = maxOf(0f, unlockXDp - GestureTokens.DOCK_EDGE_MARGIN_DP)
            stepLeftDp = if (remLeft > 0) {
                (roomLeft / remLeft).coerceIn(GestureTokens.DOCK_MIN_STEP_DP, GestureTokens.DOCK_STEP_DP)
            } else {
                GestureTokens.DOCK_STEP_DP
            }
            if (overflow != 0f) {
                advanceSlots(overflow)
            }
            return true
        }

        val prev = activeIndex
        advanceSlots(dxDeltaDp)
        return activeIndex != prev
    }

    private fun advanceSlots(dxDp: Float) {
        val step = if (slotPos > startIndex || (slotPos == startIndex.toFloat() && dxDp >= 0f)) {
            stepRightDp
        } else {
            stepLeftDp
        }
        slotPos = (slotPos + dxDp / step).coerceIn(0f, (targetCount - 1).toFloat())
        val h = GestureTokens.DOCK_HYSTERESIS_FRACTION
        while (activeIndex < targetCount - 1 && slotPos >= activeIndex + 0.5f + h) {
            activeIndex++
        }
        while (activeIndex > 0 && slotPos <= activeIndex - 0.5f - h) {
            activeIndex--
        }
    }
}

internal object ReviewGestureMath {


    /** 水平翻页阈值：屏宽 12%，48–96dp。 */
    fun horizontalThreshold(widthPx: Float, minPx: Float, maxPx: Float): Float =
        (widthPx * GestureTokens.HORIZONTAL_THRESHOLD_FRACTION).coerceIn(minPx, maxPx)

    /** 越过 slop 后的方向：主轴至少是另一轴的 1.2 倍，否则继续等。 */
    /** 定方向那一刻交给 onDrag 的首段位移：沿选定轴、扣掉 touch slop（不足 slop 时为 0）。 */
    fun slopTrimmedStart(axis: DragAxis, total: Offset, slop: Float): Offset = when (axis) {
        DragAxis.Horizontal -> Offset(total.x - sign(total.x) * minOf(slop, abs(total.x)), 0f)
        DragAxis.Vertical -> Offset(0f, total.y - sign(total.y) * minOf(slop, abs(total.y)))
        else -> total
    }

    /** 抬起事件自带的位移该怎么处理。[startAxis] 非空 = 抬起前尚未定方向，需先补一次 onDragStart。 */
    data class UpDrag(val axis: DragAxis, val startAxis: Boolean, val delta: Offset)

    /**
     * 抬起事件里的最后一段位移（主线程忙时多个 MOVE 合并、或抬起点与最后一个 MOVE 不同）也要算进拖动，
     * 否则快速连滑会把过阈值的一下判成没过阈值甚至点按。[total] 已含 [upDelta]。返回 null = 无需处理。
     */
    fun upEventDrag(axis: DragAxis, total: Offset, upDelta: Offset, slop: Float, zoomed: Boolean): UpDrag? {
        if (upDelta == Offset.Zero) return null
        if (axis != DragAxis.None) return UpDrag(axis, startAxis = false, delta = upDelta)
        if (total.getDistance() <= slop) return null
        // 放大后整段位移只出现在抬起事件里时，按平移处理，不能当成点按或双击。
        if (zoomed) return UpDrag(DragAxis.Pan, startAxis = true, delta = slopTrimmedStart(DragAxis.Pan, total, slop))
        val decided = axisOf(total.x, total.y)
        if (decided == DragAxis.None) return null
        return UpDrag(decided, startAxis = true, delta = slopTrimmedStart(decided, total, slop))
    }

    fun axisOf(dx: Float, dy: Float): DragAxis = when {
        abs(dx) >= abs(dy) * GestureTokens.DIRECTION_RATIO -> DragAxis.Horizontal
        abs(dy) >= abs(dx) * GestureTokens.DIRECTION_RATIO -> DragAxis.Vertical
        else -> DragAxis.None
    }

    /**
     * 上滑移入垃圾桶，下滑收入底片袋。松手距离过阈值，或朝该方向的速度过甩动阈值且位移至少 24dp；
     * 若下滑已明确横拨解锁选袋（[dockUnlocked]），托盘仍开着时选好直接松手即提交，反向用力上甩仍取消。
     * 速度与位移方向相反（往回甩）不触发。
     */
    fun verticalRelease(dy: Float, vy: Float, t: ReviewThresholds, dockUnlocked: Boolean = false): VerticalRelease {
        val byDockSelect = dockUnlocked && dy > 0f
        val byDistance = abs(dy) > t.vertical || byDockSelect
        val byFling = abs(dy) >= t.minFlingDistance && abs(vy) > t.verticalFlingVelocity && sign(vy) == sign(dy)
        if (!byDistance && !byFling) return VerticalRelease.None
        if (byDistance && vy != 0f && sign(vy) != sign(dy) && abs(vy) > t.verticalFlingVelocity) return VerticalRelease.None
        return if (dy < 0f) VerticalRelease.Up else VerticalRelease.Down
    }

    /**
     * 左右松手：返回 -1 = 去下一张（左滑），1 = 去上一张（右滑），0 = 回位。
     * 距离过阈值，或朝该方向甩动速度过 600dp/s；朝反方向用力甩回时不翻。
     */
    fun horizontalRelease(dx: Float, vx: Float, t: ReviewThresholds): Int {
        if (dx == 0f) return 0
        val sameDir = vx == 0f || sign(vx) == sign(dx)
        val byFling = abs(vx) > t.horizontalFlingVelocity && sign(vx) == sign(dx)
        val byDistance = abs(dx) > t.horizontal && (sameDir || abs(vx) <= t.horizontalFlingVelocity)
        return if (byFling || byDistance) sign(dx).toInt() else 0
    }

    /** 拖动进度 0..1（封顶 170dp）。 */
    fun effectFraction(dy: Float, t: ReviewThresholds): Float = (abs(dy) / t.effectCap).coerceIn(0f, 1f)

    /** 决定 3：上下都随距离 1 → 0.9。 */
    fun dragScale(dy: Float, t: ReviewThresholds): Float =
        1f - (1f - GestureTokens.DRAG_MIN_SCALE) * effectFraction(dy, t)

    /** 决定 4：上滑饱和 1 → 0.35，连续变化，过阈值不跳档。 */
    fun dragSaturation(dy: Float, t: ReviewThresholds): Float =
        if (dy >= 0f) 1f else 1f - (1f - GestureTokens.DRAG_MIN_SATURATION) * effectFraction(dy, t)

    /** 决定 4：上滑亮度 1 → 0.55。 */
    fun dragBrightness(dy: Float, t: ReviewThresholds): Float =
        if (dy >= 0f) 1f else 1f - (1f - GestureTokens.DRAG_MIN_BRIGHTNESS) * effectFraction(dy, t)

    /** 提示圆描边进度 = 距离 / 阈值。 */
    fun cueProgress(dy: Float, t: ReviewThresholds): Float = (abs(dy) / t.vertical).coerceIn(0f, 1f)

    /** 左右翻页进入页亮度 0.7 → 1，随位移。 */
    fun enteringBrightness(dx: Float, width: Float): Float {
        val f = (abs(dx) / width).coerceIn(0f, 1f)
        return GestureTokens.PAGE_ENTER_BRIGHTNESS + (1f - GestureTokens.PAGE_ENTER_BRIGHTNESS) * f
    }

    /** 会话首尾越界阻尼（决定 1：一天首尾不阻尼，只在整个会话首尾）。 */
    fun horizontalOffset(rawDx: Float, hasPrevious: Boolean, hasNext: Boolean, t: ReviewThresholds): Float = when {
        rawDx > 0f && !hasPrevious -> GestureTokens.edgeResistance(rawDx, t.edgeLength)
        rawDx < 0f && !hasNext -> GestureTokens.edgeResistance(rawDx, t.edgeLength)
        else -> rawDx
    }

    /** 照片保持原比例 Fit 进容器后的尺寸；宽高未知时返回容器尺寸（内容在容器里按 Fit 画）。 */
    fun fitSize(photoWidth: Int?, photoHeight: Int?, containerWidth: Float, containerHeight: Float): Size {
        if (photoWidth == null || photoHeight == null) return Size(containerWidth, containerHeight)
        val scale = minOf(containerWidth / photoWidth, containerHeight / photoHeight)
        return Size(photoWidth * scale, photoHeight * scale)
    }
}
