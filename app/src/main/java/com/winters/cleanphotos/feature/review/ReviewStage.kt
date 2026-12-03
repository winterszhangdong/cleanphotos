package com.winters.cleanphotos.feature.review

import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import com.winters.cleanphotos.core.navigation.sharedPhoto
import coil.compose.AsyncImage
import coil.imageLoader
import coil.memory.MemoryCache
import coil.request.CachePolicy
import coil.request.ImageRequest
import coil.request.SuccessResult
import coil.size.Precision
import coil.size.Scale
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.ApiTier
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DevelopMatrix
import com.winters.cleanphotos.core.design.DevelopProfiles
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.PhotoMarkText
import com.winters.cleanphotos.core.design.develop
import com.winters.cleanphotos.core.design.rememberDevelopState
import com.winters.cleanphotos.core.design.requiresDevelop
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import com.winters.cleanphotos.core.image.RawEmbeddedPreview
import com.winters.cleanphotos.core.image.StillPreview
import com.winters.cleanphotos.domain.model.DaySummary
import com.winters.cleanphotos.domain.model.GlanceKind
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.ReviewPage
import com.winters.cleanphotos.domain.model.SHARP_STILL_SCALE
import com.winters.cleanphotos.domain.model.StillFrame
import com.winters.cleanphotos.domain.model.glanceKind
import com.winters.cleanphotos.domain.model.isHeavyStill
import com.winters.cleanphotos.domain.model.isLargePng
import com.winters.cleanphotos.domain.model.isPngFileName
import com.winters.cleanphotos.domain.model.isRawFileName
import com.winters.cleanphotos.domain.model.sharpStillSize
import com.winters.cleanphotos.domain.model.stillFrame
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.size
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.DpSize

/** 页在舞台上的角色。 */
internal enum class PageRole { Previous, Next, Beneath, Current, Exit, Recede }

private data class StageEntry(val page: ReviewPage, val role: PageRole, val flight: ExitFlight? = null)

/**
 * 自绘三页放在同一个 Box，不用 HorizontalPager；所有手势在同一个 pointerInput（[detectReviewGestures]）。
 * 每页用 key(page.key) 保持同一个组合节点，页角色变化（下一张 → 当前 → 离场）不重建图片请求。
 */
@Composable
internal fun ReviewStage(
    state: ReviewStageState,
    tutorialDim: Boolean,
    imageSize: IntSize,
    summaries: Map<String, DaySummary>,
    summaryContent: @Composable (DaySummary, isCurrent: Boolean) -> Unit,
    modifier: Modifier = Modifier,
    accessibilityActions: List<CustomAccessibilityAction> = emptyList(),
    /** 播放器当前画在哪一页。离场或左右滑出未结束时是离开的那页，不是新的当前页。 */
    videoHostKey: String? = null,
    videoOverlay: @Composable () -> Unit = {},
    videoTapLabel: String? = null,
    onVideoTap: () -> Unit = {},
    /** 详情、教学或撤回胶囊占着底部时收起 RAW。 */
    hidePhotoMark: Boolean = false,
    landscape: Boolean = false,
) {
    val entries = buildList {
        val current = state.currentPage
        val undo = state.undoFlight
        val taken = HashSet<String>()
        fun add(page: ReviewPage?, role: PageRole, flight: ExitFlight? = null) {
            if (page != null && taken.add(page.key)) add(StageEntry(page, role, flight))
        }
        state.flights.forEach { if (!it.mainDone) add(it.page, PageRole.Exit, it) }
        add(current, PageRole.Current)
        if (undo?.recedeKey != null) add(state.pages.firstOrNull { it.key == undo.recedeKey }, PageRole.Recede)
        if (state.axis == DragAxis.Vertical) {
            add(state.beneathPage, PageRole.Beneath)
        } else {
            add(state.nextPage, PageRole.Next)
            add(state.previousPage, PageRole.Previous)
        }
    }
    Box(
        modifier
            .fillMaxSize()
            .background(DarkroomColors.Room)
            .pointerInput(state) { detectReviewGestures(state.handler) }
            // 读屏用户没法做上下滑 / 左右翻页手势：同样的操作以自定义操作提供。
            // 视频播放中，单击只显隐暂停键、进度行和返回。暂停和继续在中心键上。
            .semantics {
                customActions = accessibilityActions
                if (videoTapLabel != null) {
                    onClick(label = videoTapLabel) {
                        onVideoTap()
                        true
                    }
                }
            },
    ) {
        // 上滑琥珀显影光 / 下滑中性暗角：在当前页之下、垫底页之上
        SwipeGlow(state, Modifier.zIndex(1f))
        entries.forEach { entry ->
            androidx.compose.runtime.key(entry.page.key) {
                PageLayer(
                    state, entry, tutorialDim, imageSize, summaries, summaryContent, videoHostKey, videoOverlay,
                    hidePhotoMark, landscape,
                )
            }
        }
        state.flights.forEach { f -> if (f.amberTrail) androidx.compose.runtime.key(f) { AmberAfterimages(f, imageSize) } }
    }
}

