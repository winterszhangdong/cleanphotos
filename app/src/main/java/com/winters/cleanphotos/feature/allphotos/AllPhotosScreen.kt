package com.winters.cleanphotos.feature.allphotos

import com.winters.cleanphotos.core.text.asString
import com.winters.cleanphotos.core.locale.currentLocale
import com.winters.cleanphotos.R
import com.winters.cleanphotos.domain.model.AppLanguage
import com.winters.cleanphotos.core.locale.labelRes
import com.winters.cleanphotos.core.locale.LanguageSheet
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import com.winters.cleanphotos.core.design.blockTouchesBelow
import com.winters.cleanphotos.core.design.skeletonFill
import androidx.compose.foundation.MutatePriority
import androidx.compose.foundation.background
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerDefaults
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import com.winters.cleanphotos.core.design.MotionEasings
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.paddingFromBaseline
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.rememberLazyListState
import com.winters.cleanphotos.core.design.rememberPhotoGridState
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.rememberAsyncImagePainter
import androidx.activity.compose.BackHandler
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionSprings
import com.winters.cleanphotos.core.navigation.AppDockEffect
import com.winters.cleanphotos.core.navigation.DockMode
import com.winters.cleanphotos.core.navigation.DockScrim
import com.winters.cleanphotos.core.design.ClotheslineArt
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomMenu
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.Haptics
import androidx.compose.ui.platform.LocalView
import com.winters.cleanphotos.core.design.EmptyStateArea
import com.winters.cleanphotos.core.design.EmptyTitleAndBody
import com.winters.cleanphotos.core.design.GhostButton
import com.winters.cleanphotos.core.design.GlassBackdropHost
import com.winters.cleanphotos.core.design.HeaderCount
import com.winters.cleanphotos.core.design.ListFade
import com.winters.cleanphotos.core.design.LocalAnimationsEnabled
import com.winters.cleanphotos.core.design.MenuOption
import com.winters.cleanphotos.core.design.MenuScrim
import com.winters.cleanphotos.core.design.MenuSection
import com.winters.cleanphotos.core.design.MonoWithBold
import com.winters.cleanphotos.core.design.ScopeDial
import com.winters.cleanphotos.core.design.ScreenHeader
import com.winters.cleanphotos.core.design.SkeletonBlock
import com.winters.cleanphotos.core.design.SystemBarIcons
import com.winters.cleanphotos.core.design.TileGrid
import com.winters.cleanphotos.core.design.ToolIconButton
import com.winters.cleanphotos.core.design.dockListBottomPadding
import com.winters.cleanphotos.core.design.glassBackdropSource
import com.winters.cleanphotos.core.design.plainClickable
import com.winters.cleanphotos.core.design.rememberScrollSettled
import com.winters.cleanphotos.core.design.gridScrollTapGuard
import com.winters.cleanphotos.core.design.whenSettled
import com.winters.cleanphotos.core.design.skeletonColor
import com.winters.cleanphotos.core.util.FileSizeFormatter
import com.winters.cleanphotos.core.util.NumberFormatter
import com.winters.cleanphotos.domain.model.PhotoDaySection
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PhotoSortOrder
import com.winters.cleanphotos.domain.model.RandomDayInviteBanner
import com.winters.cleanphotos.domain.model.ScopeLayout
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.feature.compress.CompressConfirmSheet
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.yield
import com.winters.cleanphotos.feature.similar.SimilarList
import com.winters.cleanphotos.feature.similar.SimilarPhase
import com.winters.cleanphotos.feature.similar.SimilarUiState
import com.winters.cleanphotos.feature.similar.SimilarUndoBar
import kotlinx.coroutines.delay

private const val NoLeaveId = Long.MIN_VALUE
private const val NoLeaveIndex = -1

private class LeaveCapture {
    var fn: () -> Unit = {}
}

private class LeaveClear {
    var all: Boolean = false
    var today: Boolean = false
}

/**
 * 照片页。
 * 顶栏和范围按钮叠在列表上，往下翻时一起收起；状态栏留一条暗房底色。
 */
