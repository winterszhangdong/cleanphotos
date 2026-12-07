package com.winters.cleanphotos.feature.review

import androidx.compose.ui.semantics.CustomAccessibilityAction
import com.winters.cleanphotos.core.text.asString
import com.winters.cleanphotos.R
import androidx.compose.ui.res.stringResource
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.res.Configuration
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import kotlinx.coroutines.flow.first
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import coil.imageLoader
import androidx.compose.ui.graphics.asImageBitmap
import com.winters.cleanphotos.core.navigation.AppDockEffect
import com.winters.cleanphotos.core.navigation.DockMode
import com.winters.cleanphotos.core.navigation.LocalAppDock
import com.winters.cleanphotos.core.design.BottomTab
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.GestureTokens
import com.winters.cleanphotos.core.design.GlassBackdropHost
import com.winters.cleanphotos.core.design.GlassIconButton
import com.winters.cleanphotos.core.navigation.BackdropSnapshot
import com.winters.cleanphotos.core.navigation.isNavEntering
import com.winters.cleanphotos.core.navigation.predictiveBackdrop
import com.winters.cleanphotos.core.navigation.predictiveClip
import com.winters.cleanphotos.core.navigation.predictiveShrink
import com.winters.cleanphotos.core.navigation.rememberPredictiveBack
import com.winters.cleanphotos.core.navigation.navChrome
import com.winters.cleanphotos.core.navigation.sharedPhoto
import com.winters.cleanphotos.core.design.Haptics
import com.winters.cleanphotos.core.design.LocalAnimationsEnabled
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.core.design.SystemBarIcons
import com.winters.cleanphotos.core.design.glassBackdropSource
import com.winters.cleanphotos.core.media.MotionReplayPill
import com.winters.cleanphotos.core.media.PlaybackAutoplay
import com.winters.cleanphotos.core.media.PlaybackCenterButton
import com.winters.cleanphotos.core.media.PlaybackProgressRow
import com.winters.cleanphotos.core.media.PlaybackSurface
import com.winters.cleanphotos.core.media.rememberPlaybackEngine
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.DetailsMode
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoActionType
import com.winters.cleanphotos.domain.model.PhotoAlbum
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaybackTarget
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import com.winters.cleanphotos.domain.model.ReviewPage
import com.winters.cleanphotos.domain.model.ReviewPhotoTap
import com.winters.cleanphotos.domain.model.ReviewScope
import com.winters.cleanphotos.domain.model.awaitingAutoplay
import com.winters.cleanphotos.domain.model.playbackChrome
import com.winters.cleanphotos.domain.model.playbackPhase
import com.winters.cleanphotos.domain.model.reviewPhotoTap
import com.winters.cleanphotos.feature.compress.CompressConfirmSheet
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs

/**
 * 清理页（暗房）。
 * 只做展示与手势；业务全部在 [ReviewViewModel]（上下滑立即返回下一页 key，UI 同帧切换）。
 */