@Composable
private fun PageLayer(
    state: ReviewStageState,
    entry: StageEntry,
    tutorialDim: Boolean,
    imageSize: IntSize,
    summaries: Map<String, DaySummary>,
    summaryContent: @Composable (DaySummary, isCurrent: Boolean) -> Unit,
    videoHostKey: String?,
    videoOverlay: @Composable () -> Unit,
    hidePhotoMark: Boolean,
    landscape: Boolean,
) {
    val page = entry.page
    val role = entry.role
    val z = when (role) {
        PageRole.Beneath, PageRole.Recede -> 0f
        PageRole.Previous, PageRole.Next -> 2f
        PageRole.Current -> 3f
        PageRole.Exit -> 4f
    }
    val corner = with(androidx.compose.ui.platform.LocalDensity.current) { LIFT_CORNER.toPx() }
    val saturation: () -> Float = {
        when (role) {
            PageRole.Current -> {
                val u = state.undoFlight?.takeIf { it.key == page.key }
                (u?.let { ExitPath.undoPose(it, it.progress.value).saturation } ?: ReviewGestureMath.dragSaturation(state.dy, state.thresholds)) *
                    (if (tutorialDim) TUTORIAL_SATURATION else 1f)
            }
            PageRole.Exit -> entry.flight!!.let { ExitPath.pose(it, it.progress.value).saturation }
            else -> 1f
        }
    }
    val brightness: () -> Float = {
        when (role) {
            PageRole.Current -> {
                val u = state.undoFlight?.takeIf { it.key == page.key }
                val b = u?.let { ExitPath.undoPose(it, it.progress.value).brightness }
                    ?: (ReviewGestureMath.dragBrightness(state.dy, state.thresholds) * state.currentEntryBrightness(page.key))
                b * (if (tutorialDim) TUTORIAL_BRIGHTNESS else 1f)
            }
            PageRole.Next -> ReviewGestureMath.enteringBrightness(minOf(0f, state.dx), state.width)
            PageRole.Previous -> ReviewGestureMath.enteringBrightness(maxOf(0f, state.dx), state.width)
            // 垫底页 alpha = 0 看不见，不加色调（加了只会白占一张全屏离屏层）；松手成为当前页时从 BENEATH_BRIGHTNESS 起亮
            PageRole.Beneath -> 1f
            PageRole.Recede -> 1f + (ExitPath.RECEDE_BRIGHTNESS - 1f) * ExitPath.recede(state.undoFlight?.progress?.value ?: 1f)
            PageRole.Exit -> entry.flight!!.let { ExitPath.pose(it, it.progress.value).brightness }
        }
    }
    Box(
        Modifier
            .zIndex(z)
            .fillMaxSize()
            .graphicsLayer {
                val t = state.thresholds
                when (role) {
                    PageRole.Current -> {
                        val undo = state.undoFlight?.takeIf { it.key == page.key }
                        if (undo != null) {
                            val pose = ExitPath.undoPose(undo, undo.progress.value)
                            translationX = pose.x
                            translationY = pose.y
                            scaleX = pose.scale; scaleY = pose.scale
                            alpha = pose.alpha
                            shape = RoundedCornerShape(corner * (1f - undo.progress.value))
                            clip = true
                        } else {
                            val s = ReviewGestureMath.dragScale(state.dy, t) * state.currentEntryScale(page.key) * state.zoom
                            val dockFollowX = if (state.axis == DragAxis.Vertical && state.dy > 0f) {
                                state.verticalDx * ReviewStageState.VERTICAL_DX_FOLLOW
                            } else {
                                0f
                            }
                            translationX = state.dx + dockFollowX + state.zoomOffset.x
                            translationY = state.dy + state.zoomOffset.y + (if (page is ReviewPage.Summary) state.summaryBounce else 0f)
                            scaleX = s; scaleY = s
                            val lift = ReviewGestureMath.cueProgress(state.dy, t)
                            if (lift > 0f) {
                                shape = RoundedCornerShape(corner * lift)
                                clip = true
                            }
                        }
                    }
                    PageRole.Next -> translationX = state.dx + state.width
                    PageRole.Previous -> translationX = state.dx - state.width
                    PageRole.Beneath -> {
                        // 用户决定：拖动时下面不露出下一张，只有暗房底色 + 琥珀显影光 / 中性暗角。
                        // 仍然组合并解码（alpha = 0），松手时下一张直接命中已解码的图，从暗处升起。
                        alpha = 0f
                        scaleX = ExitPath.RECEDE_SCALE; scaleY = ExitPath.RECEDE_SCALE
                    }
                    PageRole.Recede -> {
                        val r = ExitPath.recede(state.undoFlight?.progress?.value ?: 1f)
                        val s = 1f + (ExitPath.RECEDE_SCALE - 1f) * r
                        scaleX = s; scaleY = s
                    }
                    PageRole.Exit -> {
                        val f = entry.flight!!
                        val pose = ExitPath.pose(f, f.progress.value)
                        translationX = pose.x
                        translationY = pose.y
                        scaleX = pose.scale; scaleY = pose.scale
                        alpha = pose.alpha
                        shape = RoundedCornerShape(corner)
                        clip = true
                    }
                }
            },
    ) {
        Box(
            Modifier
                .fillMaxSize()
                // 描边在色调层外面画：它每帧随 dy 变化，画在离屏层里会让整张照片每帧重画（亮度单独乘上，观感不变）
                .then(if (role == PageRole.Current) Modifier.liftRim(state, (page as? ReviewPage.Photo)?.photo, brightness) else Modifier)
                .tone(saturation, brightness),
        ) {
            when (page) {
                is ReviewPage.Photo -> ReviewPhotoImage(
                    page.photo,
                    role,
                    state,
                    imageSize,
                    showVideo = page.key == videoHostKey && role != PageRole.Beneath && role != PageRole.Recede,
                    videoOverlay = videoOverlay,
                )
                is ReviewPage.Summary -> summaries[page.dayKey]?.let { summaryContent(it, role == PageRole.Current) }
                    ?: Box(Modifier.fillMaxSize().background(DarkroomColors.Room))
            }
        }
        val photo = (page as? ReviewPage.Photo)?.photo
        if (photo != null && isRawFileName(photo.displayName)) {
            val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
            AnimatedVisibility(
                visible = !hidePhotoMark,
                enter = fadeIn(tween(MotionDurations.SHORT)),
                exit = fadeOut(tween(MotionDurations.MICRO)),
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .padding(
                        start = if (landscape) 48.dp else Dimens.ScreenSide,
                        bottom = navBottom + if (landscape) 20.dp else 32.dp,
                    ),
            ) {
                PhotoMarkText(rawLabel = stringResource(R.string.mark_raw), motionLabel = null)
            }
        }
    }
}

