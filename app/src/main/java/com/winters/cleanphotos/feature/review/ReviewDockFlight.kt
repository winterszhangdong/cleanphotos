package com.winters.cleanphotos.feature.review

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import com.winters.cleanphotos.core.design.DarkroomColors

/**
 * 下滑收进底片袋的飞入层，画在托盘上面（照片才看得见落进袋口）。每次飞入一层主体，收进「收藏」再加两层琥珀余影。
 * 进度只在 graphicsLayer / 绘制阶段读，飞行中不重组。图片复用清理页同一个请求和内存缓存键，不额外解码。
 * 缩放用 graphicsLayer：白边、圆角按「屏幕上的宽度 ÷ 当前缩放」换回层内坐标，袋口遮挡在层外按屏幕坐标裁。
 */
@Composable
internal fun ReviewDockFlights(state: ReviewStageState, imageSize: IntSize, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxSize()) {
        state.dockFlights.forEach { f ->
            key(f) {
                if (f.trails) {
                    // 后一层（淡的）先画、在下面
                    DockFlightPath.TRAILS.asReversed().forEach { (delay, alpha) ->
                        DockPrint(f, imageSize, delay = delay, layerAlpha = alpha, trail = true)
                    }
                }
                DockPrint(f, imageSize, delay = 0f, layerAlpha = 1f, trail = false)
            }
        }
    }
}

@Composable
private fun DockPrint(f: DockFlight, imageSize: IntSize, delay: Float, layerAlpha: Float, trail: Boolean) {
    val photo = f.page.photo
    val context = LocalContext.current
    val density = LocalDensity.current
    val request = remember(photo.id, photo.uri, imageSize) { reviewImageRequest(context, photo, imageSize) }
    val fitDp = with(density) { DpSize(f.fit.width.toDp(), f.fit.height.toDp()) }
    val borderPx = with(density) { DockFlightPath.PRINT_BORDER.dp.toPx() }
    val ringPx = with(density) { 1.dp.toPx() }
    fun pose(): DockFlightPath.Pose? {
        val t = f.progress.value - delay
        return if (t <= 0f && delay > 0f) null else f.path.pose(t)
    }
    Box(
        Modifier
            .fillMaxSize()
            // 塞进袋口那一段：袋口线以下被袋正面挡住。到达时照片下沿正好贴着袋口，遮挡在这一刻打开画面不跳。
            .drawWithContent {
                val clip = pose()?.clipBottom
                if (clip != null) clipRect(bottom = clip) { this@drawWithContent.drawContent() } else drawContent()
            },
    ) {
        Box(
            Modifier
                .size(fitDp)
                .graphicsLayer {
                    val p = pose()
                    if (p == null) {
                        alpha = 0f
                        return@graphicsLayer
                    }
                    val sx = p.size.width / f.fit.width.coerceAtLeast(1f)
                    val sy = p.size.height / f.fit.height.coerceAtLeast(1f)
                    scaleX = sx
                    scaleY = sy
                    translationX = p.center.x - f.fit.width / 2f
                    translationY = p.center.y - f.fit.height / 2f
                    alpha = p.alpha * layerAlpha
                    if (trail) compositingStrategy = CompositingStrategy.ModulateAlpha
                },
        ) {
            if (trail) {
                // 琥珀外发光 + 1dp 外圈：裁掉照片区域，只留照片外面（同 CSS box-shadow），不开离屏层
                val shape = RoundedCornerShape(LIFT_CORNER)
                Box(
                    Modifier
                        .fillMaxSize()
                        .drawWithCache {
                            val r = LIFT_CORNER.toPx()
                            val hole = Path().apply { addRoundRect(RoundRect(0f, 0f, size.width, size.height, CornerRadius(r))) }
                            onDrawWithContent {
                                val s = (pose()?.size?.width ?: size.width) / size.width
                                val ring = ringPx / s.coerceAtLeast(0.01f)
                                clipPath(hole, ClipOp.Difference) {
                                    this@onDrawWithContent.drawContent()
                                    drawRoundRect(
                                        color = TRAIL_RING,
                                        topLeft = Offset(-ring / 2f, -ring / 2f),
                                        size = Size(size.width + ring, size.height + ring),
                                        cornerRadius = CornerRadius(r + ring / 2f),
                                        style = Stroke(ring),
                                    )
                                }
                            }
                        }
                        .dropShadow(shape, Shadow(radius = 70.dp, color = TRAIL_GLOW, offset = DpOffset(0.dp, 24.dp))),
                )
            }
            Box(
                Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        val p = pose() ?: return@graphicsLayer
                        val s = (p.size.width / f.fit.width.coerceAtLeast(1f)).coerceAtLeast(0.01f)
                        shape = RoundedCornerShape(p.corner / s)
                        clip = true
                    }
                    .drawWithContent {
                        drawContent()
                        if (trail) return@drawWithContent
                        val p = pose() ?: return@drawWithContent
                        val s = (p.size.width / size.width).coerceAtLeast(0.01f)
                        val w = borderPx * p.border / s
                        if (w <= 0f) return@drawWithContent
                        drawRoundRect(
                            color = DarkroomColors.PrintBorder,
                            topLeft = Offset(w / 2f, w / 2f),
                            size = Size(size.width - w, size.height - w),
                            cornerRadius = CornerRadius(p.corner / s),
                            style = Stroke(w),
                        )
                    },
            ) {
                AsyncImage(
                    model = request,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
    }
}

/** 收藏余影：1dp 琥珀 40% 外圈 + 琥珀 38% 外发光（下移 24dp、模糊 70dp），同设计稿动效 04 `.c4-trail`。 */
private val TRAIL_RING = DarkroomColors.Amber.copy(alpha = 0.4f)
private val TRAIL_GLOW = DarkroomColors.Amber.copy(alpha = 0.38f)
