package com.winters.cleanphotos.feature.allphotos

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.receiveAsFlow
import com.winters.cleanphotos.domain.model.PhotoOperationFailureReason
import com.winters.cleanphotos.domain.usecase.ObservePendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.CommitPendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.DiscardPendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.PrepareAlbumMoveUseCase
import android.util.Log
import com.winters.cleanphotos.core.coroutines.UptimeClock
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.text.UiText
import com.winters.cleanphotos.R
import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.winters.cleanphotos.core.permission.PermissionChecker
import com.winters.cleanphotos.domain.model.PhotoFilterMode
import com.winters.cleanphotos.domain.model.PhotoFilterRules
import com.winters.cleanphotos.domain.model.PhotoSortOrder
import com.winters.cleanphotos.domain.model.ScopeLayout
import com.winters.cleanphotos.domain.repository.PhotoRepository
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PhotoOperationResult
import com.winters.cleanphotos.domain.model.RandomDayCandidate
import com.winters.cleanphotos.domain.model.RandomDayInviteBanner
import com.winters.cleanphotos.domain.rules.RandomDayRules
import com.winters.cleanphotos.domain.usecase.BatchFavoritePhotosUseCase
import com.winters.cleanphotos.domain.usecase.BatchMovePhotosToTrashUseCase
import com.winters.cleanphotos.domain.usecase.BuildPhotoSectionsUseCase
import com.winters.cleanphotos.domain.usecase.UndoBatchActionUseCase
import com.winters.cleanphotos.domain.usecase.FilterPhotosUseCase
import com.winters.cleanphotos.domain.usecase.ObserveAllPhotosUseCase
import com.winters.cleanphotos.domain.usecase.ObserveAllSeenStatsUseCase
import com.winters.cleanphotos.domain.usecase.ObserveRandomDayInviteSeenUseCase
import com.winters.cleanphotos.domain.usecase.ObserveSeenIdsUseCase
import com.winters.cleanphotos.domain.usecase.ResolveDayPlaceUseCase
import com.winters.cleanphotos.domain.usecase.SetRandomDayInviteSeenUseCase
import com.winters.cleanphotos.domain.usecase.SortPhotosUseCase
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.feature.compress.CompressOrigin
import com.winters.cleanphotos.feature.compress.VideoCompressController
import com.winters.cleanphotos.core.coroutines.DefaultDispatcher
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import java.time.LocalDate
import javax.inject.Inject

/**
 * 照片页。数据链：ObserveAllPhotos + ObserveSeenIds + ObserveAllSeenStats → 排序 → 范围 → 未看叠加 → BuildPhotoSections。
 * 「看过」状态只经由 UseCase 读取。范围和「只看没看过」都不持久化。
 */