/**
 * 照片本体。固定请求尺寸 + 固定内存缓存键：同一张图在「下一张 / 当前 / 离场」之间切换时同步命中内存缓存，
 * 不要用 SubcomposeAsyncImage + crossfade：子组合和过渡会让缩放、横滑时闪烁，侧页迟迟不出图。
 * 决定 7：只有第一次从磁盘解码、且这时它就是当前页时才显影（≤ 280ms、起始亮度 ≥ 0.6），其余一律直接显示。
 */
@Composable
private fun ReviewPhotoImage(
    photo: PhotoItem,
    role: PageRole,
    state: ReviewStageState,
    imageSize: IntSize,
    showVideo: Boolean,
    videoOverlay: @Composable () -> Unit,
) {
    val context = LocalContext.current
    // 只在越过 1 倍时重组一次。JPEG 和不大的 PNG 不读 zoom，捏合的每一帧不进组合。
    val zoomed by remember(photo.id, role) {
        derivedStateOf { role == PageRole.Current && state.handler.isZoomed }
    }
    var glanceShort by remember(photo.id) { mutableStateOf(GlanceShortfall.contains(photo.id)) }
    val request = rememberReviewImageRequest(
        photo,
        imageSize,
        zoomed = zoomed,
        active = role == PageRole.Current,
        glanceShort = glanceShort,
    )
    val scope = rememberCoroutineScope()
    val roleNow = androidx.compose.runtime.rememberUpdatedState(role)
    // 照片保持原比例：按宽高比 Fit 居中；宽高未知时铺满容器、内容按 Fit 画
    val fit = remember(photo.width, photo.height, imageSize) {
        ReviewGestureMath.fitSize(photo.width, photo.height, imageSize.width.toFloat(), imageSize.height.toFloat())
    }
    val knownRatio = photo.width != null && photo.height != null
    // 小图预先模糊一次。左右邻页也画，滑进来时环境光已经在；垫底页 alpha = 0，只准备不画。
    val ambient = rememberReviewAmbient(
        photo,
        imageSize,
        enabled = photoNeedsAmbient(photo, imageSize) && ApiTier.Current.hasBlur,
    )
    // 决定 7：只在「第一次从磁盘解码」时显影。组合时就能判断：大图不在内存缓存 → 这次一定走磁盘。
    // 若此刻它就是当前页，立即开始显影（同一帧压暗），解码期间显示网格缩略图占位，避免空帧，也不会「亮一帧再变暗」。
    val memoryCache = remember { context.imageLoader.memoryCache }
    val screenKey = reviewScreenMemoryKey(photo.id, imageSize)
    // 显影只看一倍图。放大后换上的原图不在这里，也不在 onSuccess 里再显影一次。
    val diskDecode = remember(photo.id, imageSize) { memoryCache?.get(MemoryCache.Key(screenKey)) == null }
    val hadThumb = remember(photo.id) { memoryCache?.get(coil.memory.MemoryCache.Key(com.winters.cleanphotos.core.design.photoThumbKey(photo.id))) != null }
    // 被共享元素从网格带进来时不显影——缩略图长成大图的过程中亮度不能变
    val navEntering = com.winters.cleanphotos.core.navigation.isNavEntering()
    val skipDevelop = remember(photo.id) { navEntering }
    val developAtCompose = remember(photo.id) { diskDecode && role == PageRole.Current && state.axis != DragAxis.Horizontal && !skipDevelop }
    // 需要显影时第一帧就是起始态（progress = 0），不会先亮一帧
    val developState = rememberDevelopState(DevelopProfiles.ReviewNext, developed = !developAtCompose)
    var developStarted by remember(photo.id) { androidx.compose.runtime.mutableStateOf(developAtCompose) }
    androidx.compose.runtime.LaunchedEffect(photo.id) {
        if (developAtCompose) {
            com.winters.cleanphotos.core.util.ReviewTrace.log("developStart", "photo" to photo.id, "at" to "compose", "thumb" to hadThumb)
            developState.develop()
        }
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        if (ambient != null && role != PageRole.Beneath) {
            // 没铺满的地方用同一张照片放大 1.2、亮度 40% 的已模糊小图；31 以下按分级表不画，露出暗房底色
            Image(
                bitmap = ambient,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                colorFilter = ColorFilter.colorMatrix(ColorMatrix(DevelopMatrix.compose(AMBIENT_BRIGHTNESS, 1f, AMBIENT_SATURATION))),
                modifier = Modifier
                    .fillMaxSize()
                    // 放大 1.2 后会超出本页：不裁的话左右翻页时会盖到相邻页边缘，成一条灰边
                    .clipToBounds()
                    .graphicsLayer { scaleX = AMBIENT_SCALE; scaleY = AMBIENT_SCALE },
            )
        }
        Box(
            Modifier.then(if (knownRatio) Modifier.aspectRatio(fit.width / fit.height) else Modifier.fillMaxSize()),
        ) {
        AsyncImage(
            model = request,
            contentDescription = null,
            // 宽高已知时容器就是照片比例，用 Crop 让共享元素从方形缩略图长成照片时内容一直撑满、不跳
            contentScale = if (knownRatio) ContentScale.Crop else ContentScale.Fit,
            modifier = Modifier
                .fillMaxSize()
                .sharedPhoto(photo.id, expandsHere = true, enabled = role == PageRole.Current)
                .develop(developState),
            onSuccess = { success ->
                glanceShort = rawGlanceSeen(
                    photo,
                    imageSize,
                    success.result.request.memoryCacheKey?.key,
                    success.result.drawable,
                )
                if (success.result.request.memoryCacheKey?.key != screenKey) return@AsyncImage
                val firstDiskDecode = success.result.dataSource.requiresDevelop()
                // 组合时已开始显影的不再重复；组合时还不是当前页、后来才在当前页完成磁盘解码的，在这里补显影
                val develop = firstDiskDecode && !developStarted && !skipDevelop && roleNow.value == PageRole.Current && state.axis != DragAxis.Horizontal
                com.winters.cleanphotos.core.util.ReviewTrace.log(
                    "imageLoaded", "photo" to photo.id, "source" to success.result.dataSource, "role" to roleNow.value,
                    "axis" to state.axis, "thumb" to hadThumb, "developedAtCompose" to developStarted, "develop" to develop,
                )
                if (develop) {
                    developStarted = true
                    scope.launch { developState.develop() }
                }
            },
            onError = { error ->
                glanceShort = rawGlanceSeen(
                    photo,
                    imageSize,
                    error.result.request.memoryCacheKey?.key,
                    null,
                )
            },
        )
            if (showVideo) {
                Box(Modifier.fillMaxSize()) { videoOverlay() }
            }
        }
    }
}

