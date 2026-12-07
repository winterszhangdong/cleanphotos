package com.winters.cleanphotos.feature.review

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** 清理页手势纯计算（interaction.md「滑动手感硬性要求」，决定 3 / 4）。px 以 density = 1 计。 */
class ReviewGestureMathTest {
    private val t = ReviewThresholds(
        vertical = 120f, verticalFlingVelocity = 800f, minFlingDistance = 24f,
        horizontal = 60f, horizontalFlingVelocity = 600f, effectCap = 170f, edgeLength = 120f,
    )

    @Test fun `水平阈值_屏宽 12 百分比限制在 48 到 96`() {
        assertEquals(48f, ReviewGestureMath.horizontalThreshold(300f, 48f, 96f), 0.01f)
        assertEquals(60f, ReviewGestureMath.horizontalThreshold(500f, 48f, 96f), 0.01f)
        assertEquals(96f, ReviewGestureMath.horizontalThreshold(1200f, 48f, 96f), 0.01f)
    }

    @Test fun `方向锁定_主轴需 1_2 倍`() {
        assertEquals(DragAxis.Horizontal, ReviewGestureMath.axisOf(12f, 10f))
        assertEquals(DragAxis.Vertical, ReviewGestureMath.axisOf(-3f, -10f))
        assertEquals(DragAxis.None, ReviewGestureMath.axisOf(10f, 10f))
    }

    @Test fun `上下松手_距离过阈值或甩动过速度且至少 24`() {
        assertEquals(VerticalRelease.Up, ReviewGestureMath.verticalRelease(-130f, 0f, t))
        assertEquals(VerticalRelease.Down, ReviewGestureMath.verticalRelease(30f, 1200f, t))
        assertEquals(VerticalRelease.None, ReviewGestureMath.verticalRelease(-20f, -2000f, t))
        assertEquals(VerticalRelease.None, ReviewGestureMath.verticalRelease(-100f, 0f, t))
    }

    @Test fun `上下松手_过了阈值但用力往回甩不触发`() {
        assertEquals(VerticalRelease.None, ReviewGestureMath.verticalRelease(-150f, 1500f, t))
    }

    @Test fun `上下松手_已解锁选袋时浅拉直接提交_反向用力上甩仍取消`() {
        assertEquals(VerticalRelease.None, ReviewGestureMath.verticalRelease(40f, 0f, t, dockUnlocked = false))
        assertEquals(VerticalRelease.Down, ReviewGestureMath.verticalRelease(40f, 0f, t, dockUnlocked = true))
        assertEquals(VerticalRelease.None, ReviewGestureMath.verticalRelease(40f, -1200f, t, dockUnlocked = true))
        assertEquals(VerticalRelease.None, ReviewGestureMath.verticalRelease(0f, 0f, t, dockUnlocked = true))
    }

    @Test fun `左右松手_距离或速度_反向甩回不翻`() {
        assertEquals(-1, ReviewGestureMath.horizontalRelease(-70f, 0f, t))
        assertEquals(1, ReviewGestureMath.horizontalRelease(20f, 900f, t))
        assertEquals(0, ReviewGestureMath.horizontalRelease(-70f, 900f, t))
        assertEquals(0, ReviewGestureMath.horizontalRelease(-30f, -100f, t))
        assertEquals(0, ReviewGestureMath.horizontalRelease(0f, 0f, t))
    }

    @Test fun `决定3_上下都随距离缩到 0_9`() {
        assertEquals(1f, ReviewGestureMath.dragScale(0f, t), 0.001f)
        assertEquals(0.9f, ReviewGestureMath.dragScale(-170f, t), 0.001f)
        assertEquals(0.9f, ReviewGestureMath.dragScale(400f, t), 0.001f)
        assertEquals(0.95f, ReviewGestureMath.dragScale(85f, t), 0.001f)
    }

    @Test fun `决定4_上滑饱和亮度连续变化_过阈值不跳档_下滑不变`() {
        var prevS = 1f; var prevB = 1f
        var y = 0f
        while (y <= 200f) {
            val s = ReviewGestureMath.dragSaturation(-y, t)
            val b = ReviewGestureMath.dragBrightness(-y, t)
            assertTrue(s <= prevS && prevS - s < 0.02f)
            assertTrue(b <= prevB && prevB - b < 0.02f)
            prevS = s; prevB = b; y += 1f
        }
        assertEquals(0.35f, ReviewGestureMath.dragSaturation(-170f, t), 0.001f)
        assertEquals(0.55f, ReviewGestureMath.dragBrightness(-170f, t), 0.001f)
        assertEquals(1f, ReviewGestureMath.dragSaturation(170f, t), 0.001f)
    }

