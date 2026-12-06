package com.winters.cleanphotos.feature.review

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.domain.model.ReviewDropTarget

/**
 * 清理页下滑底片袋托盘的几何（docs/ui-design.md 3.3，与 iOS `ReviewDockGeometry` 同一套数，单位 dp）。
 * 托盘怎么摆、照片飞到哪个袋口都从这里取：两边各算一套时落点会对不上格子。
 * 结果是整屏像素坐标（左上角为原点）。
 */
internal class ReviewDockGeometry(
    count: Int,
    screenWidth: Float,
    screenHeight: Float,
    navBottom: Float,
    landscape: Boolean,
    private val density: Float,
) {
    val count: Int = count.coerceAtLeast(1)
    val slotWidth: Float
    val trayFrame: Rect

    init {
        val margin = (if (landscape) LANDSCAPE_MARGIN_H else MARGIN_H) * density
        val padH = PAD_H * density
        val gap = GAP * density
        val avail = screenWidth - 2 * margin - 2 * padH - gap * (this.count - 1)
        slotWidth = minOf(SLOT_MAX_WIDTH * density, avail / this.count).coerceAtLeast(1f)
        val trayW = slotWidth * this.count + gap * (this.count - 1) + 2 * padH
        val trayH = (PAD_TOP + SLOT_HEIGHT + PAD_BOTTOM) * density
        val bottom = screenHeight - navBottom - BOTTOM_GAP * density
        val left = (screenWidth - trayW) / 2f
        trayFrame = Rect(left, bottom - trayH, left + trayW, bottom)
    }

    /** 第 [index] 格静止时的外框（未上浮）。 */
    fun slotFrame(index: Int): Rect {
        val i = index.coerceIn(0, count - 1)
        val left = trayFrame.left + PAD_H * density + i * (slotWidth + GAP * density)
        val top = trayFrame.top + PAD_TOP * density
        return Rect(left, top, left + slotWidth, top + SLOT_HEIGHT * density)
    }

    /** 命中格过阈值后（上浮 10、放大 1.08，绕格子中心）格内一点的屏幕位置。松手后托盘停在这一档，飞入按它对准。 */
    fun liftedPoint(p: Offset, slot: Int): Offset {
        val c = slotFrame(slot).center
        return Offset(
            c.x + (p.x - c.x) * SCALE_PAST,
            c.y + (p.y - c.y) * SCALE_PAST - LIFT_PAST * density,
        )
    }

    /** 命中格（过阈值那一档）袋口线的屏幕纵坐标。 */
    fun mouthY(slot: Int): Float {
        val f = slotFrame(slot)
        return liftedPoint(Offset(f.center.x, f.bottom - ENVELOPE_FRONT * density), slot).y
    }

    fun liftedCenter(slot: Int): Offset = liftedPoint(slotFrame(slot).center, slot)

    companion object {
        const val MARGIN_H = 12f
        const val LANDSCAPE_MARGIN_H = 64f
        const val PAD_H = 10f
        const val GAP = 6f
        const val SLOT_MAX_WIDTH = 64f
        /** 格子本体高度。 */
        const val SLOT_HEIGHT = 68f
        /** 牛皮纸袋正面高度（贴格子底）。正面上沿就是袋口。 */
        const val ENVELOPE_FRONT = 50f
        /** 托盘内上方留白要容得下过阈值那一档上浮 + 放大（10 + 68 × 0.04 ≈ 13）。 */
        const val PAD_TOP = 20f
        const val PAD_BOTTOM = 12f
        const val BOTTOM_GAP = 12f
        const val CORNER = 20f
        const val LIFT_HOVER = 6f
        const val LIFT_PAST = 10f
        const val SCALE_HOVER = 1.04f
        const val SCALE_PAST = 1.08f
    }
}

/** 下滑落点的颜色语义（AGENTS.md「颜色语义」）：琥珀只给「收藏」；相册袋是牛皮纸暖褐；「取消收藏」「更多」都是中性。 */
internal enum class DockTint {
    Amber, Kraft, Neutral;

    companion object {
        fun of(target: ReviewDropTarget?): DockTint = when (target) {
            ReviewDropTarget.Favorite -> Amber
            is ReviewDropTarget.Album -> Kraft
            ReviewDropTarget.Unfavorite, ReviewDropTarget.More, null -> Neutral
        }

        /** 落点格子的形状：相册袋有袋口，其余是平的格子。 */
        fun landing(target: ReviewDropTarget): DockLanding =
            if (target is ReviewDropTarget.Album) DockLanding.Envelope else DockLanding.Tile
    }
}