@Composable
fun AllPhotosScreen(
    uiState: AllPhotosUiState,
    permanentlyDenied: Boolean,
    onRequestPermission: () -> Unit,
    onPhotoClick: (Long) -> Unit,
    onTrashClick: () -> Unit,
    onSortOrderChanged: (PhotoSortOrder) -> Unit,
    onScopeChanged: (LibraryScope) -> Unit,
    onShowUnseenChanged: (Boolean) -> Unit,
    onShowUnfiledChanged: (Boolean) -> Unit = {},
    onCommitPendingFilings: () -> Unit = {},
    onDiscardPendingFilings: () -> Unit = {},
    onDismissPendingFilingMessage: () -> Unit = {},
    onViewModeChanged: (AllPhotosViewMode) -> Unit,
    onToggleDayExpanded: (LibraryScope, String) -> Unit,
    similarState: SimilarUiState,
    onSimilarOpen: (String, Long) -> Unit,
    onSimilarCommit: (String) -> Unit,
    onSimilarRetry: () -> Unit,
    onSimilarUndo: () -> Unit,
    onSimilarUndoExpired: (Long) -> Unit,
    modifier: Modifier = Modifier,
    selection: PhotoSelectionState = PhotoSelectionState(),
    selectionActions: PhotoSelectionActions = PhotoSelectionActions.None,
    currentLanguage: AppLanguage = AppLanguage.System,
    onLanguageClick: () -> Unit = {},
    showLanguageSheet: Boolean = false,
    onLanguageSelected: (AppLanguage) -> Unit = {},
    onDismissLanguageSheet: () -> Unit = {},
    registerLeaveCapture: ((() -> Unit) -> Unit)? = null,
    inviteBanner: RandomDayInviteBanner? = null,
    onRandomDayClick: () -> Unit = {},
    onInviteOpen: (RandomDayInviteBanner) -> Unit = {},
    onInviteDismiss: () -> Unit = {},
    onSelectedVideosForCompress: () -> List<PhotoItem> = { emptyList() },
    onInspectCompress: suspend (List<PhotoItem>) -> List<CompressVideoPlan.Request> = { emptyList() },
    onConfirmBatchCompress: (List<PhotoItem>, CompressVideoPlan.Preset) -> Unit = { _, _ -> },
) {
    SystemBarIcons(lightBackground = false)

    if (!uiState.hasPermission) {
        AppDockEffect(DockMode.Hidden)
        PhotoPermissionScreen(permanentlyDenied = permanentlyDenied, onRequest = onRequestPermission, modifier = modifier)
        return
    }

    var menuOpen by remember { mutableStateOf(false) }
    var compressConfirmPhotos by remember { mutableStateOf<List<PhotoItem>>(emptyList()) }
    var compressInspected by remember { mutableStateOf<List<CompressVideoPlan.Request>?>(null) }
    LaunchedEffect(compressConfirmPhotos) {
        val target = compressConfirmPhotos
        compressInspected = null
        if (target.isNotEmpty()) {
            compressInspected = onInspectCompress(target)
        }
    }
    BackHandler(enabled = menuOpen) { menuOpen = false }
    BackHandler(enabled = showLanguageSheet) { onDismissLanguageSheet() }
    val selecting = selection.isSelecting
    BackHandler(enabled = selecting && !menuOpen && compressConfirmPhotos.isEmpty()) { selectionActions.onExit() }
    LaunchedEffect(selecting) {
        if (selecting) menuOpen = false else if (compressConfirmPhotos.isNotEmpty()) {
            compressConfirmPhotos = emptyList()
            compressInspected = null
        }
    }
    val showingSimilar = uiState.scope == LibraryScope.Similar
    val sortToast = remember { SortToastState() }
    val locale = currentLocale()
    val sortLabel = stringResource(if (uiState.sortOrder == PhotoSortOrder.OldestFirst) R.string.sort_oldest else R.string.sort_newest)
    val toastedSort = remember { arrayOf(uiState.sortOrder) }
    LaunchedEffect(uiState.sortOrder) {
        if (toastedSort[0] == uiState.sortOrder) return@LaunchedEffect
        toastedSort[0] = uiState.sortOrder
        sortToast.show(sortLabel)
    }

    // 每个范围一个滚动状态，调用顺序固定，那年今天藏起来也不挪槽位。进程内记住，不写 DataStore。
    val dateScrubActive = remember { DateScrubActive() }
    val pauseAllPrefetch = remember(dateScrubActive) { { dateScrubActive.pausing } }
    val gridAll = rememberPhotoGridState(pausePrefetch = pauseAllPrefetch)
    val gridLarge = rememberPhotoGridState()
    val gridShots = rememberPhotoGridState()
    val gridChat = rememberPhotoGridState()
    val gridToday = rememberPhotoGridState()
    val similarListState = rememberLazyListState()
    // 导航离开时 SaveableStateProvider 会先于子组合的 onDispose 存下 firstVisibleItemIndex。
    // 沉浸 / 展开的下标要在那之前记成锚点，回来、网格第一次测量前再滚到收起后的位置。
    var pendingAllId by rememberSaveable { mutableLongStateOf(NoLeaveId) }
    var pendingAllIndex by rememberSaveable { mutableIntStateOf(NoLeaveIndex) }
    var pendingTodayDay by rememberSaveable { mutableStateOf<String?>(null) }
    var pendingTodayIndex by rememberSaveable { mutableIntStateOf(NoLeaveIndex) }
    var capturedThisEntry by remember { mutableStateOf(false) }
    fun sectionsFor(scope: LibraryScope): List<PhotoDaySection>? =
        uiState.pages[scope]?.sections ?: uiState.sections.takeIf { uiState.scope == scope }
    val captureLeave = remember { LeaveCapture() }
    captureLeave.fn = {
        if (uiState.viewMode == AllPhotosViewMode.Immersive) {
            val sections = sectionsFor(LibraryScope.All)
            val index = gridAll.firstVisibleItemIndex
            val id = sections?.let { DayExpand.photoIdOnImmersiveGrid(it, index) }
            if (id != null) {
                pendingAllId = id
                pendingAllIndex = NoLeaveIndex
            } else {
                pendingAllId = NoLeaveId
                pendingAllIndex = index
            }
        }
        val today = uiState.expandedDays[LibraryScope.OnThisDay]
        if (today != null) {
            pendingTodayDay = today
            pendingTodayIndex = gridToday.firstVisibleItemIndex
        }
        capturedThisEntry = true
    }
    SideEffect { registerLeaveCapture?.invoke(captureLeave.fn) }
    // 在网格组合之前改下标，第一次测量就用收起后的位置。不在组合里读 firstVisibleItemIndex。
    val clearLeave = remember { LeaveClear() }
    clearLeave.all = false
    clearLeave.today = false
    val activeInviteBanner = inviteBanner?.takeIf { it.coverItems.any { item -> item != null } }
    // 多选不撤掉引导卡。撤掉会让整面墙按卡片高度上跳，长按第一张时手指底下的格子会挪走。
    val inviteVisibleInAllDateGrouped = uiState.viewMode == AllPhotosViewMode.DateGrouped &&
        !uiState.unseenOnly &&
        !uiState.unfiledOnly &&
        !uiState.isLoading &&
        activeInviteBanner != null
    val allDateHeaderOffset = if (inviteVisibleInAllDateGrouped) 1 else 0
    if (!capturedThisEntry && (pendingAllId != NoLeaveId || pendingAllIndex != NoLeaveIndex)) {
        val sections = sectionsFor(LibraryScope.All)
        if (sections != null && uiState.viewMode == AllPhotosViewMode.DateGrouped &&
            !(sections.isEmpty() && uiState.isLoading)
        ) {
            val index = if (pendingAllId != NoLeaveId) {
                DayExpand.indexInCollapsedGrid(sections, pendingAllId, headerOffset = allDateHeaderOffset)
            } else {
                DayExpand.indexAfterLeave(
                    sections,
                    immersive = true,
                    expandedDayKey = null,
                    firstIndex = pendingAllIndex,
                    headerOffset = allDateHeaderOffset,
                )
            }
            if (index != null) gridAll.requestScrollToItem(index)
            clearLeave.all = true
        }
    }
    val todayDay = pendingTodayDay
    if (!capturedThisEntry && todayDay != null && uiState.expandedDays[LibraryScope.OnThisDay] == null) {
        val sections = sectionsFor(LibraryScope.OnThisDay)
        if (sections != null && !(sections.isEmpty() && uiState.isLoading)) {
            val index = DayExpand.indexAfterLeave(
                sections,
                immersive = false,
                expandedDayKey = todayDay,
                firstIndex = pendingTodayIndex,
            )
            if (index != null) gridToday.requestScrollToItem(index)
            clearLeave.today = true
        }
    }
    SideEffect {
        if (clearLeave.all) {
            pendingAllId = NoLeaveId
            pendingAllIndex = NoLeaveIndex
        }
        if (clearLeave.today) {
            pendingTodayDay = null
            pendingTodayIndex = NoLeaveIndex
        }
    }
    fun gridFor(scope: LibraryScope): LazyGridState = when (scope) {
        LibraryScope.All -> gridAll
        LibraryScope.LargeFiles -> gridLarge
        LibraryScope.Screenshots -> gridShots
        LibraryScope.ChatApps -> gridChat
        LibraryScope.OnThisDay -> gridToday
        LibraryScope.Similar -> error("相似没有网格")
    }
    val collapse = remember { PhotoChromeCollapse() }
    val scopeHolder = rememberUpdatedState(uiState.scope)
    val density = LocalDensity.current
    val collapseDistance = rememberUpdatedState(
        with(density) { (Dimens.HeaderHeight + Dimens.ScopeRowHeight).toPx() },
    )
    val animateSettle = rememberUpdatedState(LocalAnimationsEnabled.current)
    val settleScope = rememberCoroutineScope()
    val scopes = remember(uiState.showOnThisDay) { visibleLibraryScopes(uiState.showOnThisDay) }
    val pagerState = rememberPagerState(
        initialPage = scopes.indexOf(uiState.scope).coerceAtLeast(0),
    ) { scopes.size }
    val scopesState = rememberUpdatedState(scopes)
    val chromeScroll = remember(collapse) {
        object : NestedScrollConnection {
            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (listAtTop()) collapse.snapExpanded()
                else collapse.follow(consumed.y, collapseDistance.value)
                return Offset.Zero
            }

            override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity {
                collapse.settle(
                    settleScope,
                    collapseDistance.value,
                    atTop = listAtTop(),
                    animate = animateSettle.value,
                )
                return Velocity.Zero
            }

            // 过半的那一页，不是停稳范围：拖到邻页再竖滑时，顶栏跟正在滚的列表。
            fun listAtTop(): Boolean {
                val visible = scopesState.value
                val current = visible[pagerState.currentPage.coerceIn(visible.indices)]
                return if (current == LibraryScope.Similar) {
                    similarListState.firstVisibleItemIndex == 0 && similarListState.firstVisibleItemScrollOffset == 0
                } else {
                    val grid = gridFor(current)
                    grid.firstVisibleItemIndex == 0 && grid.firstVisibleItemScrollOffset == 0
                }
            }
        }
    }
    // 从清理页返回会重新进入组合。只在范围真的变了才把顶栏展开，不改这个范围已经记住的滚动位置。
    var handledScope by rememberSaveable { mutableStateOf(uiState.scope.name) }
    LaunchedEffect(uiState.scope) {
        if (handledScope == uiState.scope.name) return@LaunchedEffect
        handledScope = uiState.scope.name
        collapse.snapExpanded()
    }
    LaunchedEffect(menuOpen, selecting, showLanguageSheet) {
        if (menuOpen || selecting || showLanguageSheet) collapse.snapExpanded()
    }

    val animationsEnabled = LocalAnimationsEnabled.current
    val motion = remember { ScopeDialMotion() }
    val onScopeChangedState = rememberUpdatedState(onScopeChanged)
    fun requestJump(target: Int) {
        if (motion.target == target && motion.jump?.isActive == true) return
        val gen = ++motion.generation
        motion.target = target
        motion.jump?.cancel()
        motion.jump = settleScope.launch {
            try {
                val idle = pagerState.settledPage == target &&
                    pagerState.currentPage == target &&
                    !pagerState.isScrollInProgress
                val heading = pagerState.isScrollInProgress && pagerState.targetPage == target
                if (idle || heading) return@launch
                when (scopeJump(pagerState.currentPage, target, animationsEnabled)) {
                    ScopeJump.Stay -> return@launch
                    ScopeJump.Snap -> {
                        motion.on = false
                        motion.enter.snapTo(1f)
                        pagerState.scrollToPage(target)
                    }
                    ScopeJump.Adjacent -> {
                        motion.on = false
                        motion.enter.snapTo(1f)
                        pagerState.animateScrollToPage(target, animationSpec = MotionSprings.Snappy.spec())
                    }
                    ScopeJump.Far -> {
                        val visual = if (motion.on) {
                            motion.slide.value
                        } else {
                            pagerState.currentPage + pagerState.currentPageOffsetFraction
                        }
                        motion.slide.snapTo(visual)
                        motion.on = true
                        motion.enter.snapTo(0f)
                        pagerState.scrollToPage(target)
                        if (motion.generation == gen) {
                            coroutineScope {
                                launch { motion.slide.animateTo(target.toFloat(), MotionSprings.Snappy.spec()) }
                                launch {
                                    motion.enter.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Standard))
                                }
                            }
                        }
                    }
                }
            } finally {
                if (motion.generation == gen) {
                    motion.on = false
                    motion.target = null
                    motion.enter.snapTo(1f)
                }
            }
        }
    }
    // pager 自己停稳写回的范围。和它相同就不要 requestJump，否则会把已经滑过去的页拉回来。
    val scopeFromPager = remember { PagerScopeMirror(uiState.scope) }
    // 先让 ViewModel 对不齐的页跳过去，再把停稳页写回。跳的过程中不写回旧页。
    LaunchedEffect(pagerState) {
        yield()
        snapshotFlow { pagerState.settledPage }.collect { page ->
            val expected = motion.target
            if (expected != null && page != expected) return@collect
            val targetScope = scopesState.value.getOrNull(page) ?: return@collect
            scopeFromPager.scope = targetScope
            if (targetScope != scopeHolder.value) onScopeChangedState.value(targetScope)
        }
    }
    LaunchedEffect(uiState.scope, scopes) {
        if (uiState.scope == scopeFromPager.scope) return@LaunchedEffect
        if (pagerState.isScrollInProgress && motion.target == null) {
            snapshotFlow { pagerState.isScrollInProgress }.first { !it }
            if (scopeHolder.value == scopeFromPager.scope) return@LaunchedEffect
        }
        val target = scopesState.value.indexOf(scopeHolder.value)
        if (target < 0) return@LaunchedEffect
        val idle = pagerState.settledPage == target &&
            pagerState.currentPage == target &&
            !pagerState.isScrollInProgress
        val heading = pagerState.isScrollInProgress && pagerState.targetPage == target
        if (idle || heading || (motion.target == target && motion.jump?.isActive == true)) return@LaunchedEffect
        requestJump(target)
    }

    var viewAnchor by remember { mutableStateOf<Long?>(null) }
    LaunchedEffect(uiState.viewMode) {
        val id = viewAnchor ?: return@LaunchedEffect
        viewAnchor = null
        if (uiState.scope != LibraryScope.All) return@LaunchedEffect
        val index = indexOfAnchor(
            uiState.sections,
            uiState.viewMode == AllPhotosViewMode.Immersive,
            id,
            headerOffset = if (uiState.viewMode == AllPhotosViewMode.DateGrouped) allDateHeaderOffset else 0,
        )
        gridAll.scrollToItem(index)
    }

    val statusBar = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val chromeHeight = Dimens.HeaderHeight + Dimens.ScopeRowHeight
    val chromeTop = statusBar + chromeHeight
    // 布局阶段才读偏移，组合阶段读会让顶栏每一帧重组。
    val collapseOffsetPx = remember(collapse) { { collapse.offsetPx } }
    val fling = PagerDefaults.flingBehavior(
        state = pagerState,
        snapAnimationSpec = if (animationsEnabled) MotionSprings.Snappy.spec() else snap(),
        snapPositionalThreshold = SCOPE_SNAP_FRACTION,
    )
    val flingState = rememberUpdatedState(fling)
    val scopeScrollEnabled = !selecting && !menuOpen && !showLanguageSheet && compressConfirmPhotos.isEmpty() && !motion.on

    GlassBackdropHost {
        AppDockEffect(
            mode = if (selecting || showLanguageSheet || compressConfirmPhotos.isNotEmpty()) DockMode.Hidden else DockMode.Visible,
            scrim = if (menuOpen) {
                DockScrim(DarkroomColors.MenuScrim, MotionDurations.MENU, MotionDurations.SHORT) { menuOpen = false }
            } else null,
        )
        Box(modifier.fillMaxSize().background(DarkroomColors.Room).nestedScroll(chromeScroll)) {
            HorizontalPager(
                state = pagerState,
                modifier = Modifier.fillMaxSize(),
                // 邻页先组合好。拖进还没组合的页（聊天 → 那年今天）会在拖动中重新测量，位置掉回上一页。
                beyondViewportPageCount = 1,
                flingBehavior = fling,
                userScrollEnabled = scopeScrollEnabled,
                key = { scopes[it] },
            ) { page ->
                val pageScope = scopes[page]
                ScopePageBody(
                    uiState = uiState,
                    pageScope = pageScope,
                    similarState = similarState,
                    similarListState = similarListState,
                    gridState = if (pageScope == LibraryScope.Similar) gridAll else gridFor(pageScope),
                    chromeTop = chromeTop,
                    statusBar = statusBar,
                    chromeHeight = chromeHeight,
                    collapseOffsetPx = collapseOffsetPx,
                    onToggleDayExpanded = onToggleDayExpanded,
                    settled = pageScope == uiState.scope,
                    enter = { motion.enter.value },
                    pageOffset = { (pagerState.currentPage - page) + pagerState.currentPageOffsetFraction },
                    onPhotoClick = onPhotoClick,
                    onTrashClick = onTrashClick,
                    onScopeChanged = onScopeChanged,
                    onShowUnseenChanged = onShowUnseenChanged,
                    onSimilarOpen = onSimilarOpen,
                    onSimilarCommit = onSimilarCommit,
                    onSimilarRetry = onSimilarRetry,
                    selection = selection,
                    selectionActions = selectionActions,
                    dateScrubActive = if (pageScope == LibraryScope.All) dateScrubActive else null,
                    inviteBanner = if (pageScope == LibraryScope.All && inviteVisibleInAllDateGrouped) activeInviteBanner else null,
                    onInviteOpen = onInviteOpen,
                    onInviteDismiss = onInviteDismiss,
                )
            }
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .height(Dimens.NavHeight + Dimens.NavBottom)
                    .background(DarkroomColors.Room)
                    .blockTouchesBelow()
                    .glassBackdropSource(),
            )

            MenuScrim(visible = menuOpen, onDismiss = { menuOpen = false })

            // 拨回来时叠在照片上，要有暗房底色
            Column(
                Modifier
                    .graphicsLayer { translationY = collapse.offsetPx }
                    .background(DarkroomColors.Room)
                    .blockTouchesBelow(),
            ) {
                ScreenHeader(
                    leftAlpha = if (menuOpen) 0.5f else 1f,
                    count = {
                        PhotosHeaderCount(
                            selecting = selecting,
                            selectionCount = selection.count,
                            headerScope = scopes[pagerState.currentPage.coerceIn(scopes.indices)],
                            uiState = uiState,
                            similarState = similarState,
                            locale = locale,
                        )
                    },
                    actions = {
                        if (selecting) {
                            ToolIconButton(onClick = selectionActions.onExit) { tint ->
                                Icon(DarkroomIcons.Close, contentDescription = stringResource(R.string.cd_exit_selection), tint = tint, modifier = Modifier.size(Dimens.ToolIcon))
                            }
                        } else {
                            val diceEnabled = !uiState.isLoading && uiState.totalCount > 0 && !menuOpen
                            val diceAlpha = when {
                                menuOpen -> 0.5f
                                uiState.isLoading || uiState.totalCount == 0 -> 0.35f
                                else -> 1f
                            }
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(Dimens.HeaderActionGap),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                ToolIconButton(
                                    onClick = onRandomDayClick,
                                    enabled = diceEnabled,
                                    modifier = Modifier.alpha(diceAlpha),
                                ) { tint ->
                                    Icon(
                                        DarkroomIcons.Dice,
                                        contentDescription = stringResource(R.string.cd_random_day),
                                        tint = tint,
                                        modifier = Modifier.size(Dimens.ToolIcon),
                                    )
                                }
                                ToolIconButton(
                                    onClick = { menuOpen = !menuOpen },
                                    active = menuOpen,
                                    showPip = uiState.showFilterIndicator,
                                ) { tint ->
                                    Icon(DarkroomIcons.More, contentDescription = stringResource(R.string.cd_more), tint = tint, modifier = Modifier.size(Dimens.ToolIcon))
                                }
                            }
                        }
                    },
                )
                ScopeDial(
                    labels = scopes.map { scopeLabel(it) },
                    progress = {
                        if (motion.on) motion.slide.value
                        else pagerState.currentPage + pagerState.currentPageOffsetFraction
                    },
                    onSelect = { index -> requestJump(index) },
                    selectedIndex = scopes.indexOf(uiState.scope).coerceAtLeast(0),
                    scrollEnabled = scopeScrollEnabled,
                    onDrag = { deltas, velocity ->
                        pagerState.scroll(MutatePriority.UserInput) {
                            val pagePx = pagerState.layoutInfo.pageSize.toFloat()
                            for (pages in deltas) {
                                if (pagePx > 0f) scrollBy(pages * pagePx)
                            }
                            if (pagePx > 0f) {
                                with(flingState.value) { performFling(velocity() * pagePx) }
                            }
                        }
                    },
                )
            }
            Box(
                Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .windowInsetsTopHeight(WindowInsets.statusBars)
                    .background(DarkroomColors.Room)
                    .blockTouchesBelow(),
            )

            SelectionActionBar(
                visible = selecting,
                allFavorite = selection.allSelectedFavorite,
                enabled = !selection.isProcessing && selection.selectedIds.isNotEmpty(),
                onFavorite = selectionActions.onFavorite,
                onMoveToTrash = selectionActions.onMoveToTrash,
                selectedVideoCount = selection.selectedVideoCount,
                hasNonVideoSelected = selection.hasNonVideoSelected,
                onCompressVideos = {
                    val videos = onSelectedVideosForCompress()
                    if (videos.isNotEmpty()) {
                        compressConfirmPhotos = videos
                    } else {
                        selectionActions.onCompressVideos()
                    }
                },
                modifier = Modifier.align(Alignment.BottomCenter),
            )
            if (showingSimilar) {
                SimilarUndoBar(
                    undo = similarState.undo,
                    visible = similarState.undo != null && !selecting,
                    onUndo = onSimilarUndo,
                    onExpired = onSimilarUndoExpired,
                    modifier = Modifier.align(Alignment.BottomCenter),
                )
            } else {
                BatchUndoBar(
                    undo = selection.undo,
                    visible = selection.undo != null && !selecting,
                    onUndo = selectionActions.onUndo,
                    onExpired = selectionActions.onUndoExpired,
                    modifier = Modifier.align(Alignment.BottomCenter),
                )
            }

            // Android 清理页暂存的「待写入相册」汇总条（一键发起一次性系统授权批量移动）
            val showPendingBar = uiState.pendingFilings.isNotEmpty() && !selecting && !menuOpen &&
                !showLanguageSheet && selection.undo == null && similarState.undo == null
            PendingFilingBar(
                count = uiState.pendingFilings.size,
                committing = uiState.committingPendingFilings,
                visible = showPendingBar,
                onCommit = onCommitPendingFilings,
                onDiscard = onDiscardPendingFilings,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(
                        start = Dimens.ScreenSide,
                        end = Dimens.ScreenSide,
                        bottom = Dimens.NavBottom + Dimens.NavHeight + 12.dp,
                    ),
            )
            uiState.pendingFilingMessage?.let { msg ->
                LaunchedEffect(msg) {
                    delay(2500L)
                    onDismissPendingFilingMessage()
                }
                Text(
                    msg.asString(),
                    style = DarkroomText.EdgeHint,
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .navigationBarsPadding()
                        .padding(bottom = Dimens.NavBottom + Dimens.NavHeight + 76.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(DarkroomColors.UndoGlass)
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                )
            }

            SortToast(sortToast)

            fun switchAllView(mode: AllPhotosViewMode) {
                if (mode != uiState.viewMode) {
                    val id = gridAll.layoutInfo.visibleItemsInfo.firstNotNullOfOrNull { it.key as? Long }
                    viewAnchor = id
                    if (id != null) {
                        val targetHasBanner = mode == AllPhotosViewMode.DateGrouped &&
                            !selecting &&
                            !uiState.unseenOnly &&
                            !uiState.isLoading &&
                            activeInviteBanner != null
                        val index = indexOfAnchor(
                            uiState.sections,
                            mode == AllPhotosViewMode.Immersive,
                            id,
                            headerOffset = if (targetHasBanner) 1 else 0,
                        )
                        // 预取窗记的是行号。日期行占满一行，沉浸去掉这些行后，同一个下标的行号会小一截。
                        // 必须在换内容之前跳到新下标：下标变了 requestScrollToItem 会把预取窗清掉。
                        // 留到下一帧再 scrollToItem 就晚了，keepAround 会在主线程把中间所有行组合出来，
                        // 每张再挂共享元素，大库直接 ANR。
                        gridAll.requestScrollToItem(index)
                    }
                    onViewModeChanged(mode)
                }
                menuOpen = false
            }
            DarkroomMenu(
                visible = menuOpen,
                // 顶栏只剩 56dp：菜单紧贴 ⋯ 下方，盖住范围行而不是悬在它下面
                top = Dimens.HeaderHeight,
                sections = buildList {
                    if (uiState.scope == LibraryScope.All) {
                        add(
                            MenuSection(
                                header = stringResource(R.string.menu_view_header),
                                options = listOf(
                                    MenuOption(
                                        stringResource(R.string.view_by_date),
                                        null,
                                        uiState.viewMode == AllPhotosViewMode.DateGrouped,
                                    ) {
                                        switchAllView(AllPhotosViewMode.DateGrouped)
                                    },
                                    MenuOption(
                                        stringResource(R.string.view_immersive),
                                        null,
                                        uiState.viewMode == AllPhotosViewMode.Immersive,
                                    ) {
                                        switchAllView(AllPhotosViewMode.Immersive)
                                    },
                                ),
                            ),
                        )
                    }
                    if (uiState.scope.showsSortMenu) {
                        add(
                            MenuSection(
                                header = stringResource(R.string.menu_sort_header),
                                options = listOf(
                                    MenuOption(stringResource(R.string.sort_newest), null, uiState.sortOrder == PhotoSortOrder.NewestFirst) {
                                        onSortOrderChanged(PhotoSortOrder.NewestFirst)
                                        menuOpen = false
                                    },
                                    MenuOption(stringResource(R.string.sort_oldest), null, uiState.sortOrder == PhotoSortOrder.OldestFirst) {
                                        onSortOrderChanged(PhotoSortOrder.OldestFirst)
                                        menuOpen = false
                                    },
                                ),
                            ),
                        )
                    }
                    add(
                        MenuSection(
                            options = listOf(
                                MenuOption(
                                    label = stringResource(R.string.menu_unseen_only),
                                    trailing = null,
                                    selected = false,
                                    onClick = {
                                        onShowUnseenChanged(!uiState.unseenOnly)
                                        menuOpen = false
                                    },
                                    toggle = uiState.unseenOnly,
                                ),
                                MenuOption(
                                    label = stringResource(R.string.menu_unfiled_only),
                                    trailing = null,
                                    selected = false,
                                    onClick = {
                                        onShowUnfiledChanged(!uiState.unfiledOnly)
                                        menuOpen = false
                                    },
                                    toggle = uiState.unfiledOnly,
                                ),
                            ),
                        ),
                    )
                    add(
                        MenuSection(
                            options = listOf(
                                MenuOption(stringResource(R.string.menu_language), stringResource(currentLanguage.labelRes()), false) {
                                    menuOpen = false
                                    onLanguageClick()
                                },
                            ),
                        ),
                    )
                },
            )
            LanguageSheet(
                visible = showLanguageSheet,
                current = currentLanguage,
                onSelect = onLanguageSelected,
                onDismiss = onDismissLanguageSheet,
            )
            CompressConfirmSheet(
                visible = compressConfirmPhotos.isNotEmpty(),
                photos = compressConfirmPhotos,
                inspected = compressInspected,
                onConfirm = { preset ->
                    val picked = compressConfirmPhotos
                    compressConfirmPhotos = emptyList()
                    compressInspected = null
                    onConfirmBatchCompress(picked, preset)
                },
                onDismiss = {
                    compressConfirmPhotos = emptyList()
                    compressInspected = null
                },
            )
        }
    }
}

