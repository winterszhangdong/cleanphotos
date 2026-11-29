package com.winters.cleanphotos.feature.allphotos

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 照片页网格的点按坐标。item.offset 不含 contentPadding，手指坐标要先加上 viewportStartOffset。
 */
class PhotoGridHitTest {
    private val padding = 400
    private val viewportStart = -padding
    private val tile = 250

    @Test fun `顶部内边距下_点在上面那格_命中上面而不是下面`() {
        val upperTop = 0
        val lowerTop = tile
        val tapOnUpper = Offset(20f, padding + 40f)
        assertTrue(pointerHitsGridCell(tapOnUpper, 0, upperTop, tile, tile, viewportStart))
        assertFalse(pointerHitsGridCell(tapOnUpper, 0, lowerTop, tile, tile, viewportStart))
    }

    @Test fun `不修正内边距时_点在上面会落到下面那格`() {
        val tapOnUpper = Offset(20f, padding + 40f)
        assertTrue(pointerHitsGridCell(tapOnUpper, 0, tile, tile, tile, viewportStartOffset = 0))
    }

    @Test fun `没有顶部内边距时_坐标原样比对`() {
        val tap = Offset(10f, 30f)
        assertTrue(pointerHitsGridCell(tap, 0, 0, 100, 100, viewportStartOffset = 0))
        assertFalse(pointerHitsGridCell(tap, 0, 100, 100, 100, viewportStartOffset = 0))
    }

    @Test fun `实际边界命中看到的那张_重叠时取中心更近的`() {
        val rects = mapOf(
            1L to Rect(0f, 0f, 100f, 100f),
            2L to Rect(80f, 0f, 180f, 100f),
        )
        assertEquals(1L, hitPhotoId(10f, 10f, rects))
        assertEquals(1L, hitPhotoId(90f, 50f, rects))
        assertEquals(2L, hitPhotoId(140f, 50f, rects))
        assertNull(hitPhotoId(200f, 50f, rects))
    }

    @Test fun `网格原点加上本地坐标才对上根坐标里的格子`() {
        val hits = PhotoHitRects()
        hits.originX = 20f
        hits.originY = 400f
        hits.put(7L, Rect(20f, 400f, 120f, 500f))
        assertEquals(7L, hits.hit(Offset(10f, 20f)))
        assertNull(hits.hit(Offset(10f, 200f)))
    }

    @Test fun `拖选方向判定_未过阈值保持未决定`() {
        assertEquals(
            GridDragDecision.Undecided,
            decideGridSelectionDrag(dx = 6f, dy = 4f, slop = 10f),
        )
    }

    @Test fun `拖选方向判定_水平位移达斜向一点五倍锁定拖选`() {
        assertEquals(
            GridDragDecision.HorizontalSelect,
            decideGridSelectionDrag(dx = 15f, dy = 10f, slop = 10f),
        )
        assertEquals(
            GridDragDecision.HorizontalSelect,
            decideGridSelectionDrag(dx = -18f, dy = -12f, slop = 10f),
        )
    }

    @Test fun `拖选方向判定_纵向或微斜滚动让给列表滚动`() {
        assertEquals(
            GridDragDecision.VerticalScroll,
            decideGridSelectionDrag(dx = 14f, dy = 10f, slop = 10f),
        )
        assertEquals(
            GridDragDecision.VerticalScroll,
            decideGridSelectionDrag(dx = 0f, dy = 24f, slop = 10f),
        )
    }

    @Test fun `拖选区间计算_按首格状态合并或剔除并支持回拉`() {
        val base = setOf(1L, 3L, 5L)
        // 未选中格起拖：增加区间；往回拖时保留拖选前已选
        val expanded = applyDragSelectRange(base = setOf(1L), range = listOf(2L, 3L, 4L), add = true)
        assertEquals(setOf(1L, 2L, 3L, 4L), expanded)
        val narrowedAdd = applyDragSelectRange(base = setOf(1L), range = listOf(2L), add = true)
        assertEquals(setOf(1L, 2L), narrowedAdd)

        // 已选中格起拖：反选区间；往回拖时恢复未在当前区间里的项
        val removed = applyDragSelectRange(base = base, range = listOf(3L, 5L), add = false)
        assertEquals(setOf(1L), removed)
        val narrowedRemove = applyDragSelectRange(base = base, range = listOf(3L), add = false)
        assertEquals(setOf(1L, 5L), narrowedRemove)
    }
}