internal fun reviewScreenMemoryKey(photoId: Long, size: IntSize): String =
    "review-$photoId-${size.width}x${size.height}"

internal fun reviewImageRequest(context: android.content.Context, photo: PhotoItem, size: IntSize): ImageRequest {
    val kind = glanceKind(photo.displayName, photo.width, photo.height)
    val builder = ImageRequest.Builder(context)
        .data(
            when (kind) {
                GlanceKind.Original -> photo.uri
                GlanceKind.RawEmbedded -> RawEmbeddedPreview(photo.uri)
                GlanceKind.SystemThumb -> StillPreview(photo.uri)
            },
        )
        .size(size.width.coerceAtLeast(1), size.height.coerceAtLeast(1))
        .precision(Precision.INEXACT)
        // 照片按原比例 Fit 显示，解码不必大过屏幕。
        // 清理页同时有当前页、邻页和离场页，每张都是接近屏幕大小的位图；RGB_565 把每张的内存和带宽减半。
        .bitmapConfig(android.graphics.Bitmap.Config.RGB_565)
        .scale(Scale.FIT)
        .memoryCacheKey(reviewScreenMemoryKey(photo.id, size))
        .placeholderMemoryCacheKey(com.winters.cleanphotos.core.design.photoThumbKey(photo.id))
        .crossfade(false)
    if (kind == GlanceKind.Original && !isPngFileName(photo.displayName)) {
        builder.diskCacheKey(photo.uri.toString())
    } else {
        // 不要把 RAW / PNG 原文件拷进只有 2% 的磁盘缓存。预览和缩略图也不写进去。
        builder.diskCachePolicy(CachePolicy.DISABLED)
    }
    return builder.build()
}