@Composable
private fun scopeLabel(scope: LibraryScope): String = when (scope) {
    LibraryScope.All -> stringResource(R.string.scope_all)
    LibraryScope.Similar -> stringResource(R.string.scope_similar)
    LibraryScope.LargeFiles -> stringResource(R.string.filter_large_files)
    LibraryScope.Screenshots -> stringResource(R.string.filter_screenshots)
    LibraryScope.ChatApps -> stringResource(R.string.scope_chat)
    LibraryScope.OnThisDay -> stringResource(R.string.filter_on_this_day)
}

@Composable
private fun RowScope.PhotosHeaderCount(
    selecting: Boolean,
    selectionCount: Int,
    headerScope: LibraryScope,
    uiState: AllPhotosUiState,
    similarState: SimilarUiState,
    locale: java.util.Locale,
) {
    val page = uiState.pages[headerScope]
    val count = page?.visibleCount ?: uiState.visibleCount
    when {
        selecting -> HeaderCount(
            selectionCount,
            unit = pluralStringResource(R.plurals.count_unit, selectionCount),
            sub = stringResource(R.string.header_sub_selected),
        )
        uiState.pageContent(headerScope) == LibraryContent.Loading -> {
            SkeletonBlock(96.dp, 24.dp, modifier = Modifier.align(Alignment.CenterVertically))
            Text(
                stringResource(R.string.photos_loading),
                style = DarkroomText.CountSub,
                modifier = Modifier.align(Alignment.CenterVertically).padding(start = 12.dp - Dimens.CountGap),
            )
        }
        headerScope == LibraryScope.Similar && similarState.phase == SimilarPhase.Failed -> Unit
        headerScope == LibraryScope.Similar && similarState.phase != SimilarPhase.Ready -> {
            SkeletonBlock(96.dp, 24.dp, modifier = Modifier.align(Alignment.CenterVertically))
            if (similarState.compareTotal > 0) {
                Text(
                    stringResource(R.string.similar_comparing, similarState.compared, similarState.compareTotal),
                    style = DarkroomText.CountSub,
                    modifier = Modifier.align(Alignment.CenterVertically).padding(start = 12.dp - Dimens.CountGap),
                )
            }
        }
        headerScope == LibraryScope.Similar -> HeaderCount(
            similarState.groups.size,
            unit = pluralStringResource(R.plurals.unit_group, similarState.groups.size),
            sub = pluralStringResource(
                R.plurals.header_sub_can_move,
                similarState.removableCount,
                similarState.removableCount,
            ),
        )
        headerScope.showsByteTotal -> HeaderCount(
            count,
            unit = pluralStringResource(R.plurals.count_unit, count),
            sub = stringResource(R.string.header_sub_bytes, FileSizeFormatter.format(page?.visibleBytes ?: uiState.visibleBytes, locale)),
        )
        else -> HeaderCount(
            count,
            unit = pluralStringResource(R.plurals.count_unit, count),
        )
    }
}

