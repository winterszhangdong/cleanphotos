package com.winters.cleanphotos.feature.review

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import com.winters.cleanphotos.domain.model.PhotoAlbum
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReviewDockGeometryTest {
    private val density = 3f

    private fun geometry(widthDp: Float, heightDp: Float = 800f) =
        ReviewDockGeometry(5, widthDp * density, heightDp * density, 24f * density, landscape = false, density = density)

    @Test
    fun fiveSlotsFitOnNarrowAndWideScreens() {
        for (w in listOf(320f, 360f, 411f)) {
            val g = geometry(w)
            val margin = ReviewDockGeometry.MARGIN_H * density
            assertTrue("$w", g.trayFrame.left >= margin - 0.01f)
            assertTrue("$w", g.trayFrame.right <= w * density - margin + 0.01f)
            assertTrue(g.slotFrame(4).right <= g.trayFrame.right - ReviewDockGeometry.PAD_H * density + 0.01f)
        }
    }

    @Test
    fun slotsShareOneWidthAndTrayIsCentered() {
        val g = geometry(411f)
        assertEquals(ReviewDockGeometry.SLOT_MAX_WIDTH * density, g.slotWidth, 0.01f)
        assertEquals(411f * density / 2f, g.trayFrame.center.x, 0.01f)
        assertEquals(ReviewDockGeometry.GAP * density, g.slotFrame(1).left - g.slotFrame(0).right, 0.01f)
    }

    @Test
    fun liftedSlotStaysInsideTray() {
        val g = geometry(360f)
        val f = g.slotFrame(2)
        assertTrue(g.liftedPoint(Offset(f.center.x, f.top), 2).y >= g.trayFrame.top)
    }

    private fun flight(landing: DockLanding, slot: Int = 2): Pair<DockFlightPath, ReviewDockGeometry> {
        val g = geometry(360f)
        return DockFlightPath(
            startCenter = Offset(540f, 1500f),
            startSize = Size(972f, 1296f),
            startCorner = 86f,
            geometry = g,
            slot = slot,
            landing = landing,
            density = density,
        ) to g
    }

    @Test
    fun printShrinksToPrintSideAboveTheMouth() {
        val (f, g) = flight(DockLanding.Envelope)
        val arrive = f.pose(DockFlightPath.ARRIVE)
        assertEquals(DockFlightPath.PRINT_SIDE * density, maxOf(arrive.size.width, arrive.size.height), 0.05f)
        assertEquals(g.slotFrame(2).center.x, arrive.center.x, 0.05f)
        // 到达时下沿正好贴着袋口：打开遮挡那一帧画面不跳
        assertEquals(g.mouthY(2), arrive.center.y + arrive.size.height / 2f, 0.05f)
        assertNull(f.pose(DockFlightPath.ARRIVE - 0.01f).clipBottom)
    }

    @Test
    fun printEndsFullyBehindEnvelopeFront() {
        val (f, g) = flight(DockLanding.Envelope)
        val end = f.pose(1f)
        assertEquals(g.mouthY(2), end.clipBottom!!, 0.001f)
        assertTrue(end.center.y - end.size.height / 2f >= g.mouthY(2) - 0.05f)
    }

    @Test
    fun startPoseMatchesReleasedPhoto() {
        val (f, _) = flight(DockLanding.Envelope)
        val start = f.pose(0f)
        assertEquals(Offset(540f, 1500f), start.center)
        assertEquals(Size(972f, 1296f), start.size)
        assertEquals(0f, start.border, 0f)
    }

    @Test
    fun tileLandingFadesAtSlotCenter() {
        val (f, g) = flight(DockLanding.Tile, slot = 0)
        val end = f.pose(1f)
        assertEquals(g.liftedCenter(0).x, end.center.x, 0.05f)
        assertEquals(g.liftedCenter(0).y, end.center.y, 0.05f)
        assertEquals(0f, end.alpha, 0.001f)
    }

    @Test
    fun amberOnlyForFavorite() {
        val album = ReviewDropTarget.Album(PhotoAlbum(relativePath = "Pictures/Sleeve 01/", name = "Sleeve 01", count = 3, recent = emptyList()))
        assertEquals(DockTint.Amber, DockTint.of(ReviewDropTarget.Favorite))
        assertEquals(DockTint.Kraft, DockTint.of(album))
        assertEquals(DockTint.Neutral, DockTint.of(ReviewDropTarget.Unfavorite))
        assertEquals(DockTint.Neutral, DockTint.of(ReviewDropTarget.More))
        assertEquals(DockTint.Neutral, DockTint.of(null))
        assertEquals(DockLanding.Envelope, DockTint.landing(album))
        assertEquals(DockLanding.Tile, DockTint.landing(ReviewDropTarget.Unfavorite))
    }
}