    @Test fun `左右翻页进入页亮度 0_7 到 1`() {
        assertEquals(0.7f, ReviewGestureMath.enteringBrightness(0f, 1000f), 0.001f)
        assertEquals(1f, ReviewGestureMath.enteringBrightness(-1000f, 1000f), 0.001f)
    }

    @Test fun `越界阻尼只在会话首尾`() {
        assertEquals(50f, ReviewGestureMath.horizontalOffset(50f, hasPrevious = true, hasNext = true, t = t), 0.001f)
        assertTrue(ReviewGestureMath.horizontalOffset(50f, hasPrevious = false, hasNext = true, t = t) < 50f)
        assertTrue(ReviewGestureMath.horizontalOffset(-50f, hasPrevious = true, hasNext = false, t = t) > -50f)
    }

    // —— 抬起事件自带位移（P5 连滑丢操作）——

    @Test fun `抬起位移_已在拖动时整段计入`() {
        val up = ReviewGestureMath.upEventDrag(DragAxis.Vertical, Offset(0f, 700f), Offset(0f, 511f), slop = 8f, zoomed = false)!!
        assertEquals(DragAxis.Vertical, up.axis)
        assertFalse(up.startAxis)
        assertEquals(511f, up.delta.y, 0.001f)
    }

    @Test fun `抬起位移_尚未定方向时补开始拖动并扣 slop`() {
        // 整段 700px 只出现在抬起事件里：以前会被当成点按
        val up = ReviewGestureMath.upEventDrag(DragAxis.None, Offset(0f, -700f), Offset(0f, -700f), slop = 8f, zoomed = false)!!
        assertEquals(DragAxis.Vertical, up.axis)
        assertTrue(up.startAxis)
        assertEquals(-692f, up.delta.y, 0.001f)
        assertEquals(0f, up.delta.x, 0.001f)
    }

    @Test fun `抬起位移_为零或不足 slop 或方向不明时不处理`() {
        assertNull(ReviewGestureMath.upEventDrag(DragAxis.Vertical, Offset(0f, 300f), Offset.Zero, 8f, false))
        assertNull(ReviewGestureMath.upEventDrag(DragAxis.None, Offset(0f, 5f), Offset(0f, 5f), 8f, false))
        assertNull(ReviewGestureMath.upEventDrag(DragAxis.None, Offset(0f, 5f), Offset(0f, 5f), 8f, zoomed = true))
        assertNull(ReviewGestureMath.upEventDrag(DragAxis.None, Offset(100f, 100f), Offset(100f, 100f), 8f, false))
    }

    @Test fun `抬起位移_放大后尚未定方向时整段按平移`() {
        val up = ReviewGestureMath.upEventDrag(DragAxis.None, Offset(0f, 300f), Offset(0f, 300f), 8f, zoomed = true)!!
        assertEquals(DragAxis.Pan, up.axis)
        assertTrue(up.startAxis)
        assertEquals(0f, up.delta.x, 0.001f)
        assertEquals(300f, up.delta.y, 0.001f)
    }

    @Test fun `抬起位移_横向同样计入`() {
        val up = ReviewGestureMath.upEventDrag(DragAxis.None, Offset(-400f, 10f), Offset(-400f, 10f), slop = 8f, zoomed = false)!!
        assertEquals(DragAxis.Horizontal, up.axis)
        assertEquals(-392f, up.delta.x, 0.001f)
        assertEquals(0f, up.delta.y, 0.001f)
    }

    @Test fun `照片 Fit 尺寸_横图按宽撑满_竖图按高撑满`() {
        val wide = ReviewGestureMath.fitSize(4000, 3000, 1080f, 2400f)
        assertEquals(1080f, wide.width, 0.01f)
        assertEquals(810f, wide.height, 0.01f)
        val tall = ReviewGestureMath.fitSize(1000, 4000, 1080f, 2400f)
        assertEquals(600f, tall.width, 0.01f)
        assertEquals(2400f, tall.height, 0.01f)
    }