@Composable
private fun ScopePageBody(
    uiState: AllPhotosUiState,
    pageScope: LibraryScope,
    similarState: SimilarUiState,
    similarListState: LazyListState,
    gridState: LazyGridState,
    chromeTop: Dp,
    statusBar: Dp,
    chromeHeight: Dp,
    collapseOffsetPx: () -> Float,
    onToggleDayExpanded: (LibraryScope, String) -> Unit,
    settled: Boolean,
    enter: () -> Float,
    pageOffset: () -> Float,
    onPhotoClick: (Long) -> Unit,
    onTrashClick: () -> Unit,
    onScopeChanged: (LibraryScope) -> Unit,
    onShowUnseenChanged: (Boolean) -> Unit,
    onSimilarOpen: (String, Long) -> Unit,
    onSimilarCommit: (String) -> Unit,
    onSimilarRetry: () -> Unit,
    selection: PhotoSelectionState,
    selectionActions: PhotoSelectionActions,
    dateScrubActive: DateScrubActive?,
    inviteBanner: RandomDayInviteBanner?,
    onInviteOpen: (RandomDayInviteBanner) -> Unit,
    onInviteDismiss: () -> Unit,
) {
    val page = uiState.pages[pageScope]
    val content = uiState.pageContent(pageScope)
    val showFade = when (content) {
        LibraryContent.Grid -> uiState.errorMessage == null
        LibraryContent.Similar -> uiState.errorMessage == null && similarState.groups.isNotEmpty()
        else -> false
    }
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = enter() }) {
            when (content) {
                LibraryContent.Loading -> LoadingSkeleton(Modifier.padding(top = chromeTop))
                is LibraryContent.Error -> {
                    Box(Modifier.fillMaxSize().padding(top = chromeTop)) {
                        MessageState(stringResource(R.string.photos_error_title), content.message.asString())
                    }
                }
                LibraryContent.Similar -> SimilarList(
                    uiState = similarState,
                    listState = similarListState,
                    contentPadding = PaddingValues(top = chromeTop + Dimens.FreeTop, bottom = dockListBottomPadding()),
                    onOpen = if (settled) onSimilarOpen else { _, _ -> },
                    onCommit = if (settled) onSimilarCommit else { _ -> },
                    onRetry = onSimilarRetry,
                )
                LibraryContent.AllSeen -> AllSeenContent(
                    uiState = uiState,
                    onTrashClick = onTrashClick,
                    onShowSeen = { onShowUnseenChanged(false) },
                )
                LibraryContent.ScopeEmpty -> SmartFilterEmpty(
                    title = stringResource(pageScope.emptyTitleRes()),
                    onShowAll = { onScopeChanged(LibraryScope.All) },
                )
                LibraryContent.ScopeSeen -> ScopeSeenEmpty(onShowSeen = { onShowUnseenChanged(false) })
                LibraryContent.LibraryEmpty -> {
                    Box(Modifier.fillMaxSize().padding(top = chromeTop)) {
                        MessageState(stringResource(R.string.photos_empty_title))
                    }
                }
                LibraryContent.Grid -> PhotoList(
                    uiState = uiState,
                    pageScope = pageScope,
                    sections = page?.sections ?: uiState.sections,
                    reviewSort = if (pageScope.layout == ScopeLayout.Flat) PhotoSortOrder.LargestFirst else uiState.sortOrder,
                    onPhotoClick = if (settled) onPhotoClick else { _ -> },
                    selection = if (settled) selection else PhotoSelectionState(),
                    actions = if (settled) selectionActions else PhotoSelectionActions.None,
                    gridState = gridState,
                    topPadding = chromeTop,
                    statusBar = statusBar,
                    chromeHeight = chromeHeight,
                    collapseOffsetPx = collapseOffsetPx,
                    onToggleDayExpanded = onToggleDayExpanded,
                    dateScrubActive = dateScrubActive,
                    inviteBanner = inviteBanner,
                    onInviteOpen = onInviteOpen,
                    onInviteDismiss = onInviteDismiss,
                )
            }
            if (showFade) ListFade()
        }
        Box(
            Modifier.matchParentSize().drawBehind {
                val shade = pageShadeAlpha(pageOffset(), enter())
                if (shade > 0f) drawRect(DarkroomColors.Room.copy(alpha = shade))
            },
        )
    }
}