/** 停在当前张时补的屏幕大小原图。不预取邻页。失败就留在一倍那张上。 */
internal fun reviewFitRequest(context: android.content.Context, photo: PhotoItem, screen: IntSize): ImageRequest =
    reviewDecodedOriginal(
        context,
        photo,
        screen.width.coerceAtLeast(1),
        screen.height.coerceAtLeast(1),
        memoryKey = "review-fit-${photo.id}-${screen.width}x${screen.height}",
        placeholderKey = reviewScreenMemoryKey(photo.id, screen),
    )

/** 放大到上限仍清楚的那张。只解码这一张，不预取邻页。失败就留在正在显示的那张上。 */
internal fun reviewSharpRequest(context: android.content.Context, photo: PhotoItem, screen: IntSize): ImageRequest {
    val (w, h) = sharpStillSize(screen.width, screen.height, SHARP_STILL_SCALE)
    return reviewDecodedOriginal(
        context,
        photo,
        w,
        h,
        memoryKey = "review-${photo.id}-${w}x${h}",
        placeholderKey = reviewScreenMemoryKey(photo.id, screen),
    )
}

private fun reviewDecodedOriginal(
    context: android.content.Context,
    photo: PhotoItem,
    width: Int,
    height: Int,
    memoryKey: String,
    placeholderKey: String,
): ImageRequest = ImageRequest.Builder(context)
    .data(photo.uri)
    .size(width, height)
    .precision(Precision.INEXACT)
    .bitmapConfig(android.graphics.Bitmap.Config.RGB_565)
    .scale(Scale.FIT)
    .memoryCacheKey(memoryKey)
    .diskCachePolicy(CachePolicy.DISABLED)
    .placeholderMemoryCacheKey(placeholderKey)
    .crossfade(false)
    .build()

/**
 * 立刻显示的是 [reviewImageRequest]。
 * 大 PNG，或 RAW 预览比屏幕小，停在当前张且没放大时，后台解一张屏幕大小的原图。
 * RAW 和大 PNG 放大超过 1 倍时，后台解 [reviewSharpRequest]。放大会取消屏幕那张的解码。
 * 只有解码成功并且已经在内存缓存里，才把 AsyncImage 换过去。失败就留在正在显示的那张上。
 * 已经换上的更清楚图，放回 1 倍也不退回更糊的一倍图。
 */