    @Test fun `照片 Fit 尺寸_宽高未知时等于容器`() {
        val unknown = ReviewGestureMath.fitSize(null, 3000, 1080f, 2400f)
        assertEquals(1080f, unknown.width, 0.01f)
        assertEquals(2400f, unknown.height, 0.01f)
    }

    // —— 下滑直滑锁定 + 意图解锁切袋 ——

    private fun tracker(start: Int, startX: Float = 200f, width: Float = 400f, count: Int = 5) =
        DockSelectionTracker().apply { reset(start, count, startX, width) }

    @Test fun `选袋_托盘未浮现前横向漂移不累计_也不解锁`() {
        val t = tracker(start = 1)
        // dy 还在 24dp 以内，哪怕横向挪了 50dp 也不算进入选袋
        assertFalse(t.onMove(dxDeltaDp = 50f, dyDeltaDp = 20f, dyDp = 20f))
        assertFalse(t.unlocked)
        assertEquals(1, t.activeIndex)
    }

    @Test fun `选袋_单手弧线直滑与微斜快甩_始终锁定默认袋`() {
        // 模拟右手拇指靠右起手（x = 340 / 400）向下拉 160dp，同时向左偏斜 48dp（约 17°）
        val t = tracker(start = 2, startX = 340f)
        var dy = 0f
        repeat(16) {
            dy += 10f
            assertFalse(t.onMove(dxDeltaDp = -3f, dyDeltaDp = 10f, dyDp = dy))
            assertFalse(t.unlocked)
            assertEquals(2, t.activeIndex)
        }
        // 即便是靠右起手往右小偏（15dp / 100dp），也不再因为边缘压缩而跳格
        val edge = tracker(start = 0, startX = 370f)
        dy = 0f
        repeat(10) {
            dy += 10f
            assertFalse(edge.onMove(dxDeltaDp = 1.5f, dyDeltaDp = 10f, dyDp = dy))
            assertEquals(0, edge.activeIndex)
        }
    }

    @Test fun `选袋_靠边起手不压缩初始解锁门槛`() {
        // 即使离屏幕右边只剩 30dp（startX = 370 / 400），横移 20dp 依然不解锁
        val t = tracker(start = 0, startX = 370f)
        t.onMove(0f, 50f, 50f)
        assertFalse(t.onMove(20f, 0f, 50f))
        assertFalse(t.unlocked)
        assertEquals(0, t.activeIndex)
        // 明确推满 36dp 才解锁
        assertTrue(t.onMove(16f, 0f, 50f))
        assertTrue(t.unlocked)
        assertEquals(1, t.activeIndex)
    }

    @Test fun `选袋_下拉后刻意横拨过 36dp 解锁_之后每格步长均匀`() {
        val t = tracker(start = 0, startX = 120f, width = 400f, count = 5)
        t.onMove(0f, 60f, 60f)
        assertFalse(t.onMove(35f, 0f, 60f))
        assertEquals(0, t.activeIndex)
        // 满 36dp 立即切到第 1 格
        assertTrue(t.onMove(1f, 0f, 60f))
        assertTrue(t.unlocked)
        assertEquals(1, t.activeIndex)
        // 解锁点在 156dp，距右安全边 380dp 有 224dp，剩余 3 格每格满步长 46dp
        assertFalse(t.onMove(45f, 0f, 60f))
        assertEquals(1, t.activeIndex)
        assertTrue(t.onMove(1.5f, 0f, 60f))
        assertEquals(2, t.activeIndex)
        assertTrue(t.onMove(46f, 0f, 60f))
        assertEquals(3, t.activeIndex)
        assertTrue(t.onMove(46f, 0f, 60f))
        assertEquals(4, t.activeIndex)
        // 越界不超最后一格
        assertFalse(t.onMove(300f, 0f, 60f))
        assertEquals(4, t.activeIndex)
    }

    @Test fun `选袋_刻意 45 度斜拖同样能顺滑解锁换袋`() {
        val t = tracker(start = 1, startX = 200f)
        t.onMove(0f, 30f, 30f) // 先把托盘拉出来
        var dy = 30f
        // 每步 (+10, +10)，净横向分量 = 10 - 3.5 = 6.5dp；6 步后 39dp ≥ 36dp 解锁
        repeat(5) {
            dy += 10f
            assertFalse(t.onMove(10f, 10f, dy))
        }
        dy += 10f
        assertTrue(t.onMove(10f, 10f, dy))
        assertTrue(t.unlocked)
        assertEquals(2, t.activeIndex)
    }