@Composable
private fun PhotoList(
    uiState: AllPhotosUiState,
    pageScope: LibraryScope,
    sections: List<PhotoDaySection>,
    reviewSort: PhotoSortOrder,
    onPhotoClick: (Long) -> Unit,
    selection: PhotoSelectionState,
    actions: PhotoSelectionActions,
    gridState: LazyGridState,
    topPadding: Dp,
    statusBar: Dp,
    chromeHeight: Dp,
    collapseOffsetPx: () -> Float,
    onToggleDayExpanded: (LibraryScope, String) -> Unit,
    dateScrubActive: DateScrubActive?,
    inviteBanner: RandomDayInviteBanner?,
    onInviteOpen: (RandomDayInviteBanner) -> Unit,
    onInviteDismiss: () -> Unit,
) {
    val view = LocalView.current
    val selecting = selection.isSelecting
    val develop = remember { tileDevelopFor(uiState.isInitialLoad) }
    val firstScreen = rememberGridFirstScreen(gridState, sessionKey = "photos")
    val expandedKey = uiState.expandedDays[pageScope]
    val immersive = pageScope == LibraryScope.All && uiState.viewMode == AllPhotosViewMode.Immersive
    val showInvite = pageScope == LibraryScope.All && !immersive && inviteBanner != null
    val headerOffset = if (showInvite) 1 else 0
    val canExpand = pageScope == LibraryScope.OnThisDay
    // 展开、切换视图都算成员变化：新格子直接出现，不走排序那套位移动画。
    val reorder = rememberPhotoReorder(
        gridState,
        reviewSort,
        listOf(pageScope, uiState.unseenOnly, uiState.unfiledOnly, expandedKey, immersive, showInvite),
        sections,
    )
    var pendingScroll by remember { mutableStateOf<ScrollAfterExpand?>(null) }
    LaunchedEffect(expandedKey) {
        val pending = pendingScroll ?: return@LaunchedEffect
        pendingScroll = null
        if (pending.expandedKey != expandedKey) return@LaunchedEffect
        gridState.scrollToItem(pending.index, pending.offset)
    }
    val toggleExpanded = { dayKey: String ->
        val next = if (expandedKey == dayKey) null else dayKey
        val target = DayExpand.scrollAfterToggle(
            sections,
            expandedKey,
            next,
            gridState.firstVisibleItemIndex,
            gridState.firstVisibleItemScrollOffset,
        )
        if (target != null) pendingScroll = ScrollAfterExpand(next, target.first, target.second)
        onToggleDayExpanded(pageScope, dayKey)
    }
    val locale = currentLocale()
    val density = LocalDensity.current
    val stickPinY = if (pageScope == LibraryScope.All && !immersive) {
        {
            dayHeaderPinY(
                statusBarPx = with(density) { statusBar.toPx() },
                chromeHeightPx = with(density) { chromeHeight.toPx() },
                collapseOffsetPx = collapseOffsetPx(),
            ).toInt()
        }
    } else {
        null
    }
    val tapsSettled = rememberScrollSettled(gridState)
    val openPhoto = tapsSettled.whenSettled(onPhotoClick)
    // 和 photoGridGestures 挂在同一条修饰链上：手指的本地坐标加上这里的原点，才对得上格子的根坐标。
    val hitRects = remember { PhotoHitRects() }
    val stuck = if (canExpand) sections.firstOrNull { it.dayKey == expandedKey && it.overflow.isNotEmpty() } else null
    Box(Modifier.fillMaxSize()) {
        LazyVerticalGrid(
            columns = GridCells.Fixed(PHOTO_GRID_COLUMNS),
            state = gridState,
            modifier = Modifier
                .fillMaxSize()
                .gridScrollTapGuard()
                .onGloballyPositioned { coordinates ->
                    val origin = coordinates.positionInRoot()
                    hitRects.originX = origin.x
                    hitRects.originY = origin.y
                }
                .photoGridGestures(
                    state = gridState,
                    selecting = selecting,
                    onTap = { id -> if (selecting) actions.onToggle(id) else openPhoto(id) },
                    onLongPress = { id ->
                        val started = (selecting || tapsSettled()) && actions.onLongPress(id)
                        if (started) Haptics.longPress(view)
                        started
                    },
                    onDragStart = { id ->
                        val started = actions.onSwipeStart(id)
                        if (started) Haptics.hoverTick(view)
                        started
                    },
                    onDrag = { anchor, current ->
                        actions.onDrag(anchor, current)
                        Haptics.hoverTick(view)
                    },
                    onDragEnd = actions.onDragEnd,
                    hitRects = hitRects,
                    topEdgeInsetPx = { with(density) { topPadding.toPx() } },
                ),
            horizontalArrangement = Arrangement.spacedBy(Dimens.GridGap),
            contentPadding = PaddingValues(top = topPadding, bottom = dockListBottomPadding()),
        ) {
            if (showInvite) {
                val banner = checkNotNull(inviteBanner)
                item(
                    key = RANDOM_DAY_INVITE_KEY,
                    span = { GridItemSpan(maxLineSpan) },
                    contentType = "random_day_invite",
                ) {
                    RandomDayInviteCard(
                        banner = banner,
                        onOpen = { onInviteOpen(banner) },
                        onDismiss = onInviteDismiss,
                        interactive = !selecting,
                    )
                }
            }
            photoDaySections(
                sections = sections,
                right = { section -> DaySectionCount(section) },
                develop = develop,
                firstScreen = firstScreen,
                reorderAnchor = reorder.anchor,
                reorderPlace = reorder.place,
                onPhotoClick = openPhoto,
                selection = GridSelection(selection.selectedIds, selecting, actions.onToggleDay, actions.onToggle, actions.onLongPress),
                showChevron = false,
                sizeLabel = if (pageScope.layout == ScopeLayout.Flat) {
                    { photo ->
                        FileSizeFormatter.format(
                            photo.size ?: error("大文件没有 size：${photo.id}"),
                            locale,
                        )
                    }
                } else {
                    null
                },
                hitRects = hitRects,
                expandedDayKey = expandedKey,
                onToggleExpanded = if (canExpand) toggleExpanded else null,
                showHeaders = !immersive,
                stickGridState = if (stickPinY != null) gridState else null,
                stickPinY = stickPinY,
                dateScrub = dateScrubActive,
                headerOffset = headerOffset,
            )
        }
        if (pageScope == LibraryScope.All && !immersive) {
            StickyDayHeaders(
                sections = sections,
                gridState = gridState,
                statusBar = statusBar,
                chromeHeight = chromeHeight,
                collapseOffsetPx = collapseOffsetPx,
                selecting = selecting,
                selectedIds = selection.selectedIds,
                onToggleDay = actions.onToggleDay,
                onOpenPhoto = openPhoto,
                right = { DaySectionCount(it) },
            )
        }
        if (pageScope == LibraryScope.All) {
            DateScrubber(
                sections = sections,
                immersive = immersive,
                gridState = gridState,
                topPadding = topPadding,
                bottomPadding = dockListBottomPadding(),
                collapseOffsetPx = collapseOffsetPx,
                scrubActive = dateScrubActive ?: error("全部照片缺少日期滑块状态"),
                headerOffset = headerOffset,
            )
        }
        if (stuck != null) {
            val nextDayKey = sections.getOrNull(
                sections.indexOfFirst { it.dayKey == stuck.dayKey } + 1,
            )?.dayKey
            StuckDayHeader(
                section = stuck,
                gridState = gridState,
                statusBar = statusBar,
                chromeHeight = chromeHeight,
                collapseOffsetPx = collapseOffsetPx,
                nextDayKey = nextDayKey,
                right = {
                    if (selecting) {
                        val ids = stuck.selectableIds
                        val allPicked = ids.isNotEmpty() && ids.all { it in selection.selectedIds }
                        MonoWithBold(stringResource(if (allPicked) R.string.deselect_all else R.string.select_all), "")
                    } else {
                        DaySectionCount(stuck)
                    }
                },
                onEnter = if (selecting) {
                    { actions.onToggleDay(stuck.dayKey) }
                } else {
                    stuck.photos.firstOrNull()?.let { first -> { openPhoto(first.id) } }
                },
                onCollapse = { toggleExpanded(stuck.dayKey) },
            )
        }
    }
}