@Composable
internal fun rememberReviewImageRequest(
    photo: PhotoItem,
    screen: IntSize,
    zoomed: Boolean,
    active: Boolean,
    glanceShort: Boolean,
): ImageRequest {
    val context = LocalContext.current
    val heavy = isHeavyStill(photo.displayName, photo.width, photo.height)
    val eligibleScreen = isLargePng(photo.displayName, photo.width, photo.height) ||
        (isRawFileName(photo.displayName) && glanceShort)
    val loadScreen = active && !zoomed && eligibleScreen
    val loadSharp = active && zoomed && heavy
    val glanceRequest = remember(photo.id, photo.uri, photo.width, photo.height, screen) {
        reviewImageRequest(context, photo, screen)
    }
    val screenRequest = remember(photo.id, photo.uri, screen, heavy) {
        if (heavy) reviewFitRequest(context, photo, screen) else null
    }
    val sharpRequest = remember(photo.id, photo.uri, screen, heavy) {
        if (heavy) reviewSharpRequest(context, photo, screen) else null
    }
    var screenReady by remember(photo.id, photo.uri, screen.width, screen.height) {
        mutableStateOf(screenRequest != null && reviewBitmapReady(context, screenRequest))
    }
    var sharpReady by remember(photo.id, photo.uri, screen.width, screen.height) {
        mutableStateOf(sharpRequest != null && reviewBitmapReady(context, sharpRequest))
    }
    LaunchedEffect(screenRequest, loadScreen) {
        val request = screenRequest ?: return@LaunchedEffect
        if (!loadScreen) return@LaunchedEffect
        if (!reviewBitmapReady(context, request)) screenReady = false
        if (reviewBitmapReady(context, request)) {
            screenReady = true
            return@LaunchedEffect
        }
        val result = context.imageLoader.execute(request)
        // 失败、或成功但没留在内存里：保持正在显示的那张。不能先把 AsyncImage 指到这张请求上。
        screenReady = result is SuccessResult && reviewBitmapReady(context, request)
    }
    LaunchedEffect(sharpRequest, loadSharp) {
        val request = sharpRequest ?: return@LaunchedEffect
        if (!loadSharp) return@LaunchedEffect
        if (!reviewBitmapReady(context, request)) sharpReady = false
        if (reviewBitmapReady(context, request)) {
            sharpReady = true
            return@LaunchedEffect
        }
        val result = context.imageLoader.execute(request)
        sharpReady = result is SuccessResult && reviewBitmapReady(context, request)
    }
    val frame = stillFrame(
        zoomed = zoomed,
        eligibleScreen = eligibleScreen,
        eligibleSharp = heavy,
        screenReady = screenReady && screenRequest != null && reviewBitmapReady(context, screenRequest),
        sharpReady = sharpReady && sharpRequest != null && reviewBitmapReady(context, sharpRequest),
    )
    return when (frame) {
        StillFrame.Sharp -> sharpRequest ?: glanceRequest
        StillFrame.Screen -> screenRequest ?: glanceRequest
        StillFrame.Glance -> glanceRequest
    }
}

/** 看过的 RAW 预览比屏幕小，或预览根本没出来。停到这张上再解原图。 */
internal object GlanceShortfall {
    private val ids = ConcurrentHashMap.newKeySet<Long>()
    fun mark(id: Long) {
        ids.add(id)
    }
    fun contains(id: Long): Boolean = id in ids
}

internal fun drawableLongEdge(drawable: Drawable): Int {
    val bitmap = (drawable as? BitmapDrawable)?.bitmap
    return if (bitmap != null) maxOf(bitmap.width, bitmap.height) else maxOf(drawable.intrinsicWidth, drawable.intrinsicHeight)
}

/**
 * RAW 的一倍图比屏幕小，或这一下失败，记下来。不是 RAW，或这张已经是补过的原图，不改记录。
 * 返回这张现在算不算「预览不够」。
 */
internal fun rawGlanceSeen(
    photo: PhotoItem,
    screen: IntSize,
    resultKey: String?,
    drawable: Drawable?,
): Boolean {
    if (!isRawFileName(photo.displayName)) return GlanceShortfall.contains(photo.id)
    val glanceKey = reviewScreenMemoryKey(photo.id, screen)
    if (resultKey != glanceKey) return GlanceShortfall.contains(photo.id)
    val screenEdge = maxOf(screen.width, screen.height)
    val longEdge = drawable?.let { drawableLongEdge(it) }
    if (drawable == null || (screenEdge > 0 && longEdge != null && longEdge > 0 && longEdge < screenEdge)) {
        GlanceShortfall.mark(photo.id)
    }
    return GlanceShortfall.contains(photo.id)
}

private fun reviewBitmapReady(context: android.content.Context, request: ImageRequest): Boolean {
    val key = request.memoryCacheKey ?: return false
    return context.imageLoader.memoryCache?.get(key) != null
}