@Composable
fun ReviewScreen(
    uiState: ReviewUiState,
    onSwipeUp: (Long) -> String?,
    onSwipeDown: (Long) -> String?,
    onDropPhoto: (Long, ReviewDropTarget) -> String? = { id, _ -> onSwipeDown(id) },
    onSelectDefaultTarget: (ReviewDropTarget) -> Unit = {},
    onCreateAlbum: (String, Boolean) -> String? = { _, _ -> null },
    onPageSettled: (String) -> Unit,
    onUndo: (Long) -> String?,
    onUndoExpired: (Long) -> Unit,
    onDismissError: () -> Unit,
    onNavigateBack: () -> Unit,
    onDismissTutorial: () -> Unit,
    onPlaybackMuted: (Boolean) -> Unit,
    onInspectCompress: suspend (PhotoItem) -> List<CompressVideoPlan.Request> = { emptyList() },
    onConfirmCompress: (PhotoItem, CompressVideoPlan.Preset) -> Unit = { _, _ -> },
    onOpenCompressDrawer: () -> Unit = {},
    /** 随机一天清理模式下的「换一天 / 再抽一天」回调；普通清理为 null。 */
    onShuffleDay: (() -> Unit)? = null,
    /** 入口照片：会话还在加载时先用它的网格缩略图铺满，避免进入那几帧空屏。 */
    entryPhotoId: Long? = null,
    modifier: Modifier = Modifier,
) {
    SystemBarIcons(lightBackground = false)
    val landscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
    ImmersiveInLandscape(landscape)
    val density = LocalDensity.current
    val view = LocalView.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var confirmCompressPhoto by remember { mutableStateOf<PhotoItem?>(null) }
    var inspectedRequests by remember { mutableStateOf<List<CompressVideoPlan.Request>?>(null) }
    LaunchedEffect(confirmCompressPhoto?.id) {
        val target = confirmCompressPhoto
        inspectedRequests = null
        if (target != null) {
            inspectedRequests = onInspectCompress(target)
        }
    }
    val stage = remember { ReviewStageState(scope) }
    val engine = rememberPlaybackEngine()
    var manualDetails by remember { mutableStateOf(false) }
    var pickerOpen by remember { mutableStateOf(false) }
    var pickerFileCurrent by remember { mutableStateOf(false) }
    val back = rememberPredictiveBack(enabled = confirmCompressPhoto == null && !pickerOpen, onBack = onNavigateBack)

    val statusTop = if (landscape) 0.dp else WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    var size by remember { mutableStateOf(IntSize.Zero) }

    // —— 同步 ViewModel 序列（本地 currentKey 优先，见 ReviewStageState.syncFromViewModel）——
    stage.syncFromViewModel(uiState.pages, uiState.currentKey, uiState.restoreEpoch)
    val playbackPinned = stage.playbackPinnedKey
    val playback = uiState.playback
    val currentPhotoForPlayback = (stage.currentPage as? ReviewPage.Photo)?.photo
    // 钉住期间不换片。弹簧落定、钉松开之后，只装和当前页是同一张的目标。
    SideEffect {
        if (playbackPinned == null) {
            engine.ensureLoaded(playback?.takeIf { currentPhotoForPlayback?.uri == it.uri })
        }
        engine.ensureMuted(uiState.playbackMuted)
    }
    val playbackHostKey = playbackPinned ?: stage.currentKey
    val playbackHost = (stage.pages.firstOrNull { it.key == playbackHostKey } as? ReviewPage.Photo)?.photo
    val media = engine.media
    // 钉住时只要地址还是这一页就继续画定格帧。没钉住时必须和 uiState.playback 是同一个目标，
    // 否则翻到新页的那几帧会把上一张的画面盖上去。
    val playbackOnHost = when {
        media == null || playbackHost?.uri != media.uri -> null
        playbackPinned != null -> media
        media == playback -> media
        else -> null
    }
    if (playbackPinned == null) {
        stage.activeVideoHostKey = stage.currentKey.takeIf { playbackOnHost != null }
    }
    PlaybackAutoplay(
        engine,
        settled = stage.playbackSettled && playbackPinned == null && playbackOnHost != null,
    )

    with(density) {
        stage.thresholds = ReviewThresholds(
            vertical = GestureTokens.VerticalThreshold.toPx(),
            verticalFlingVelocity = GestureTokens.VERTICAL_FLING_VELOCITY_DP * this.density,
            minFlingDistance = GestureTokens.MinFlingDistance.toPx(),
            horizontal = ReviewGestureMath.horizontalThreshold(
                size.width.toFloat(), GestureTokens.HorizontalThresholdMin.toPx(), GestureTokens.HorizontalThresholdMax.toPx(),
            ),
            horizontalFlingVelocity = GestureTokens.HORIZONTAL_FLING_VELOCITY_DP * this.density,
            effectCap = GestureTokens.EffectCapDistance.toPx(),
            edgeLength = size.width * GestureTokens.EDGE_RESISTANCE_LENGTH_FRACTION,
        )
    }
    stage.densityValue = density.density
    stage.dockTargets = uiState.dockTargets
    stage.defaultDropTarget = uiState.defaultDropTarget
    stage.onSettled = onPageSettled
    stage.onSwipe = { release, id ->
        val key = if (release == VerticalRelease.Up) onSwipeUp(id) else onSwipeDown(id)
        if (key == null) stage.sessionEndedLocally = true
        key
    }
    stage.onDropTarget = { id, target ->
        val key = onDropPhoto(id, target)
        if (key == null) stage.sessionEndedLocally = true
        key
    }
    stage.onOpenMoreAlbums = {
        pickerFileCurrent = true
        pickerOpen = true
    }
    stage.onDockIndexChanged = { Haptics.dayChange(view) }
    stage.onThresholdChanged = { past -> if (past) Haptics.thresholdActivate(view) else Haptics.thresholdDeactivate(view) }
    stage.onDayChanged = { Haptics.dayChange(view) }
    stage.trashTarget = { trashTargetOffset(size, density, statusTop) }
    val navBottomPx = with(density) { navBottom.toPx() }
    stage.dockGeometry = { count ->
        ReviewDockGeometry(count, size.width.toFloat(), size.height.toFloat(), navBottomPx, landscape, density.density)
    }
    stage.liftCornerPx = with(density) { LIFT_CORNER.toPx() }
    stage.hasAmbient = { photo ->
        photoNeedsAmbient(photo, IntSize(size.width.coerceAtLeast(1), size.height.coerceAtLeast(1))) &&
            com.winters.cleanphotos.core.design.ApiTier.Current.hasBlur
    }

    // 会话没能建立（加载失败 / 起点照片已不存在）：让错误提示停留一会儿再回到入口页，不留一块没有返回按钮的黑屏
    LaunchedEffect(uiState.loadFailed) {
        if (uiState.loadFailed) {
            delay(ERROR_VISIBLE_MS)
            onNavigateBack()
        }
    }
    // 会话结束且没有小结：等离场 / 飞进袋口整段（含收藏余影）播完，原地换成「这一批整理完了」。
    // 撤回条还没到期就留在这里等它：直接回入口页会把撤回一起丢掉（撤回只属于这个 ViewModel）。
    // 点撤回后 isCompleted 变回 false，这里被取消，不会回入口页。
    var sessionDone by remember { mutableStateOf(false) }
    val undoPending by rememberUpdatedState(uiState.undo != null)
    LaunchedEffect(uiState.isCompleted) {
        sessionDone = false
        if (uiState.isCompleted) {
            delay((MotionDurations.EXIT_MAIN_MAX * (1f + DockFlightPath.TRAIL_TAIL)).toLong())
            sessionDone = true
            snapshotFlow { undoPending }.first { !it }
            onNavigateBack()
        }
    }
    // 预取一倍时立刻要看的那张：往后 3 张（连续快滑时每 ~180ms 前进一张，只预取 2 张会被追上）、往回 2 张。
    // JPEG 和不大的 PNG 是按屏幕解的原图，RAW 是内嵌预览，大 PNG 是系统缩略图。
    // 当前页的环境光也在这里先做好。停稳后补的屏幕大小原图，和放大用的 3 倍图，都不预取。
    val imageSize = remember(size) { IntSize(size.width.coerceAtLeast(1), size.height.coerceAtLeast(1)) }
    LaunchedEffect(stage.currentKey, uiState.pages, imageSize) {
        val i = uiState.pages.indexOfFirst { it.key == stage.currentKey }
        if (i < 0 || size == IntSize.Zero) return@LaunchedEffect
        val blurPx = with(density) { AMBIENT_BLUR.toPx() }
        for (j in listOf(i, i + 1, i + 2, i + 3, i - 1, i - 2)) {
            val p = uiState.pages.getOrNull(j) as? ReviewPage.Photo ?: continue
            if (j != i) context.imageLoader.enqueue(reviewImageRequest(context, p.photo, imageSize))
            launch { loadReviewAmbient(context, p.photo, imageSize, blurPx) }
        }
    }

    val current = stage.currentPage
    val currentPhoto = (current as? ReviewPage.Photo)?.photo
    val onSummary = current is ReviewPage.Summary
    val compressHere = currentPhoto != null && uiState.compress.activeSourceId == currentPhoto.id
    val queuedHere = currentPhoto != null && currentPhoto.id in uiState.compress.queuedIds
    val tutorial = uiState.showTutorial && !onSummary
    stage.verticalEnabled = { !tutorial && !compressHere }
    val randomDay = uiState.randomDay
    var initialDatePeek by remember { mutableStateOf(false) }
    var peekedDayKey by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(randomDay?.dayKey, uiState.isLoading, tutorial) {
        if (randomDay == null || uiState.isLoading) {
            initialDatePeek = false
            return@LaunchedEffect
        }
        if (tutorial) {
            initialDatePeek = false
            peekedDayKey = randomDay.dayKey
            return@LaunchedEffect
        }
        if (peekedDayKey != randomDay.dayKey) {
            peekedDayKey = randomDay.dayKey
            initialDatePeek = true
            delay(MotionDurations.RANDOM_DAY_DATE_PEEK.toLong())
            initialDatePeek = false
        }
    }
    val pageIsVideo = playback is PlaybackTarget.Video && currentPhoto?.uri == playback.uri
    val pageIsMotion = playback is PlaybackTarget.MotionPhoto && currentPhoto?.uri == playback.uri
    // 拖动在 onDragEnd 里先清掉，playbackSettled 要等弹簧结束才回来，中心键盖住整段回弹。
    val gestureActive = stage.dragging || !stage.playbackSettled
    var transportShown by remember { mutableStateOf(false) }
    LaunchedEffect(currentPhoto?.id) { transportShown = false }
    val phase = playbackPhase(engine.started, engine.userPaused, engine.ended, engine.playing)
    val chrome = playbackChrome(
        isVideo = pageIsVideo,
        phase = phase,
        gestureActive = gestureActive,
        pinnedOrExiting = stage.playbackPinnedKey != null,
        awaitingAutoplay = awaitingAutoplay(
            animationsEnabled = LocalAnimationsEnabled.current,
            settled = stage.playbackSettled && playbackPinned == null && playbackOnHost != null,
            resumed = engine.resumed,
            started = engine.started,
            userPaused = engine.userPaused,
            ended = engine.ended,
        ),
        transportShown = transportShown,
    )
    LaunchedEffect(engine.playing, pageIsVideo) {
        if (pageIsVideo && engine.playing) manualDetails = false
    }
    // 视频的详情跟阶段走：播放中收起，用户暂停展开，未开始 / 播完保持手动开关。
    // 播放中的单击打开暂停键、进度行和返回，日期和文件信息仍收着。手势取消回弹后，用户暂停会把详情带回来。
    val showDetails = when {
        !pageIsVideo -> manualDetails
        chrome.details == DetailsMode.Shown -> true
        chrome.details == DetailsMode.Hidden -> false
        else -> manualDetails
    }
    val playbackProgressVisible = !tutorial && pageIsVideo && stage.playbackPinnedKey == null && chrome.showProgress
    stage.onPhotoTap = {
        if (!tutorial) {
            initialDatePeek = false
            when (val tap = reviewPhotoTap(pageIsVideo, engine.playing, transportShown, manualDetails)) {
                is ReviewPhotoTap.ToggleTransport -> transportShown = tap.show
                is ReviewPhotoTap.ToggleDetails -> manualDetails = tap.showDetails
                null -> Unit
            }
        }
    }
    stage.onDetailsDismiss = {
        initialDatePeek = false
        manualDetails = false
        transportShown = false
    }
    val videoTapLabel = if (pageIsVideo && !tutorial && engine.playing) {
        stringResource(if (transportShown) R.string.cd_playback_hide_controls else R.string.cd_playback_show_controls)
    } else {
        null
    }
    // 只在「是否竖向拖动 / 方向 / 托盘显隐」翻转时重组整屏；直接读 stage.dy 会让拖动的每一帧都重组 ReviewScreen
    val vertical by remember { derivedStateOf { stage.isVerticalDrag } }
    val upDrag by remember { derivedStateOf { stage.dy < 0f } }
    val dockVisible by remember { derivedStateOf { stage.isDockVisible } }
    val dockHold = stage.dockHold

    // TalkBack 自定义操作：上滑移走 / 下滑收入默认袋 / 左右翻页
    val trashLabel = stringResource(R.string.action_move_to_trash)
    val downLabel = when (val t = uiState.defaultDropTarget) {
        ReviewDropTarget.Favorite -> stringResource(R.string.action_favorite)
        ReviewDropTarget.Unfavorite -> stringResource(R.string.action_unfavorite)
        is ReviewDropTarget.Album -> stringResource(R.string.dock_release_album, t.album.name)
        ReviewDropTarget.More -> stringResource(R.string.dock_more)
    }
    val nextLabel = stringResource(R.string.a11y_next_page)
    val previousLabel = stringResource(R.string.a11y_previous_page)
    val hasNext = stage.nextPage != null
    val hasPrevious = stage.previousPage != null
    val a11yActions = remember(currentPhoto != null, hasNext, hasPrevious, downLabel, trashLabel, nextLabel, previousLabel, compressHere) {
        buildList {
            if (currentPhoto != null && !compressHere) {
                add(CustomAccessibilityAction(trashLabel) { stage.accessibilitySwipe(up = true) })
                add(CustomAccessibilityAction(downLabel) { stage.accessibilitySwipe(up = false) })
            }
            if (hasNext) add(CustomAccessibilityAction(nextLabel) { stage.goNext(); true })
            if (hasPrevious) add(CustomAccessibilityAction(previousLabel) { stage.goPrevious(); true })
        }
    }

    GlassBackdropHost {
        AppDockEffect(DockMode.Hidden) // 用户决定（2026-10-17）：清理页离场 / 撤回不再浮现落点导航
        Box(
            modifier
                .fillMaxSize()
                .onSizeChanged {
                    size = it
                    stage.width = it.width.toFloat()
                    stage.height = it.height.toFloat()
                }
                // 返回手势跟手缩小，后面露出照片页快照
                .predictiveBackdrop(back) { BackdropSnapshot.image }
                .predictiveShrink(back)
                .predictiveClip(back)
                .background(DarkroomColors.Room),
        ) {
            ReviewStage(
                state = stage,
                tutorialDim = tutorial,
                imageSize = imageSize,
                summaries = uiState.summaries,
                summaryContent = { summary, isCurrent ->
                    val i = uiState.pages.indexOfFirst { it.key == ReviewPage.summaryKeyOf(summary.dayKey) }
                    ReviewSummaryPage(
                        summary = summary,
                        isCurrent = isCurrent,
                        showNext = i in 0 until uiState.pages.lastIndex,
                        landscape = landscape,
                        onNext = { stage.goNext() },
                        onBackToPhotos = onNavigateBack,
                        randomDay = randomDay,
                        onDrawAnother = onShuffleDay?.let { shuffle ->
                            {
                                engine.ensureLoaded(null)
                                shuffle()
                            }
                        },
                    )
                },
                modifier = Modifier.glassBackdropSource(),
                accessibilityActions = a11yActions,
                videoHostKey = playbackHostKey.takeIf { playbackOnHost != null },
                videoOverlay = { PlaybackSurface(engine, Modifier.fillMaxSize()) },
                videoTapLabel = videoTapLabel,
                onVideoTap = { stage.onPhotoTap() },
                hidePhotoMark = showDetails || tutorial || dockVisible,
                landscape = landscape,
            )

            PlaybackCenterButton(
                visible = !tutorial && pageIsVideo && playbackOnHost is PlaybackTarget.Video && chrome.showCenter,
                showPause = chrome.showPauseIcon,
                onClick = {
                    engine.togglePlay()
                    transportShown = false
                },
                modifier = Modifier.align(Alignment.Center).zIndex(6f),
            )

            // 会话最后一张处理完、没有小结：撤回条还在时停在这里（见上面 sessionDone）
            AnimatedVisibility(
                visible = sessionDone && stage.currentPage == null,
                enter = fadeIn(tween(MotionDurations.SHORT)),
                exit = fadeOut(tween(MotionDurations.MICRO)),
                modifier = Modifier.zIndex(5f).align(Alignment.Center),
            ) {
                ReviewSessionDone(onBackToPhotos = onNavigateBack)
            }

            // 会话加载中（还没有当前页）：直接取内存里的网格缩略图铺满，进入那几帧不空屏
            val navEntering = isNavEntering()
            if (stage.currentPage == null && uiState.isLoading && entryPhotoId != null) {
                val thumb = remember(entryPhotoId) {
                    // 网格缩略图是硬件位图，Image 不能直接画；拷成软件位图。
                    val cached = coil.Coil.imageLoader(context).memoryCache
                        ?.get(coil.memory.MemoryCache.Key(com.winters.cleanphotos.core.design.photoThumbKey(entryPhotoId)))
                        ?.bitmap ?: return@remember null
                    // 网格缓存里是硬件位图，直接 asImageBitmap 会在绘制时崩溃，先拷成软件位图
                    val software = if (cached.config == android.graphics.Bitmap.Config.HARDWARE) {
                        cached.copy(android.graphics.Bitmap.Config.ARGB_8888, false)
                    } else {
                        cached
                    }
                    software?.asImageBitmap()
                }
                if (thumb != null) {
                    androidx.compose.foundation.Image(
                        bitmap = thumb,
                        contentDescription = null,
                        contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                        // 与随后大图显影的起始态一致（亮度 0.6 / 对比 0.85 / 饱和 0.6），交接时不跳亮度
                        // 共享元素带进来时大图不显影，占位也保持原色
                        colorFilter = if (navEntering) null else androidx.compose.ui.graphics.ColorFilter.colorMatrix(
                            androidx.compose.ui.graphics.ColorMatrix(
                                com.winters.cleanphotos.core.design.DevelopMatrix.compose(
                                    com.winters.cleanphotos.core.design.DevelopProfiles.ReviewNext.brightness.start,
                                    com.winters.cleanphotos.core.design.DevelopProfiles.ReviewNext.contrast.start,
                                    com.winters.cleanphotos.core.design.DevelopProfiles.ReviewNext.saturation.start,
                                ),
                            ),
                        ),
                        modifier = Modifier.zIndex(1f).fillMaxSize().sharedPhoto(entryPhotoId, expandsHere = true),
                    )
                }
            }

            val animationsEnabled = LocalAnimationsEnabled.current
            val showBackButton = showDetails || tutorial || chrome.showBack
            val showTopDate = showDetails || tutorial || initialDatePeek
            val topBarVisible = currentPhoto != null && (showBackButton || showTopDate)
            val peekOnly = initialDatePeek && !showDetails && !tutorial && !chrome.showBack
            var lastTopWasPeekOnly by remember { mutableStateOf(false) }
            if (topBarVisible) lastTopWasPeekOnly = peekOnly
            val topExitMs = if (lastTopWasPeekOnly) MotionDurations.SHORT else MotionDurations.MICRO
            val topEnter = if (animationsEnabled) fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) else EnterTransition.None
            val topExit = if (animationsEnabled) fadeOut(tween(topExitMs, easing = MotionEasings.Standard)) else ExitTransition.None

            // 上下暖黑渐变：详情或随机一天 2s 轻露垫顶部；只唤出进度行时只垫底部，字才看得清
            AnimatedVisibility(
                visible = currentPhoto != null && !tutorial && (showDetails || initialDatePeek),
                enter = topEnter,
                exit = topExit,
                modifier = Modifier
                    .zIndex(5f)
                    .align(Alignment.TopCenter)
                    .navChrome(),
            ) {
                val scrimAlpha = if (showDetails) 1f else GestureTokens.REVIEW_DATE_PEEK_ALPHA
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(if (landscape) 96.dp else 160.dp)
                        .graphicsLayer { alpha = stage.chromeAlpha.value * scrimAlpha }
                        .background(Brush.verticalGradient(listOf(DarkroomColors.ScrimTop, Color.Transparent))),
                )
            }
            if (currentPhoto != null && !tutorial && !landscape && (showDetails || playbackProgressVisible)) {
                Box(
                    Modifier.zIndex(5f).align(Alignment.BottomCenter).fillMaxWidth().height(200.dp).navChrome()
                        .graphicsLayer { alpha = stage.chromeAlpha.value }
                        .background(Brush.verticalGradient(listOf(Color.Transparent, DarkroomColors.ScrimBottom))),
                )
            }

            // 进度条：教学期间不显示
            if (!tutorial && current != null) {
                ReviewProgressBar(
                    progress = uiState.progress[current.key],
                    modifier = Modifier
                        .zIndex(6f)
                        .align(Alignment.TopCenter)
                        .navChrome()
                        .padding(
                            top = statusTop + if (landscape) 12.dp else 8.dp,
                            start = if (landscape) 48.dp else 16.dp,
                            end = if (landscape) 24.dp else 16.dp,
                        )
                        .graphicsLayer { alpha = if (onSummary) 1f else stage.chromeAlpha.value },
                )
            }

            // 进入时不显示（随机一天前 2s 轻露居中日期）。点一次照片才淡入返回和日期；再点一次收回。教学期间仍给出返回。
            // 视频的返回跟暂停键、播放键、进度行一起出现，日期仍只在详情打开时画。
            val showShuffle = randomDay != null && onShuffleDay != null && showDetails && !tutorial
            val showCompressPill = currentPhoto != null &&
                currentPhoto.mediaType == MediaType.Video &&
                !currentPhoto.isTrashed &&
                !pageIsMotion &&
                !tutorial &&
                showBackButton
            val triggerShuffle: () -> Unit = {
                engine.ensureLoaded(null)
                onShuffleDay?.invoke()
            }
            val openCompressEntry: () -> Unit = {
                if (compressHere || queuedHere) {
                    onOpenCompressDrawer()
                } else {
                    currentPhoto?.let { confirmCompressPhoto = it }
                }
            }
            AnimatedVisibility(
                visible = topBarVisible,
                enter = topEnter,
                exit = topExit,
                modifier = Modifier
                    .zIndex(6f)
                    .align(Alignment.TopCenter)
                    .navChrome()
                    .padding(
                        top = statusTop + when {
                            landscape -> 24.dp
                            tutorial -> 12.dp
                            else -> 20.dp
                        },
                        start = if (landscape) 40.dp else 12.dp,
                        end = if (landscape) 24.dp else 12.dp,
                    )
                    .graphicsLayer { alpha = stage.chromeAlpha.value },
            ) {
                ReviewTopBar(
                    photo = currentPhoto,
                    onBack = onNavigateBack,
                    showBack = showBackButton,
                    showDate = showTopDate,
                    dateAlpha = if (showDetails || tutorial) 1f else GestureTokens.REVIEW_DATE_PEEK_ALPHA,
                    randomDay = randomDay,
                    end = when {
                        showShuffle && pageIsMotion -> {
                            {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(Dimens.HeaderActionGap),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    GlassIconButton(onClick = triggerShuffle) {
                                        Icon(
                                            imageVector = DarkroomIcons.Dice,
                                            contentDescription = stringResource(R.string.random_day_another),
                                            tint = DarkroomColors.Paper,
                                            modifier = Modifier.size(Dimens.ToolIcon),
                                        )
                                    }
                                    MotionReplayPill(onClick = {
                                        engine.replayMotion()
                                        manualDetails = false
                                    })
                                }
                            }
                        }
                        showShuffle && showCompressPill -> {
                            {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(Dimens.HeaderActionGap),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    GlassIconButton(onClick = triggerShuffle) {
                                        Icon(
                                            imageVector = DarkroomIcons.Dice,
                                            contentDescription = stringResource(R.string.random_day_another),
                                            tint = DarkroomColors.Paper,
                                            modifier = Modifier.size(Dimens.ToolIcon),
                                        )
                                    }
                                    ReviewCompressPill(
                                        runningHere = compressHere,
                                        queuedHere = queuedHere,
                                        progressPercent = uiState.compress.progressPercent,
                                        onClick = openCompressEntry,
                                    )
                                }
                            }
                        }
                        showShuffle -> {
                            { ReviewShufflePill(onClick = triggerShuffle) }
                        }
                        pageIsMotion && showDetails && !tutorial -> {
                            {
                                MotionReplayPill(onClick = {
                                    engine.replayMotion()
                                    manualDetails = false
                                })
                            }
                        }
                        showCompressPill -> {
                            {
                                ReviewCompressPill(
                                    runningHere = compressHere,
                                    queuedHere = queuedHere,
                                    progressPercent = uiState.compress.progressPercent,
                                    onClick = openCompressEntry,
                                )
                            }
                        }
                        else -> null
                    },
                )
            }

            // 上滑移入垃圾桶松手余韵（仅上滑移走显示，顶部居中）
            val releaseCue by remember { derivedStateOf { stage.releaseCue.value > 0f } }
            if (!vertical && releaseCue && stage.releaseCueUp) {
                ReviewTrashCue(
                    state = stage,
                    released = true,
                    modifier = Modifier
                        .zIndex(7f)
                        .align(Alignment.TopCenter)
                        .fillMaxWidth()
                        .padding(top = statusTop + 24.dp)
                        .graphicsLayer { alpha = stage.releaseCue.value },
                )
            }

            // 上滑移入垃圾桶过阈值提示（顶部居中，中性退影灰/相纸白，零红色）
            if (vertical && upDrag) {
                ReviewTrashCue(
                    state = stage,
                    modifier = Modifier
                        .zIndex(7f)
                        .align(Alignment.TopCenter)
                        .fillMaxWidth()
                        .padding(top = statusTop + 24.dp),
                )
            }

            // 顶部撤回胶囊（2.5s，位于进度条下方，与底部底片袋零遮挡；上滑删除下一张或展开详情时让位）。
            // 小结页和会话结束页上照样显示：删掉当天最后一张、落到小结时也要能撤回。
            val undoVisible = uiState.undo != null && !(vertical && upDrag) && !(showDetails && currentPhoto != null) && !tutorial
            if (currentPhoto != null && !tutorial) {
                val progressVisible = playbackProgressVisible
                AnimatedVisibility(
                    visible = showDetails || progressVisible,
                    enter = fadeIn(tween(MotionDurations.SHORT)),
                    exit = fadeOut(tween(MotionDurations.MICRO)),
                    modifier = Modifier
                        .zIndex(6f)
                        .align(Alignment.BottomStart)
                        .navChrome()
                        .padding(
                            start = if (landscape) 48.dp else 16.dp,
                            end = 16.dp,
                            bottom = navBottom + if (landscape) 20.dp else 32.dp,
                        )
                        .graphicsLayer { alpha = stage.chromeAlpha.value },
                ) {
                    Column {
                        if (progressVisible) {
                            PlaybackProgressRow(
                                engine = engine,
                                muted = uiState.playbackMuted,
                                onMutedChange = onPlaybackMuted,
                                timeStyle = DarkroomText.RvFile,
                                onSeeked = { transportShown = false },
                            )
                        }
                        if (showDetails) {
                            ReviewMeta(
                                currentPhoto,
                                Modifier.fillMaxWidth(),
                                includeDuration = !progressVisible,
                            )
                        }
                    }
                }
            }

            // 底部极简目标胶囊（方案 B：展开详情/视频进度行或竖拖时淡出隐藏，不叠罗汉）
            ReviewTargetPill(
                target = uiState.defaultDropTarget,
                // 松手后托盘还停着等照片飞进袋口时也让开：飞入不能叠在胶囊上
                visible = currentPhoto != null && !tutorial && !onSummary && !vertical && dockHold == null &&
                    !showDetails && !playbackProgressVisible && !pickerOpen,
                onClick = {
                    pickerFileCurrent = false
                    pickerOpen = true
                },
                modifier = Modifier
                    .zIndex(7f)
                    .align(Alignment.BottomCenter)
                    .navChrome()
                    .padding(bottom = navBottom + if (landscape) 8.dp else 16.dp),
            )

            // 下滑 >24dp 浮现的紧凑暗房底片袋条；松手收进袋子后停在命中格（过阈值那一档）等照片飞进去
            val dockTargets = dockHold?.targets ?: uiState.dockTargets
            ReviewFilingDockTray(
                targets = dockTargets,
                activeIndex = dockHold?.index ?: stage.dockHoverIndex,
                pastThreshold = dockHold != null || stage.pastThreshold,
                visible = dockVisible && !tutorial && !onSummary,
                geometry = stage.dockGeometry(dockTargets.size),
                modifier = Modifier.zIndex(8f),
            )
            ReviewDockFlights(stage, imageSize, Modifier.zIndex(8.5f))

            ReviewUndoBar(
                undo = uiState.undo,
                visible = undoVisible,
                onUndo = {
                    val info = uiState.undo
                    if (info != null) {
                        val key = onUndo(info.seq)
                        if (key == ReviewPage.keyOf(info.photo.id)) {
                            stage.sessionEndedLocally = false
                            stage.undo(
                                ReviewPage.Photo(info.photo),
                                if (info.type == PhotoActionType.MoveToTrash) ExitKind.Up else ExitKind.Down,
                            )
                        }
                    }
                },
                onExpired = onUndoExpired,
                modifier = Modifier
                    .zIndex(9f)
                    .align(if (landscape) Alignment.TopEnd else Alignment.TopCenter)
                    .padding(
                        top = statusTop + if (landscape) 22.dp else 20.dp,
                        start = if (landscape) 0.dp else 16.dp,
                        end = if (landscape) 24.dp else 16.dp,
                    )
                    .then(if (landscape) Modifier.width(320.dp) else Modifier.fillMaxWidth()),
            )

            // 会话首尾越界提示
            EdgeHint(stage, Modifier.zIndex(6f).align(Alignment.Center))

            if (tutorial) {
                Box(Modifier.zIndex(10f).fillMaxSize()) {
                    ReviewTutorialOverlay(topInset = statusTop, bottomInset = navBottom, onKnow = onDismissTutorial)
                }
            }

            uiState.errorMessage?.let { message ->
                LaunchedEffect(message) {
                    delay(ERROR_VISIBLE_MS)
                    onDismissError()
                }
                Text(
                    message.asString(),
                    style = DarkroomText.EdgeHint,
                    modifier = Modifier
                        .zIndex(11f)
                        .align(Alignment.BottomCenter)
                        .padding(bottom = navBottom + 104.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(DarkroomColors.UndoGlass)
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                )
            }

            ReviewTargetPickerSheet(
                visible = pickerOpen,
                fileCurrentMode = pickerFileCurrent,
                scope = uiState.scope,
                defaultTarget = uiState.defaultDropTarget,
                albums = uiState.allAlbums,
                onSelectTarget = { target ->
                    val shouldFile = pickerFileCurrent
                    pickerOpen = false
                    if (shouldFile && target is ReviewDropTarget.Album) {
                        stage.fileCurrentFromPicker(target)
                    } else {
                        onSelectDefaultTarget(target)
                    }
                },
                onCreateAlbum = { name ->
                    val shouldFile = pickerFileCurrent
                    pickerOpen = false
                    val newKey = onCreateAlbum(name, shouldFile)
                    if (shouldFile && newKey == null) stage.sessionEndedLocally = true
                },
                onDismiss = { pickerOpen = false },
                modifier = Modifier.zIndex(18f),
            )

            CompressConfirmSheet(
                visible = confirmCompressPhoto != null,
                photos = confirmCompressPhoto?.let(::listOf).orEmpty(),
                inspected = inspectedRequests,
                onConfirm = { preset ->
                    val picked = confirmCompressPhoto
                    confirmCompressPhoto = null
                    inspectedRequests = null
                    if (picked != null) onConfirmCompress(picked, preset)
                },
                onDismiss = {
                    confirmCompressPhoto = null
                    inspectedRequests = null
                },
                modifier = Modifier.zIndex(20f),
            )

        }
    }
}