@Composable
private fun DaySectionCount(section: PhotoDaySection) {
    if (section.totalCount > 0 && section.seenCount >= section.totalCount) {
        MonoWithBold(null, stringResource(R.string.section_all_seen))
    } else {
        MonoWithBold(section.seenCount.toString(), stringResource(R.string.section_seen_of, section.totalCount))
    }
}

/** 展开键变了之后再滚。点的时候先记下来，列表还没换成新项时滚会落在旧下标上。 */
private data class ScrollAfterExpand(val expandedKey: String?, val index: Int, val offset: Int)

/** 骨架天标题（24×20 + 64×12）与呼吸格，三组 8 / 6 / 4 格，错开 200ms。 */
@Composable
private fun LoadingSkeleton(modifier: Modifier = Modifier) {
    val groups = listOf(
        listOf(0, 200, 400, 600, 800, 1000, 200, 400),
        listOf(0, 200, 400, 600, 800, 1000),
        listOf(300, 500, 700, 900),
    )
    Column(modifier) {
        groups.forEach { delays ->
            Row(
                Modifier.fillMaxWidth().height(Dimens.DayHeight).padding(start = Dimens.ScreenSide, end = Dimens.ScreenSide, top = Dimens.DayTop, bottom = Dimens.DayBottom),
                horizontalArrangement = Arrangement.spacedBy(Dimens.DayGap),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                SkeletonBlock(24.dp, 20.dp)
                SkeletonBlock(64.dp, 12.dp)
            }
            TileGrid(delays, columns = 4) { _, delay, m ->
                Box(m.aspectRatio(1f).skeletonFill(skeletonColor(delay)))
            }
        }
    }
}