/** 上滑顶部中性暗角（移走），下滑底部琥珀显影光（收藏）或暖褐暗房光（底片袋）。 */
@Composable
private fun SwipeGlow(state: ReviewStageState, modifier: Modifier) {
    Box(
        modifier
            .fillMaxSize()
            .drawWithCache {
                val amber = Brush.radialGradient(
                    0f to DarkroomColors.Amber.copy(alpha = 0.48f),
                    0.55f to DarkroomColors.Amber.copy(alpha = 0.12f),
                    0.75f to Color.Transparent,
                    center = Offset(size.width / 2f, size.height),
                    radius = size.width * 1.35f,
                )
                val kraft = Brush.radialGradient(
                    0f to DarkroomColors.KraftHigh.copy(alpha = 0.44f),
                    0.55f to DarkroomColors.Kraft.copy(alpha = 0.12f),
                    0.75f to Color.Transparent,
                    center = Offset(size.width / 2f, size.height),
                    radius = size.width * 1.35f,
                )
                val trashVignette = Brush.radialGradient(
                    0.4f to Color.Transparent,
                    1f to Color.Black.copy(alpha = 0.55f),
                    center = Offset(size.width / 2f, size.height * 0.38f),
                    radius = maxOf(size.width * 1.2f, size.height * 0.7f),
                )
                onDrawBehind {
                    val dy = state.dy
                    val after = state.releaseCue.value
                    if (dy == 0f && after > 0f) {
                        val brush = when {
                            state.releaseCueUp -> trashVignette
                            state.releaseCueAmber -> amber
                            else -> kraft
                        }
                        drawRect(brush, alpha = after)
                        return@onDrawBehind
                    }
                    if (dy == 0f) return@onDrawBehind
                    val pre = ReviewGestureMath.cueProgress(dy, state.thresholds)
                    val past = state.pastAnim.value
                    if (dy < 0f) {
                        val a = (pre * DOWN_VIGNETTE_PRE + (1f - DOWN_VIGNETTE_PRE) * past).coerceIn(0f, 1f)
                        drawRect(trashVignette, alpha = a)
                    } else {
                        val hovered = state.hoveredDropTarget
                        val isFav = hovered == com.winters.cleanphotos.domain.model.ReviewDropTarget.Favorite ||
                            hovered == com.winters.cleanphotos.domain.model.ReviewDropTarget.Unfavorite
                        val a = (pre * UP_GLOW_PRE + (1f - UP_GLOW_PRE) * past).coerceIn(0f, 1f)
                        drawRect(if (isFav) amber else kraft, alpha = a)
                    }
                }
            },
    )
}

/**
 * 两层余影（b-darkroom-motion 卡 04 `.c4-trail`）：照片本身的半透明副本，延迟 50 / 100ms、透明度 0.4 / 0.18，
 * 走同一条离场路径（读延迟样本）。每层和飞走的照片一样带琥珀光：1dp 琥珀 40% 外圈 + 琥珀 38% 外发光（下移 24dp、模糊 70dp），
 * 光和外圈只画在照片外面（同 CSS box-shadow），所以按层整体透明度用 ModulateAlpha 逐笔乘上即可，不开离屏层。
 * 图片复用当前页同一个请求 / 内存缓存键，不额外解码。
 */
@Composable
private fun AmberAfterimages(f: ExitFlight, imageSize: IntSize) {
    val photo = (f.page as? ReviewPage.Photo)?.photo ?: return
    val context = LocalContext.current
    val density = androidx.compose.ui.platform.LocalDensity.current
    val request = remember(photo.id, photo.uri, imageSize) { reviewImageRequest(context, photo, imageSize) }
    val fit = remember(photo.width, photo.height, imageSize) {
        ReviewGestureMath.fitSize(photo.width, photo.height, imageSize.width.toFloat(), imageSize.height.toFloat())
    }
    val fitDp = with(density) { DpSize(fit.width.toDp(), fit.height.toDp()) }
    val shape = RoundedCornerShape(LIFT_CORNER)
    // 后一层（0.18）先画、在下面，和设计稿 t2 / t1 的叠放顺序一致
    AFTERIMAGES.asReversed().forEach { (delayFraction, layerAlpha) ->
        Box(
            Modifier
                .zIndex(3.5f)
                .fillMaxSize()
                .graphicsLayer {
                    val pt = f.progress.value - delayFraction
                    if (pt <= 0f) {
                        alpha = 0f
                        return@graphicsLayer
                    }
                    val pose = ExitPath.pose(f, pt)
                    translationX = pose.x
                    translationY = pose.y
                    scaleX = pose.scale; scaleY = pose.scale
                    alpha = layerAlpha * pose.alpha
                    compositingStrategy = CompositingStrategy.ModulateAlpha
                },
            contentAlignment = Alignment.Center,
        ) {
            // 琥珀外发光 + 1dp 外圈：裁掉照片区域，只留照片外面
            Box(
                Modifier
                    .size(fitDp)
                    .drawWithCache {
                        val r = LIFT_CORNER.toPx()
                        val hole = Path().apply { addRoundRect(RoundRect(0f, 0f, size.width, size.height, CornerRadius(r))) }
                        val ring = 1.dp.toPx()
                        onDrawWithContent {
                            clipPath(hole, ClipOp.Difference) {
                                this@onDrawWithContent.drawContent()
                                drawRoundRect(
                                    color = AFTERIMAGE_RING,
                                    topLeft = Offset(-ring / 2f, -ring / 2f),
                                    size = Size(size.width + ring, size.height + ring),
                                    cornerRadius = CornerRadius(r + ring / 2f),
                                    style = Stroke(ring),
                                )
                            }
                        }
                    }
                    .dropShadow(shape, Shadow(radius = 70.dp, color = AFTERIMAGE_GLOW, offset = DpOffset(0.dp, 24.dp))),
            )
            AsyncImage(
                model = request,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.size(fitDp).clip(shape),
            )
        }
    }
}