@HiltViewModel
class AllPhotosViewModel @Inject constructor(
    application: Application,
    private val photoRepository: PhotoRepository,
    private val observeAllPhotosUseCase: ObserveAllPhotosUseCase,
    private val sortPhotosUseCase: SortPhotosUseCase,
    private val filterPhotosUseCase: FilterPhotosUseCase,
    private val buildPhotoSectionsUseCase: BuildPhotoSectionsUseCase,
    private val observeSeenIdsUseCase: ObserveSeenIdsUseCase,
    private val observeAllSeenStatsUseCase: ObserveAllSeenStatsUseCase,
    private val batchFavoritePhotosUseCase: BatchFavoritePhotosUseCase,
    private val batchMovePhotosToTrashUseCase: BatchMovePhotosToTrashUseCase,
    private val undoBatchActionUseCase: UndoBatchActionUseCase,
    private val observeRandomDayInviteSeenUseCase: ObserveRandomDayInviteSeenUseCase,
    private val setRandomDayInviteSeenUseCase: SetRandomDayInviteSeenUseCase,
    private val resolveDayPlaceUseCase: ResolveDayPlaceUseCase,
    private val videoCompressController: VideoCompressController,
    private val uptimeClock: UptimeClock,
    @DefaultDispatcher private val computeDispatcher: CoroutineDispatcher,
    private val observePendingFilings: ObservePendingFilingsUseCase,
    private val prepareAlbumMove: PrepareAlbumMoveUseCase,
    private val commitPendingFilings: CommitPendingFilingsUseCase,
    private val discardPendingFilings: DiscardPendingFilingsUseCase,
) : AndroidViewModel(application) {

    private val _selection = MutableStateFlow(PhotoSelectionState())
    val selection: StateFlow<PhotoSelectionState> = _selection.asStateFlow()

    /** 当前范围叠上「只看没看过」之后的完整列表（按显示顺序）。全选、批量操作、选中集合都用它。 */
    private var selectablePhotos: List<PhotoItem> = emptyList()
    private var selectableById: Map<Long, PhotoItem> = emptyMap()
    /** 屏幕上露出的格子，按显示顺序。拖选取这个区间。按天收起的照片不在里面，展开的那一天算进去。 */
    private var gridPhotos: List<PhotoItem> = emptyList()
    /** 那年今天展开的一天。「全部」不截断。不进 DataStore，进程死了就没了。 */
    private val expandedDay = LinkedHashMap<LibraryScope, String>()
    /** 长按开始拖选那一刻已选中的集合；拖选结果 = 它 ∪ 起点到当前格的区间。 */
    private var dragBase: Set<Long> = emptySet()
    /** 本次拖选的起点；长按没生效（处理中 / 不在列表）时为 null，拖动回调直接忽略。 */
    private var dragAnchor: Long? = null
    /** true = 拖选加选；false = 拖选减选（多选态下从已选照片横划起手）。 */
    private var dragSelectAdd: Boolean = true
    private var undoSeq = 0L

    /** 排序、范围、「只看没看过」、视图都不持久化，进入页面时为默认值。 */
    private val _sortOrder = MutableStateFlow(PhotoSortOrder.NewestFirst)
    private val _scope = MutableStateFlow(LibraryScope.All)
    private val _unseenOnly = MutableStateFlow(false)
    private val _unfiledOnly = MutableStateFlow(false)
    private val _pendingFilingEffects = Channel<PendingFilingEffect>(Channel.BUFFERED)
    val pendingFilingEffects = _pendingFilingEffects.receiveAsFlow()
    private var pendingFilingApproval: CompletableDeferred<Boolean>? = null
    private val _viewMode = MutableStateFlow(AllPhotosViewMode.DateGrouped)

    private val initialPermission = PermissionChecker.hasPhotoPermission(application)
    private var lastMediaLocationGranted = PermissionChecker.hasMediaLocationPermission(application)
    private val _uiState = MutableStateFlow(
        AllPhotosUiState(hasPermission = initialPermission, isLoading = initialPermission),
    )
    val uiState: StateFlow<AllPhotosUiState> = _uiState.asStateFlow()

    private val _randomDayInvite = MutableStateFlow<RandomDayInviteBanner?>(null)
    val randomDayInvite: StateFlow<RandomDayInviteBanner?> = _randomDayInvite.asStateFlow()

    private var lockedInviteDayKey: String? = null
    private var lockedInviteDayPhotos: List<PhotoItem> = emptyList()
    private var invitePlaceDayKey: String? = null
    private var invitePlaceJob: Job? = null

    init {
        observePhotos()
        observeRandomDayInvite()
        if (initialPermission) refreshPhotos()
    }

    private fun observePhotos() {
        viewModelScope.launch {
            combine(
                combine(
                    observeAllPhotosUseCase(),
                    _sortOrder,
                    _scope,
                    _unseenOnly,
                    observeSeenIdsUseCase(),
                ) { allPhotos, sortOrder, scope, unseenOnly, seenIds ->
                    PhotoFrame(allPhotos, sortOrder, scope, unseenOnly, seenIds)
                },
                observeAllSeenStatsUseCase(),
                _unfiledOnly,
                observePendingFilings(),
            ) { frame, stats, unfiledOnly, pendingFilings ->
                val pendingIds = pendingFilings.mapTo(HashSet()) { it.photoId }
                val allPhotos = frame.allPhotos
                val sortOrder = frame.sortOrder
                val scope = frame.scope
                val unseenOnly = frame.unseenOnly
                val seenIds = frame.seenIds
                // shortcut: 今天只在照片列表 / 看过状态变化时重算，跨过午夜不会自动刷新；要精确就加一个按日期变化的 Flow
                val today = LocalDate.now()
                // shortcut: 只算相邻页，跳远时目标页先显示骨架再出图
                val onThisDayCount = allPhotos.count { PhotoFilterRules.matches(it, PhotoFilterMode.OnThisDay, today) }
                val visibleScopes = visibleLibraryScopes(onThisDayCount > 0 || scope == LibraryScope.OnThisDay)
                // 相似邻页画分组卡片，不用网格：不在邻位上再分组一遍整库
                val wanted = neighborLibraryScopes(scope, visibleScopes).filter { it != LibraryScope.Similar || it == scope }
                val dateSorted = sortPhotosUseCase(allPhotos, sortOrder)
                val built = wanted.associateWith { neighbor ->
                    buildScope(neighbor, allPhotos, dateSorted, seenIds, unseenOnly, today, unfiledOnly, pendingIds)
                }
                val settled = built.getValue(scope)
                Listed(
                    built = built,
                    scope = scope,
                    page = settled.page,
                    state = AllPhotosUiState(
                        totalCount = allPhotos.size,
                        onThisDayCount = onThisDayCount,
                        scopeCount = settled.page.scopeCount,
                        visibleCount = settled.page.visibleCount,
                        visibleBytes = settled.page.visibleBytes,
                        sortOrder = sortOrder,
                        scope = scope,
                        unseenOnly = unseenOnly,
                        unfiledOnly = unfiledOnly,
                        pendingFilings = pendingFilings,
                        sections = settled.page.sections,
                        allSeenStats = stats,
                        hangPhotos = dateSorted.take(HANG_PHOTO_COUNT),
                        pages = built.mapValues { it.value.page },
                    ),
                    selectable = settled.visible,
                    selectableById = settled.visible.associateBy { it.id },
                )
            }
                // 排序 / 分组整个相册不在主线程：本页留在返回栈里时，清理页每次滑动都会让这里重算一遍
                .flowOn(computeDispatcher)
                .collect { listed ->
                    selectablePhotos = listed.selectable
                    selectableById = listed.selectableById
                    pruneExpanded(listed.built)
                    gridPhotos = DayExpand.gridPhotos(listed.page.sections, expandedDay[listed.scope])
                    // 列表变了（照片被移走、范围切换）：选中集合只保留还在完整列表里的；一张不剩即退出多选
                    if (listed.selectableById.isEmpty() && _selection.value.isDragSelecting) {
                        _selection.value = _selection.value.copy(isDragSelecting = false)
                    }
                    updateSelection(_selection.value.selectedIds)
                    val now = _uiState.value
                    _uiState.value = listed.state.copy(
                        isLoading = now.isLoading,
                        committingPendingFilings = now.committingPendingFilings,
                        pendingFilingMessage = now.pendingFilingMessage,
                        isInitialLoad = now.isInitialLoad,
                        hasPermission = now.hasPermission,
                        errorMessage = now.errorMessage,
                        expandedDays = expandedDay.toMap(),
                        viewMode = _viewMode.value,
                    )
                }
        }
    }

    fun onPermissionResult(granted: Boolean) {
        if (granted && !_uiState.value.hasPermission) {
            _uiState.value = _uiState.value.copy(hasPermission = true)
            refreshPhotos()
        }
    }

    /** 从系统设置开启媒体定位权限后，重试首页随机一天引导卡地名解析。 */
    fun onMediaLocationPermissionGranted() {
        lastMediaLocationGranted = true
        val banner = _randomDayInvite.value ?: return
        if (banner.place != null || lockedInviteDayPhotos.isEmpty()) return
        invitePlaceDayKey = null
        launchInvitePlaceLookup(banner.candidate.dayKey, lockedInviteDayPhotos)
    }

    /** 从系统设置回来时重新检查（拒绝且不再询问 → 去系统设置开启，或从设置补开了媒体定位）。 */
    fun recheckPermission() {
        onPermissionResult(PermissionChecker.hasPhotoPermission(getApplication()))
        val locationGranted = PermissionChecker.hasMediaLocationPermission(getApplication())
        if (!lastMediaLocationGranted && locationGranted) {
            onMediaLocationPermissionGranted()
        } else {
            lastMediaLocationGranted = locationGranted
        }
    }

    private fun buildScope(
        scope: LibraryScope,
        allPhotos: List<PhotoItem>,
        dateSorted: List<PhotoItem>,
        seenIds: Set<Long>,
        unseenOnly: Boolean,
        today: LocalDate,
        unfiledOnly: Boolean,
        pendingIds: Set<Long>,
    ): BuiltScope {
        val scoped = when (scope) {
            LibraryScope.Similar -> dateSorted
            LibraryScope.LargeFiles -> sortPhotosUseCase(
                allPhotos.filter { PhotoFilterRules.matches(it, PhotoFilterMode.LargeFiles, today) },
                PhotoSortOrder.LargestFirst,
            )
            else -> filterPhotosUseCase(dateSorted, scope.toFilterMode(), seenIds, unseenOnly = false, today)
        }
        val visible = if (scope == LibraryScope.Similar) scoped else
            filterPhotosUseCase.applyToggles(scoped, seenIds, unseenOnly, pendingIds, unfiledOnly)
        val layout = if (scope == LibraryScope.Similar) ScopeLayout.Day else scope.layout
        val sections = buildPhotoSectionsUseCase(
            visible,
            dayPool = scoped,
            seenIds = seenIds,
            layout = layout,
            capVisible = scope != LibraryScope.All,
        )
        return BuiltScope(
            page = ScopePage(
                sections = sections,
                scopeCount = scoped.size,
                visibleCount = visible.size,
                visibleBytes = visible.sumOf { it.size ?: 0L },
            ),
            visible = visible,
        )
    }

    fun onSortOrderChanged(order: PhotoSortOrder) {
        _sortOrder.value = order
    }

    fun onScopeChanged(scope: LibraryScope) {
        if (scope == LibraryScope.Similar) {
            dragBase = emptySet()
            dragAnchor = null
            _selection.value = _selection.value.copy(isDragSelecting = false)
            updateSelection(emptySet())
        }
        _scope.value = scope
    }

    fun onShowUnseenChanged(enabled: Boolean) {
        _unseenOnly.value = enabled
    }

    fun onShowUnfiledChanged(enabled: Boolean) {
        _unfiledOnly.value = enabled
    }

    fun onCommitPendingFilings() {
        val state = _uiState.value
        if (state.committingPendingFilings || state.pendingFilings.isEmpty()) return
        _uiState.value = state.copy(committingPendingFilings = true, pendingFilingMessage = null)
        viewModelScope.launch {
            try {
                val photos = (photoRepository.observeAllPhotos().first() + photoRepository.observeFavoritedPhotos().first())
                    .associateBy { it.id }
                val toMove = state.pendingFilings.mapNotNull { entry ->
                    photos[entry.photoId]?.takeUnless { it.relativePath.equals(entry.targetRelativePath, ignoreCase = true) }
                }
                if (authorizePendingFilings(toMove)) {
                    val failed = commitPendingFilings(state.pendingFilings)
                    if (failed > 0) {
                        _uiState.value = _uiState.value.copy(
                            pendingFilingMessage = UiText.Plural(R.plurals.sheet_filing_failed, failed),
                        )
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "批量写入相册失败", e)
                _uiState.value = _uiState.value.copy(pendingFilingMessage = UiText.Res(R.string.fail_generic))
            } finally {
                pendingFilingApproval = null
                _uiState.value = _uiState.value.copy(committingPendingFilings = false)
            }
        }
    }

    /** 放弃全部待写入。队列一清空，待写入条和「只看未归档」随 observePendingFilings 一起更新。 */
    fun onDiscardPendingFilings() {
        val state = _uiState.value
        if (state.committingPendingFilings || state.pendingFilings.isEmpty()) return
        _uiState.value = state.copy(pendingFilingMessage = null)
        viewModelScope.launch {
            try {
                discardPendingFilings()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "放弃待写入相册失败", e)
                _uiState.value = _uiState.value.copy(pendingFilingMessage = UiText.Res(R.string.fail_generic))
            }
        }
    }

    private suspend fun authorizePendingFilings(photos: List<PhotoItem>): Boolean {
        var remaining = photos
        while (remaining.isNotEmpty()) {
            val result = prepareAlbumMove(remaining)
            when (result) {
                PhotoOperationResult.Success -> return true
                is PhotoOperationResult.NeedSystemApproval -> {
                    if (!awaitPendingFilingApproval(PendingFilingEffect.LaunchSystemAction(result.request))) return false
                    remaining = result.request.remaining
                }
                is PhotoOperationResult.Failure -> {
                    check(result.reason == PhotoOperationFailureReason.WritePermissionRequired)
                    // Android 8–10 拿到存储写权限后即可直接移动。
                    return awaitPendingFilingApproval(PendingFilingEffect.RequestWritePermission)
                }
            }
        }
        return true
    }

    private suspend fun awaitPendingFilingApproval(effect: PendingFilingEffect): Boolean {
        val approval = CompletableDeferred<Boolean>()
        pendingFilingApproval = approval
        _pendingFilingEffects.send(effect)
        return approval.await()
    }

    fun onPendingFilingApprovalResult(approved: Boolean) {
        pendingFilingApproval?.complete(approved)
    }

    fun dismissPendingFilingMessage() {
        _uiState.value = _uiState.value.copy(pendingFilingMessage = null)
    }

    /** 「全部」的日期分组 / 沉浸。别的范围菜单里没有这项，状态先留着，回到全部再生效。 */
    fun onViewModeChanged(mode: AllPhotosViewMode) {
        if (_viewMode.value == mode) return
        _viewMode.value = mode
        _uiState.value = _uiState.value.copy(viewMode = mode)
    }

    /** 那年今天：展开或收起这一天。另一天开着就换成这一天。没有被挡住的照片时不动。「全部」不截断，调用直接返回。 */
    fun onToggleDayExpanded(scope: LibraryScope, dayKey: String) {
        if (scope != LibraryScope.OnThisDay) return
        val sections = _uiState.value.pages[scope]?.sections
            ?: if (scope == _scope.value) _uiState.value.sections else return
        val section = sections.find { it.dayKey == dayKey } ?: return
        if (section.overflow.isEmpty()) return
        if (expandedDay[scope] == dayKey) expandedDay.remove(scope) else expandedDay[scope] = dayKey
        _uiState.value = _uiState.value.copy(expandedDays = expandedDay.toMap())
        if (scope == _scope.value) {
            gridPhotos = DayExpand.gridPhotos(sections, expandedDay[scope])
        }
    }

    /** 离开照片页时收起那年今天，并把「全部」的视图放回日期分组。旋转不走这里，ViewModel 还在。 */
    fun onLeavePhotosPage() {
        clearExpandedDays()
        if (_viewMode.value != AllPhotosViewMode.DateGrouped) {
            _viewMode.value = AllPhotosViewMode.DateGrouped
            _uiState.value = _uiState.value.copy(viewMode = AllPhotosViewMode.DateGrouped)
        }
    }

    /** 离开照片页时收起。旋转不走这里，ViewModel 还在。 */
    fun clearExpandedDays() {
        if (expandedDay.isEmpty()) return
        expandedDay.clear()
        val scope = _scope.value
        val sections = _uiState.value.pages[scope]?.sections ?: _uiState.value.sections
        gridPhotos = DayExpand.gridPhotos(sections, null)
        _uiState.value = _uiState.value.copy(expandedDays = emptyMap())
    }

    /** 这一轮没算到的范围留着；算到了、但这一天没了或已经不超过 8 张，就清掉。 */
    private fun pruneExpanded(built: Map<LibraryScope, BuiltScope>) {
        val iterator = expandedDay.iterator()
        while (iterator.hasNext()) {
            val (scopeKey, dayKey) = iterator.next()
            val page = built[scopeKey]?.page ?: continue
            val section = page.sections.find { it.dayKey == dayKey }
            if (section == null || section.overflow.isEmpty()) iterator.remove()
        }
    }

    // ---------------------------------------------------------------- 多选

    /**
     * 长按某一格：进入多选并选中它（已在多选中则只是加选），同时作为拖选起点。
     * 相似范围不能多选。返回是否开始了拖选。
     */
    fun onLongPressPhoto(photoId: Long): Boolean {
        if (_scope.value == LibraryScope.Similar || gridPhotos.none { it.id == photoId } || _selection.value.isProcessing) {
            dragBase = emptySet()
            dragAnchor = null
            return false
        }
        dragBase = _selection.value.selectedIds
        dragAnchor = photoId
        dragSelectAdd = true
        updateSelection(dragBase + photoId)
        return true
    }

    /** 多选态下无需长按横向划选：起手未选则整段加选，起手已选则整段减选。 */
    fun onStartSwipeSelect(photoId: Long): Boolean {
        if (!_selection.value.isSelecting || _scope.value == LibraryScope.Similar || gridPhotos.none { it.id == photoId } || _selection.value.isProcessing) {
            dragBase = emptySet()
            dragAnchor = null
            return false
        }
        dragBase = _selection.value.selectedIds
        dragAnchor = photoId
        dragSelectAdd = photoId !in dragBase
        _selection.value = _selection.value.copy(isDragSelecting = true)
        updateSelection(applyDragSelectRange(dragBase, listOf(photoId), add = dragSelectAdd))
        return true
    }

    /** 拖动选中区间：选中 = 起手前已选 ∪/∖ 起点到当前格（按列表顺序）。 */
    fun onDragSelect(anchorId: Long, currentId: Long) {
        if (_scope.value == LibraryScope.Similar || anchorId != dragAnchor || _selection.value.isProcessing) return
        val from = gridPhotos.indexOfFirst { it.id == anchorId }
        val to = gridPhotos.indexOfFirst { it.id == currentId }
        if (from < 0 || to < 0) return
        val range = gridPhotos.subList(minOf(from, to), maxOf(from, to) + 1).map { it.id }
        updateSelection(applyDragSelectRange(dragBase, range, add = dragSelectAdd))
    }

    /** 拖选松手：若减选把集合清空且未滑回，松手后退出多选。 */
    fun onDragSelectEnd() {
        dragBase = emptySet()
        dragAnchor = null
        if (_selection.value.isDragSelecting) {
            _selection.value = _selection.value.copy(isDragSelecting = false)
        }
    }

    /** 多选中点一格：切换选中；取消到一张不剩退出多选。 */
    fun onToggleSelection(photoId: Long) {
        if (_selection.value.isDragSelecting) {
            _selection.value = _selection.value.copy(isDragSelecting = false)
        }
        val current = _selection.value.selectedIds
        updateSelection(if (photoId in current) current - photoId else current + photoId)
    }

    /** 组标题「全选」：这一组已全选 → 全部取消，否则补齐。按完整列表，不只是露出的格子。 */
    fun onToggleDay(dayKey: String) {
        val ids = _uiState.value.sections.firstOrNull { it.dayKey == dayKey }?.selectableIds ?: return
        if (ids.isEmpty()) return
        if (_selection.value.isDragSelecting) {
            _selection.value = _selection.value.copy(isDragSelecting = false)
        }
        val current = _selection.value.selectedIds
        updateSelection(if (current.containsAll(ids)) current - ids.toSet() else current + ids)
    }

    /** 返回键 / 顶栏 ✕。 */
    fun onExitSelection() {
        dragBase = emptySet()
        dragAnchor = null
        _selection.value = _selection.value.copy(isDragSelecting = false)
        updateSelection(emptySet())
    }

    fun onBatchFavorite() = runBatch { batchFavoritePhotosUseCase(it) }

    fun onBatchMoveToTrash() = runBatch { batchMovePhotosToTrashUseCase(it) }

    fun selectedVideosForCompress(): List<PhotoItem> {
        val selected = _selection.value.selectedIds
        if (selected.isEmpty()) return emptyList()
        return selectablePhotos.filter {
            it.id in selected && it.mediaType == com.winters.cleanphotos.domain.model.MediaType.Video && !it.isTrashed
        }
    }

    suspend fun inspectCompress(photos: List<PhotoItem>): List<CompressVideoPlan.Request> {
        return videoCompressController.inspect(photos).mapNotNull { it.request }
    }

    fun onConfirmBatchCompress(photos: List<PhotoItem>, preset: CompressVideoPlan.Preset) {
        if (photos.isEmpty()) return
        videoCompressController.enqueue(photos, preset, CompressOrigin.Batch)
        onExitSelection()
    }

    fun onUndoBatch() {
        val undo = _selection.value.undo ?: return
        if (uptimeClock.uptimeMillis() >= undo.deadlineUptimeMillis) {
            if (_selection.value.undo?.seq == undo.seq) _selection.value = _selection.value.copy(undo = null)
            return
        }
        _selection.value = _selection.value.copy(undo = null)
        viewModelScope.launch {
            // 写入失败（存储满等）不闪退：照片停在批量操作后的状态，日志记下原因
            val result = try {
                undoBatchActionUseCase(undo.action)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "撤回批量操作失败", e)
                return@launch
            }
            if (result !is PhotoOperationResult.Success) Log.e(TAG, "撤回批量操作失败：$result")
        }
    }

    fun onUndoExpired(seq: Long) {
        if (_selection.value.undo?.seq == seq) _selection.value = _selection.value.copy(undo = null)
    }

    private fun runBatch(block: suspend (List<PhotoItem>) -> Pair<com.winters.cleanphotos.domain.model.BatchAction, PhotoOperationResult>) {
        val state = _selection.value
        if (state.selectedIds.isEmpty() || state.isProcessing) return
        val selected = selectablePhotos.filter { it.id in state.selectedIds }
        _selection.value = state.copy(isProcessing = true)
        viewModelScope.launch {
            val outcome = try {
                block(selected)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "批量操作失败", e)
                null
            }
            if (outcome == null || outcome.second !is PhotoOperationResult.Success) {
                // 失败（存储满等）不闪退：保留多选和选中项，可以再试一次
                if (outcome != null) Log.e(TAG, "批量操作失败：${outcome.second}")
                _selection.value = _selection.value.copy(isProcessing = false)
                return@launch
            }
            val action = outcome.first
            // 动作完成后退出多选，并给出撤回胶囊
            _selection.value = PhotoSelectionState(
                undo = BatchUndo(
                    ++undoSeq,
                    action,
                    batchUndoTitle(action),
                    uptimeClock.uptimeMillis() + MotionDurations.UNDO_COUNTDOWN,
                ),
            )
        }
    }

    private fun updateSelection(ids: Set<Long>) {
        val kept = ids.filterTo(LinkedHashSet()) { it in selectableById }
        val current = _selection.value
        if (kept.isEmpty() && !current.isDragSelecting) {
            // 退出多选：拖选起点和起点集合一起作废，下次长按重新开始
            dragBase = emptySet()
            dragAnchor = null
        }
        val videoCount = kept.count { id ->
            val p = selectableById.getValue(id)
            p.mediaType == com.winters.cleanphotos.domain.model.MediaType.Video && !p.isTrashed
        }
        _selection.value = current.copy(
            selectedIds = kept,
            allSelectedFavorite = kept.isNotEmpty() && kept.all { selectableById.getValue(it).isFavorite },
            selectedVideoCount = videoCount,
            hasNonVideoSelected = kept.size > videoCount,
        )
    }

    private fun observeRandomDayInvite() {
        val gateFlow = _uiState
            .map { !it.hasPermission || it.isLoading }
            .distinctUntilChanged()
        viewModelScope.launch {
            combine(
                observeAllPhotosUseCase(),
                observeSeenIdsUseCase(),
                observeRandomDayInviteSeenUseCase(),
                gateFlow,
            ) { allPhotos, seenIds, seenInvite, blocked ->
                if (seenInvite || blocked) {
                    InviteSnapshot(blocked = true, totalCount = 0, photosById = emptyMap(), candidates = emptyList())
                } else {
                    val candidates = RandomDayRules.buildCandidates(allPhotos, seenIds)
                    InviteSnapshot(
                        blocked = false,
                        totalCount = allPhotos.size,
                        photosById = allPhotos.associateBy { it.id },
                        candidates = candidates,
                    )
                }
            }
                .flowOn(computeDispatcher)
                .collect { snap ->
                    if (snap.blocked || !RandomDayRules.shouldShowInvite(false, snap.candidates.size, snap.totalCount)) {
                        invitePlaceJob?.cancel()
                        invitePlaceJob = null
                        invitePlaceDayKey = null
                        lockedInviteDayKey = null
                        lockedInviteDayPhotos = emptyList()
                        _randomDayInvite.value = null
                        return@collect
                    }

                    val candidate = lockedInviteDayKey?.let { key -> snap.candidates.firstOrNull { it.dayKey == key } }
                        ?: RandomDayRules.pickNext(
                            candidates = snap.candidates,
                            excluding = emptySet(),
                            lastDayKey = null,
                            today = LocalDate.now(),
                        )
                    if (candidate == null) {
                        invitePlaceJob?.cancel()
                        invitePlaceJob = null
                        invitePlaceDayKey = null
                        lockedInviteDayKey = null
                        lockedInviteDayPhotos = emptyList()
                        _randomDayInvite.value = null
                        return@collect
                    }

                    lockedInviteDayKey = candidate.dayKey
                    val dayPhotos = candidate.orderedPhotoIds.mapNotNull { snap.photosById[it] }
                    lockedInviteDayPhotos = dayPhotos
                    val coverItems = candidate.coverPhotoIds.map { snap.photosById[it] }
                    val existing = _randomDayInvite.value?.takeIf { it.candidate.dayKey == candidate.dayKey }
                    val preservedPlace = existing?.place
                    _randomDayInvite.value = RandomDayInviteBanner(
                        candidate = candidate,
                        coverItems = coverItems,
                        place = preservedPlace,
                    )

                    if (preservedPlace == null && (invitePlaceDayKey != candidate.dayKey || invitePlaceJob?.isActive != true)) {
                        launchInvitePlaceLookup(candidate.dayKey, dayPhotos)
                    }
                }
        }
    }

    private fun launchInvitePlaceLookup(targetDayKey: String, dayPhotos: List<PhotoItem>) {
        invitePlaceJob?.cancel()
        invitePlaceDayKey = targetDayKey
        invitePlaceJob = viewModelScope.launch {
            val place = try {
                resolveDayPlaceUseCase(dayPhotos)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            } ?: return@launch
            val latest = _randomDayInvite.value ?: return@launch
            if (latest.candidate.dayKey == targetDayKey) {
                _randomDayInvite.value = latest.copy(place = place)
            }
        }
    }

    /** 永久关闭「全部 · 日期分组」顶部随机一天引导卡（点 ×、点卡片或点顶栏骰子）。 */
    fun onDismissRandomDayInvite() {
        invitePlaceJob?.cancel()
        invitePlaceJob = null
        invitePlaceDayKey = null
        lockedInviteDayKey = null
        lockedInviteDayPhotos = emptyList()
        _randomDayInvite.value = null
        viewModelScope.launch {
            try {
                setRandomDayInviteSeenUseCase()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "保存随机一天引导已读状态失败", e)
            }
        }
    }

    private fun refreshPhotos() {
        viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isLoading = true, hasPermission = true, errorMessage = null)
            try {
                photoRepository.refreshPhotos()
                _uiState.value = _uiState.value.copy(isLoading = false)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "读取图库失败", e)
                _uiState.value = _uiState.value.copy(isLoading = false, errorMessage = UiText.Res(R.string.error_load_photos))
            } finally {
                _uiState.value = _uiState.value.copy(isInitialLoad = false)
            }
        }
    }

    private companion object {
        const val TAG = "AllPhotosViewModel"
        const val HANG_PHOTO_COUNT = 3
    }
}

private data class PhotoFrame(
    val allPhotos: List<PhotoItem>,
    val sortOrder: PhotoSortOrder,
    val scope: LibraryScope,
    val unseenOnly: Boolean,
    val seenIds: Set<Long>,
)

private data class BuiltScope(
    val page: ScopePage,
    val visible: List<PhotoItem>,
)

private data class Listed(
    val built: Map<LibraryScope, BuiltScope>,
    val scope: LibraryScope,
    val page: ScopePage,
    val state: AllPhotosUiState,
    val selectable: List<PhotoItem>,
    val selectableById: Map<Long, PhotoItem>,
)

private data class InviteSnapshot(
    val blocked: Boolean,
    val totalCount: Int,
    val photosById: Map<Long, PhotoItem>,
    val candidates: List<RandomDayCandidate>,
)