/** 截图 / 大文件 / 聊天 / 那年今天本身 0 张：标题 + 切回全部。 */
@Composable
private fun SmartFilterEmpty(title: String, onShowAll: () -> Unit) {
    EmptyStateArea {
        Text(title, style = DarkroomText.EmptyH4, textAlign = TextAlign.Center)
        Text(
            stringResource(R.string.show_all_photos),
            style = DarkroomText.TextButton,
            modifier = Modifier.padding(top = 24.dp).plainClickable(onClick = onShowAll),
        )
    }
}

/** 范围里有照片，但叠上「只看没看过」之后一张不剩。 */
@Composable
private fun ScopeSeenEmpty(onShowSeen: () -> Unit) {
    EmptyStateArea {
        Text(stringResource(R.string.scope_seen_title), style = DarkroomText.EmptyH4, textAlign = TextAlign.Center)
        Text(
            stringResource(R.string.show_seen),
            style = DarkroomText.TextButton,
            modifier = Modifier.padding(top = 24.dp).plainClickable(onClick = onShowSeen),
        )
    }
}

@Composable
private fun MessageState(title: String, body: String = "") {
    EmptyStateArea(Modifier.padding(top = 0.dp)) {
        EmptyTitleAndBody(title, body)
    }
}

/** 「全部看过了」：晾绳 + 文案 + 收藏 N / 垃圾桶 N 张 / 待释放 X GB。按钮关掉「只看没看过」。 */
@Composable
private fun AllSeenContent(uiState: AllPhotosUiState, onTrashClick: () -> Unit, onShowSeen: () -> Unit) {
    val stats = uiState.allSeenStats
    val locale = currentLocale()
    EmptyStateArea {
        val painters = uiState.hangPhotos.map { rememberAsyncImagePainter(it.uri) }
        ClotheslineArt(painters, Modifier.padding(bottom = 24.dp))
        EmptyTitleAndBody(
            stringResource(R.string.all_seen_title),
            pluralStringResource(R.plurals.all_seen_body, uiState.totalCount, NumberFormatter.formatCount(uiState.totalCount, locale)),
        )
        val (size, unit) = FileSizeFormatter.parts(stats.trashBytes, locale)
        Row(Modifier.padding(bottom = 24.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            DoneStat(NumberFormatter.formatCount(stats.favoriteCount, locale), null, DarkroomColors.Amber, stringResource(R.string.stat_favorites))
            DoneStat(NumberFormatter.formatCount(stats.trashCount, locale), pluralStringResource(R.plurals.count_unit, stats.trashCount), DarkroomColors.FadeText, stringResource(R.string.stat_trash))
            DoneStat(size, unit, DarkroomColors.Paper, stringResource(R.string.stat_to_free))
        }
        if (stats.trashCount > 0) {
            GhostButton(stringResource(R.string.all_seen_view_trash), onClick = onTrashClick, mono = stringResource(R.string.all_seen_trash_mono, FileSizeFormatter.format(stats.trashBytes, locale)))
        }
        Text(
            stringResource(R.string.show_seen),
            style = DarkroomText.TextButton,
            modifier = Modifier.padding(top = 12.dp).plainClickable(onClick = onShowSeen),
        )
    }
}

@Composable
private fun DoneStat(value: String, unit: String?, color: androidx.compose.ui.graphics.Color, label: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            buildAnnotatedString {
                append(value)
                if (unit != null) {
                    withStyle(SpanStyle(fontSize = 12.sp, color = DarkroomColors.Dim)) { append(" $unit") }
                }
            },
            style = DarkroomText.DoneNum.copy(color = color),
        )
        Text(label, style = DarkroomText.DoneLabel, modifier = Modifier.paddingFromBaseline(top = 18.56.dp, bottom = 4.64.dp))
    }
}