    @Test fun `选袋_偶发小抖动后再继续直滑会衰减归零_不会慢慢攒出误切`() {
        val t = tracker(start = 1)
        t.onMove(0f, 30f, 30f)
        // 每抖 20dp 再竖直往下拉 80dp（衰减 80 × 0.35 × 0.5 = 14dp），反复多次也不误解锁
        var dy = 30f
        repeat(4) {
            assertFalse(t.onMove(15f, 0f, dy))
            dy += 90f
            assertFalse(t.onMove(0f, 90f, dy))
        }
        assertFalse(t.unlocked)
        assertEquals(1, t.activeIndex)
    }

    @Test fun `选袋_解锁后边界有回滞_轻微回抖不跳格_继续回拉可退回原格并跨向另一侧`() {
        val t = tracker(start = 2, startX = 200f, width = 400f, count = 5)
        t.onMove(0f, 60f, 60f)
        assertTrue(t.onMove(36f, 0f, 60f)) // 解锁到 3
        assertEquals(3, t.activeIndex)
        // 往回轻抖 12dp（小于 0.36 × 46 ≈ 16.5dp 回滞带），稳停在 3
        assertFalse(t.onMove(-12f, 0f, 60f))
        assertEquals(3, t.activeIndex)
        // 继续往回拉过回滞带，切回 2
        assertTrue(t.onMove(-8f, 0f, 60f))
        assertEquals(2, t.activeIndex)
        // 继续往左拉一整格，平滑跨到 1 和 0
        assertTrue(t.onMove(-46f, 0f, 60f))
        assertEquals(1, t.activeIndex)
        assertTrue(t.onMove(-46f, 0f, 60f))
        assertEquals(0, t.activeIndex)
    }

    @Test fun `选袋_最左格向左漂移不累积债务_再向右拨满 36dp 即解锁`() {
        val t = tracker(start = 0, startX = 200f)
        t.onMove(0f, 60f, 60f)
        assertFalse(t.onMove(-80f, 0f, 60f))
        assertFalse(t.unlocked)
        assertEquals(0, t.activeIndex)
        assertTrue(t.onMove(36f, 0f, 60f))
        assertEquals(1, t.activeIndex)
    }

    @Test fun `选袋_单帧大位移与多帧拆分结果一致`() {
        val single = tracker(start = 0, startX = 120f, width = 400f, count = 5)
        single.onMove(0f, 60f, 60f)
        single.onMove(100f, 0f, 60f)

        val multi = tracker(start = 0, startX = 120f, width = 400f, count = 5)
        multi.onMove(0f, 60f, 60f)
        repeat(10) { multi.onMove(10f, 0f, 60f) }

        assertEquals(single.unlocked, multi.unlocked)
        assertEquals(single.activeIndex, multi.activeIndex)
    }

    @Test fun `选袋_解锁后轻度上漂仍保持_上推回到 8dp 以内才复位取消`() {
        val t = tracker(start = 1)
        t.onMove(0f, 40f, 40f)
        assertTrue(t.onMove(36f, 0f, 40f))
        assertTrue(t.unlocked)
        assertEquals(2, t.activeIndex)
        // 横扫时拇指轻微上弧跌到 15dp（仍高于 8dp 取消线）：保持解锁与选中格
        assertFalse(t.onMove(5f, -25f, 15f))
        assertTrue(t.unlocked)
        assertEquals(2, t.activeIndex)
        // 明确推回到 8dp 以内：复位取消回默认袋
        assertTrue(t.onMove(0f, -7f, 8f))
        assertFalse(t.unlocked)
        assertEquals(1, t.activeIndex)
    }

    @Test fun `选袋_只有一格或没有格时总是 0`() {
        val one = tracker(start = 0, count = 1)
        one.onMove(0f, 60f, 60f)
        assertFalse(one.onMove(200f, 0f, 60f))
        assertEquals(0, one.activeIndex)

        val empty = tracker(start = 0, count = 0)
        empty.onMove(0f, 60f, 60f)
        assertFalse(empty.onMove(200f, 0f, 60f))
        assertEquals(0, empty.activeIndex)
    }
}