/** 会话第一张继续右滑 / 最后一张继续左滑时露出「第一张 / 最后一张」。 */
@Composable
private fun EdgeHint(stage: ReviewStageState, modifier: Modifier) {
    // derivedStateOf：只在越界状态翻转时重组，拖动中 dx 每帧变化不触发重组
    val atStart by remember(stage) { derivedStateOf { stage.dx > 0f && stage.previousPage == null && stage.axis == DragAxis.Horizontal } }
    val atEnd by remember(stage) { derivedStateOf { stage.dx < 0f && stage.nextPage == null && stage.axis == DragAxis.Horizontal } }
    if (!atStart && !atEnd) return
    Box(modifier.fillMaxSize()) {
        Text(
            stringResource(if (atStart) R.string.edge_first else R.string.edge_last),
            style = DarkroomText.EdgeHint,
            modifier = Modifier
                .align(if (atStart) Alignment.CenterStart else Alignment.CenterEnd)
                .padding(horizontal = 16.dp)
                .graphicsLayer { alpha = (abs(stage.dx) / (stage.thresholds.edgeLength * 0.5f)).coerceIn(0f, 1f) }
                .clip(RoundedCornerShape(14.dp))
                .background(DarkroomColors.UndoGlass)
                .padding(horizontal = 12.dp, vertical = 6.dp),
        )
    }
}

/** 离场落点（相对屏幕中心）：上滑推向顶部退场位；下滑落向底部底片袋。 */
private fun trashTargetOffset(
    size: IntSize,
    density: androidx.compose.ui.unit.Density,
    statusTop: androidx.compose.ui.unit.Dp,
): Offset = with(density) { Offset(0f, -(size.height / 2f) + (statusTop + 48.dp).toPx()) }

/** 横屏隐藏状态栏（沉浸式），回到竖屏或离开清理页时恢复。 */
@Composable
private fun ImmersiveInLandscape(landscape: Boolean) {
    val view = LocalView.current
    DisposableEffect(landscape) {
        val window = view.context.findActivity()?.window
        val controller = window?.let { WindowCompat.getInsetsController(it, view) }
        if (landscape) {
            controller?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller?.hide(WindowInsetsCompat.Type.statusBars())
        } else {
            controller?.show(WindowInsetsCompat.Type.statusBars())
        }
        onDispose { controller?.show(WindowInsetsCompat.Type.statusBars()) }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private const val ERROR_VISIBLE_MS = 2500L