/** pager 停稳后写回的范围。不进组合状态。 */
private class PagerScopeMirror(var scope: LibraryScope)

/** 隔远跳转时盖住刻度进度。只在 graphicsLayer 里读 [slide] 和 [enter]。 */
private class ScopeDialMotion {
    var on by mutableStateOf(false)
    val slide = Animatable(0f)
    val enter = Animatable(1f)
    var generation = 0
    var jump: Job? = null
    var target: Int? = null
}

/** 排序提示：减速淡入并上移 → 停留 → 淡出。只在绘制阶段读进度。 */
private class SortToastState {
    var text by mutableStateOf<String?>(null)
    val alpha = Animatable(0f)
    val rise = Animatable(1f)

    suspend fun show(message: String) = coroutineScope {
        text = message
        alpha.snapTo(0f)
        rise.snapTo(1f)
        launch { rise.animateTo(0f, tween(MotionDurations.SORT_TOAST_IN, easing = MotionEasings.Decelerate)) }
        alpha.animateTo(1f, tween(MotionDurations.SORT_TOAST_IN, easing = MotionEasings.Decelerate))
        delay(MotionDurations.SORT_TOAST_HOLD.toLong())
        alpha.animateTo(0f, tween(MotionDurations.SORT_TOAST_OUT, easing = LinearEasing))
        text = null
    }
}

@Composable
private fun SortToast(state: SortToastState) {
    val text = state.text ?: return
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val top = maxHeight * Dimens.TOAST_TOP_FRACTION
        val shape = RoundedCornerShape(Dimens.ToastHeight / 2)
        Text(
            text,
            style = DarkroomText.Toast,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .padding(top = top)
                .graphicsLayer {
                    alpha = state.alpha.value
                    translationY = Dimens.ToastRise.toPx() * state.rise.value
                }
                .height(Dimens.ToastHeight)
                .clip(shape)
                .background(DarkroomColors.ToastFill)
                .border(Dimens.Hairline, DarkroomColors.ToastRim, shape)
                .padding(horizontal = Dimens.ToastPaddingH),
        )
    }
}

@Composable
private fun PendingFilingBar(
    count: Int,
    committing: Boolean,
    visible: Boolean,
    onCommit: () -> Unit,
    onDiscard: () -> Unit,
    modifier: Modifier = Modifier,
) {
    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Standard)),
        exit = fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)),
        modifier = modifier,
    ) {
        val shape = RoundedCornerShape(24.dp)
        Row(
            Modifier
                .fillMaxWidth()
                .height(48.dp)
                .clip(shape)
                .background(DarkroomColors.UndoGlass)
                .border(Dimens.Hairline, DarkroomColors.MenuRim, shape)
                .padding(start = 14.dp, end = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                Modifier
                    .size(12.dp, 14.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(DarkroomColors.KraftHigh)
                    .border(0.6.dp, DarkroomColors.Rim2, RoundedCornerShape(2.dp)),
            )
            Text(
                text = stringResource(R.string.pending_filing_bar, count),
                style = DarkroomText.UndoTitle,
                maxLines = 1,
                modifier = Modifier.padding(start = 10.dp).weight(1f),
            )
            // 放弃只清队列、不动照片文件，用中性退影灰文字，不用删除红。热区占满整条高度。
            Box(
                Modifier
                    .fillMaxHeight()
                    .then(if (!committing) Modifier.plainClickable(onClick = onDiscard) else Modifier)
                    .padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(R.string.pending_filing_discard),
                    style = DarkroomText.UndoAct.copy(color = if (committing) DarkroomColors.Faint else DarkroomColors.FadeText),
                )
            }
            Box(
                Modifier
                    .height(36.dp)
                    .clip(RoundedCornerShape(18.dp))
                    .background(if (committing) DarkroomColors.Tray2 else DarkroomColors.Paper)
                    .then(if (!committing) Modifier.plainClickable(onClick = onCommit) else Modifier)
                    .padding(horizontal = 16.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(if (committing) R.string.pending_filing_applying else R.string.pending_filing_apply),
                    style = DarkroomText.UndoAct.copy(color = if (committing) DarkroomColors.Dim else DarkroomColors.Room),
                )
            }
        }
    }
}