/**
 * 过阈值后照片描边：上滑琥珀 55%（未过 20%）、下滑相纸白 8%（未过 6%）。
 * 画在色调层外，透明度乘上照片当前亮度（等同于描边跟着照片一起压暗）。
 * 描边贴着照片本身：没铺满时只框照片、不框环境光，照片是直角所以描边也是直角。
 */
private fun Modifier.liftRim(state: ReviewStageState, photo: PhotoItem?, brightness: () -> Float): Modifier = drawWithCache {
    val stroke = Stroke(width = 1.dp.toPx())
    val fit = ReviewGestureMath.fitSize(photo?.width, photo?.height, size.width, size.height)
    val fullBleed = fit.width >= size.width - 1f && fit.height >= size.height - 1f
    val corner = if (fullBleed) LIFT_CORNER.toPx() else 0f
    val topLeft = Offset((size.width - fit.width) / 2f, (size.height - fit.height) / 2f)
    onDrawWithContent {
        drawContent()
        val dy = state.dy
        if (dy == 0f || state.axis != DragAxis.Vertical) return@onDrawWithContent
        val lift = ReviewGestureMath.cueProgress(dy, state.thresholds)
        val past = state.pastAnim.value
        val color = if (dy < 0f) {
            DarkroomColors.Paper.copy(alpha = 0.06f + 0.02f * past)
        } else {
            val hovered = state.hoveredDropTarget
            val isFav = hovered == com.winters.cleanphotos.domain.model.ReviewDropTarget.Favorite ||
                hovered == com.winters.cleanphotos.domain.model.ReviewDropTarget.Unfavorite
            if (isFav) DarkroomColors.Amber.copy(alpha = 0.2f + 0.35f * past)
            else DarkroomColors.Paper.copy(alpha = 0.14f + 0.2f * past)
        }
        drawRoundRect(color = color, topLeft = topLeft, size = fit, cornerRadius = CornerRadius(corner * lift), style = stroke, alpha = lift * brightness().coerceIn(0f, 1f))
    }
}

/**
 * 连续压暗 / 去色：graphicsLayer 的 colorFilter，只在 layer 属性阶段读值（拖动不触发重组、不重录内容）。
 * 照片在离屏层里只画一次，之后每帧只按新色调合成；恒等时去掉 colorFilter，不占离屏层。
 * （原先每帧全屏 saveLayer 重画整张大图，1440p 下拖动 / 离场 / 翻页时同时两三层，是 GPU 的主要开销。）
 */
internal fun Modifier.tone(saturation: () -> Float, brightness: () -> Float): Modifier = graphicsLayer {
    val s = saturation()
    val b = brightness()
    // 每帧新矩阵：Compose 的 ColorFilter 按矩阵内容判等，复用同一个数组会让 layer 认为「没变」而不更新
    colorFilter = if (s >= 0.999f && b >= 0.999f) null else ColorFilter.colorMatrix(ColorMatrix(DevelopMatrix.compose(b, 1f, s)))
}

/** .lift 圆角 32dp（随拖动距离出现）。 */
internal val LIFT_CORNER = 32.dp
private const val UP_GLOW_PRE = 0.38f
private const val DOWN_VIGNETTE_PRE = 0.5f
private val AFTERIMAGES = listOf(50f / 250f to 0.4f, ExitPath.TRAIL_TAIL to 0.18f)
/** .c4-trail box-shadow：0 0 0 1px rgba(242,169,59,.4)、0 24px 70px rgba(242,169,59,.38)。 */
private val AFTERIMAGE_RING = DarkroomColors.Amber.copy(alpha = 0.4f)
private val AFTERIMAGE_GLOW = DarkroomColors.Amber.copy(alpha = 0.38f)
/** 教学期间照片压暗到 32%、饱和 0.6。 */
private const val TUTORIAL_BRIGHTNESS = 0.32f
private const val TUTORIAL_SATURATION = 0.6f