internal enum class DockLanding { Envelope, Tile }

/**
 * 下滑收进底片袋的飞入路径（与 iOS `ReviewDockFlightPath` 同一套）：
 * 照片先缩成小相纸飞到命中格上方（到达时下沿正好贴着袋口），再加速塞进袋口，袋口以下被袋正面挡住。
 * 落在「收藏 / 取消收藏 / 更多」这类没有袋口的格子上时，最后一段在格子中心收小淡出。
 */
internal class DockFlightPath(
    val startCenter: Offset,
    val startSize: Size,
    val startCorner: Float,
    geometry: ReviewDockGeometry,
    slot: Int,
    val landing: DockLanding,
    density: Float,
) {
    data class Pose(
        val center: Offset,
        val size: Size,
        val corner: Float,
        /** 白边显出的比例 0…1。 */
        val border: Float,
        val alpha: Float,
        /** 非 null 时，这条线以下的部分被袋正面挡住，不画。 */
        val clipBottom: Float?,
    )

    val endSize: Size
    /** 到达袋口上方（或格子中心）时小相纸的中心。撤回从这里飞回。 */
    val hoverCenter: Offset
    val mouthY: Float?
    private val printCorner = PRINT_CORNER * density

    init {
        val k = PRINT_SIDE * density / maxOf(1f, maxOf(startSize.width, startSize.height))
        endSize = Size(startSize.width * k, startSize.height * k)
        when (landing) {
            DockLanding.Envelope -> {
                val mouth = geometry.mouthY(slot)
                mouthY = mouth
                hoverCenter = Offset(geometry.liftedCenter(slot).x, mouth - endSize.height / 2f)
            }
            DockLanding.Tile -> {
                mouthY = null
                hoverCenter = geometry.liftedCenter(slot)
            }
        }
    }

    fun pose(progress: Float): Pose {
        val p = progress.coerceIn(0f, 1f)
        if (p < ARRIVE) {
            val q = MotionEasings.Standard.transform(p / ARRIVE)
            return Pose(
                center = lerp(startCenter, hoverCenter, q),
                size = Size(lerp(startSize.width, endSize.width, q), lerp(startSize.height, endSize.height, q)),
                corner = lerp(startCorner, printCorner, q),
                border = ((q - 0.4f) / 0.6f).coerceIn(0f, 1f),
                alpha = 1f,
                clipBottom = null,
            )
        }
        val r = MotionEasings.Accelerate.transform((p - ARRIVE) / (1f - ARRIVE))
        return when (landing) {
            DockLanding.Envelope -> Pose(
                center = Offset(hoverCenter.x, hoverCenter.y + endSize.height * r),
                size = endSize,
                corner = printCorner,
                border = 1f,
                alpha = 1f,
                clipBottom = mouthY,
            )
            DockLanding.Tile -> {
                val s = 1f - (1f - TILE_END_SCALE) * r
                Pose(
                    center = hoverCenter,
                    size = Size(endSize.width * s, endSize.height * s),
                    corner = printCorner,
                    border = 1f,
                    alpha = 1f - r,
                    clipBottom = null,
                )
            }
        }
    }

    private fun lerp(a: Float, b: Float, t: Float) = a + (b - a) * t
    private fun lerp(a: Offset, b: Offset, t: Float) = Offset(lerp(a.x, b.x, t), lerp(a.y, b.y, t))

    companion object {
        /** 照片到达袋口上方的进度；之后是塞进去的一段。 */
        const val ARRIVE = 0.7f
        /** 小相纸长边（落进袋口时的大小，dp）。 */
        const val PRINT_SIDE = 34f
        /** 小相纸白边宽度和圆角（dp）。 */
        const val PRINT_BORDER = 2f
        const val PRINT_CORNER = 2f
        /** 收进没有袋口的格子时，最后收到小相纸的这个比例并淡出。 */
        const val TILE_END_SCALE = 0.5f
        /**
         * 收进「收藏」时的两层琥珀余影：延迟比例 / 透明度（30 / 60ms of 250ms）。
         * 延迟拉长或透明度再高，余影就和主体拉开成「旁边又一张照片」，看不出是同一条路径上的拖影。
         */
        val TRAILS = listOf(0.12f to 0.3f, 0.24f to 0.12f)
        val TRAIL_TAIL = TRAILS.maxOf { it.first }
    }
}
