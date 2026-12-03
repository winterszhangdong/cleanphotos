package com.winters.cleanphotos.feature.review

import com.winters.cleanphotos.core.text.UiText
import com.winters.cleanphotos.R
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.winters.cleanphotos.core.coroutines.DefaultDispatcher
import com.winters.cleanphotos.core.coroutines.UptimeClock
import com.winters.cleanphotos.core.util.DayDisplay
import com.winters.cleanphotos.domain.model.AlbumRules
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.FilingRecord
import com.winters.cleanphotos.domain.model.PhotoAlbum
import com.winters.cleanphotos.domain.model.ReviewDockRules
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import com.winters.cleanphotos.domain.usecase.BuildAlbumsUseCase
import com.winters.cleanphotos.domain.usecase.ObserveFilingLogUseCase
import com.winters.cleanphotos.domain.usecase.ObservePendingFilingsUseCase
import com.winters.cleanphotos.domain.usecase.QueueFilingUseCase
import com.winters.cleanphotos.domain.model.PhotoAction
import com.winters.cleanphotos.domain.model.PhotoActionType
import com.winters.cleanphotos.domain.model.PhotoFilterMode
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PhotoOperationFailureReason
import com.winters.cleanphotos.domain.model.PlaybackTarget
import com.winters.cleanphotos.domain.model.PhotoOperationResult
import com.winters.cleanphotos.domain.model.PhotoSortOrder
import com.winters.cleanphotos.domain.model.RandomDayContext
import com.winters.cleanphotos.domain.model.ReviewEffect
import com.winters.cleanphotos.domain.model.ReviewLedger
import com.winters.cleanphotos.domain.model.ReviewOutcome
import com.winters.cleanphotos.domain.model.ReviewPage
import com.winters.cleanphotos.domain.model.ReviewScope
import com.winters.cleanphotos.domain.model.SwipeSideEffects
import com.winters.cleanphotos.domain.usecase.BuildDaySummaryUseCase
import com.winters.cleanphotos.domain.usecase.BuildReviewPagesUseCase
import com.winters.cleanphotos.domain.usecase.BuildSessionDayProgressUseCase
import com.winters.cleanphotos.domain.usecase.FavoritePhotoUseCase
import com.winters.cleanphotos.domain.usecase.LocateMotionPhotoVideoUseCase
import com.winters.cleanphotos.domain.usecase.LibraryDayState
import com.winters.cleanphotos.domain.usecase.MarkPhotoSeenUseCase
import com.winters.cleanphotos.domain.usecase.MovePhotoToTrashUseCase
import com.winters.cleanphotos.domain.usecase.ObserveLibraryDayStateUseCase
import com.winters.cleanphotos.domain.usecase.ObserveTutorialStateUseCase
import com.winters.cleanphotos.domain.usecase.RemoveFavoritePhotoUseCase
import com.winters.cleanphotos.domain.usecase.SetTutorialSeenUseCase
import com.winters.cleanphotos.domain.usecase.StartReviewSessionUseCase
import com.winters.cleanphotos.domain.usecase.UndoPhotoActionUseCase
import com.winters.cleanphotos.feature.compress.CompressAdoptionEvent
import com.winters.cleanphotos.feature.compress.CompressOrigin
import com.winters.cleanphotos.feature.compress.CompressQueueStatus
import com.winters.cleanphotos.feature.compress.VideoCompressController
import dagger.hilt.android.lifecycle.HiltViewModel
import android.util.Log
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import java.time.LocalDate
import javax.inject.Inject

/**
 * 清理页 ViewModel（interaction.md「快速连续滑动」）。
 *
 * - 不用全局处理锁：每次上下滑在调用的瞬间就更新会话（照片移出序列、记账、切到下一页），
 *   并把对应的 UseCase 调用排进串行队列；UI 不等结果，立刻可以接着滑。
 * - 同一张照片只处理一次（photoId 去重）。
 * - 操作失败：照片按会话顺序插回原位并提示，队列里后面的操作照常执行。
 * - 小结插页由 [BuildReviewPagesUseCase] 预判放进序列，UI 拖动时就能看到。
 */
@HiltViewModel
class ReviewViewModel @Inject constructor(
    private val startReviewSessionUseCase: StartReviewSessionUseCase,
    private val favoritePhotoUseCase: FavoritePhotoUseCase,
    private val removeFavoritePhotoUseCase: RemoveFavoritePhotoUseCase,
    private val movePhotoToTrashUseCase: MovePhotoToTrashUseCase,
    private val undoPhotoActionUseCase: UndoPhotoActionUseCase,
    private val observeTutorialStateUseCase: ObserveTutorialStateUseCase,
    private val setTutorialSeenUseCase: SetTutorialSeenUseCase,
    private val markPhotoSeenUseCase: MarkPhotoSeenUseCase,
    private val buildReviewPagesUseCase: BuildReviewPagesUseCase,
    private val buildSessionDayProgressUseCase: BuildSessionDayProgressUseCase,
    private val buildDaySummaryUseCase: BuildDaySummaryUseCase,
    private val observeLibraryDayStateUseCase: ObserveLibraryDayStateUseCase,
    private val locateMotionPhotoVideoUseCase: LocateMotionPhotoVideoUseCase,
    private val operationQueue: ReviewOperationQueue,
    private val videoCompressController: VideoCompressController,
    private val uptimeClock: UptimeClock,
    @DefaultDispatcher computeDispatcher: CoroutineDispatcher,
    private val savedStateHandle: SavedStateHandle,
    private val queueFiling: QueueFilingUseCase,
    observePendingFilings: ObservePendingFilingsUseCase,
    observeFilingLog: ObserveFilingLogUseCase,
    buildAlbums: BuildAlbumsUseCase,
) : ViewModel() {

    /** 会话核心状态，所有修改都在主线程同步完成。 */
    private data class Core(
        val loading: Boolean = true,
        val scope: ReviewScope = ReviewScope.AllPhotos,
        val ledger: ReviewLedger? = null,
        val removed: Set<Long> = emptySet(),
        val currentKey: String? = null,
        val activeSummaryDay: String? = null,
        val undo: UndoInfo? = null,
        val error: UiText? = null,
        val tutorialDismissed: Boolean = false,
        /** 会话没能建立（照片表加载失败 / 起点照片已不存在）：页面提示后返回入口。 */
        val loadFailed: Boolean = false,
        /** 每张照片当前乐观状态属于哪一次操作。过期失败不能拿它去回滚后来的动作。 */
        val photoVersion: Map<Long, Long> = emptyMap(),
        /** 已接纳、还没跑完的写入。最后一张在这些写完之前不能当成会话结束。 */
        val pendingOps: Int = 0,
        /** 只在这次写入失败、并且照片被还回有效页时递增。舞台靠它认出恢复，不靠旧的 currentKey。 */
        val restoreEpoch: Long = 0,
        /** 「随机一天」单日会话上下文。 */
        val randomDay: RandomDayContext? = null,
        val defaultDropTarget: ReviewDropTarget = ReviewDropTarget.Favorite,
        val recentAlbums: List<PhotoAlbum> = emptyList(),
        val newAlbums: List<PhotoAlbum> = emptyList(),
    )

    private val core = MutableStateFlow(Core())

    private val _effects = Channel<ReviewEffect>(Channel.BUFFERED)
    val effects = _effects.receiveAsFlow()

    private var pendingApproval: CompletableDeferred<Boolean>? = null
    private var undoSeq = 0L
    private var nextVersion = 1L
    /** 串行队列里记下每次操作是否真的写成了。撤回要看原动作，不能无条件做逆操作。 */
    private val settledAct = HashMap<Long, Boolean>()
    private var alive = true
    private var initialized = false
    private var randomDaySessionId = -1L

    /** 上一次发出的界面状态，只在下面的 combine 里读写（单协程顺序执行）。 */
    private var lastUi: ReviewUiState? = null

    /** 当前页的播放目标。识别在 IO，不放进 buildUiState（那条在计算线程上）。 */
    private val playbackTarget = MutableStateFlow<PlaybackTarget?>(null)
    private val playbackMuted = MutableStateFlow(true)
    private val compressUi = MutableStateFlow(ReviewCompressUi())
    private var playbackJob: Job? = null
    private var prefetchJob: Job? = null

    private val libraryState = observeLibraryDayStateUseCase()
        .onStart { emit(EMPTY_LIBRARY) }.catch { emit(EMPTY_LIBRARY) }
        .flowOn(computeDispatcher)
        .stateIn(viewModelScope, SharingStarted.Eagerly, EMPTY_LIBRARY)

    private data class DockLibrary(
        val albums: List<PhotoAlbum>,
        val log: List<FilingRecord>,
        val dayPaths: Map<String, Set<String>>,
    )

    private val dockLibrary = combine(
        libraryState.map { state -> state.libraryPhotos.filterNot { it.id in state.trashedIds } }.distinctUntilChanged(),
        observeFilingLog(),
        observePendingFilings().map { entries ->
            entries.distinctBy { it.targetRelativePath }.map {
                PhotoAlbum(it.targetRelativePath, it.targetAlbumName, 0, emptyList())
            }
        }.distinctUntilChanged(),
    ) { photos, log, stagedAlbums ->
        val albums = buildAlbums(photos, log)
        val dayPaths = HashMap<String, MutableSet<String>>()
        for (photo in photos) {
            val path = photo.relativePath ?: continue
            if (AlbumRules.isAlbumPath(path)) dayPaths.getOrPut(photo.dateGroup, ::HashSet).add(path)
        }
        DockLibrary((albums + stagedAlbums).distinctBy { it.relativePath }, log, dayPaths)
    }.onStart { emit(DockLibrary(emptyList(), emptyList(), emptyMap())) }

    val uiState: StateFlow<ReviewUiState> = combine(
        combine(
            core,
            libraryState,
            dockLibrary,
            observeTutorialStateUseCase().onStart { emit(true) }.catch { emit(true) },
        ) { c, library, dock, tutorialSeen ->
            reuseUnchanged(buildUiState(c, library, dock, tutorialSeen))
        }
            // 序列、进度、小结和上游的全库 combine 都不在主线程算：一次滑动会连锁触发好几轮，正好压在离场动画里。
            // UI 不等这里——上下滑 / 翻页由 act() 同步返回的 key 在同一帧切换
            .flowOn(computeDispatcher),
        playbackTarget,
        playbackMuted,
        compressUi,
    ) { base, target, muted, compress ->
        base.copy(playback = target, playbackMuted = muted, compress = compress)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, ReviewUiState())

    init {
        // 记住正在看的照片：进程被回收后回到清理页从这张接着看，而不是回到入口那张（小结页不覆盖）
        viewModelScope.launch {
            core.map { photoIdOf(it.currentKey) }.distinctUntilChanged().collect { id ->
                if (id != null) savedStateHandle[KEY_CURRENT_PHOTO] = id
                videoCompressController.setReviewFocusedPhoto(id)
            }
        }
        viewModelScope.launch {
            core.map { it.currentKey }.distinctUntilChanged().collect { resolvePlayback(it) }
        }
        viewModelScope.launch {
            var seenAdoption = videoCompressController.state.value.lastAdoption?.generation ?: 0L
            videoCompressController.state.collect { incoming ->
                compressUi.value = ReviewCompressUi(
                    activeSourceId = incoming.activeSourceId,
                    queuedIds = incoming.entries
                        .filter { it.status is CompressQueueStatus.Pending || it.status is CompressQueueStatus.Running }
                        .mapTo(HashSet()) { it.photo.id },
                    running = incoming.isRunning,
                    progressPercent = incoming.currentPercent,
                )
                val adoption = incoming.lastAdoption ?: return@collect
                if (adoption.generation == seenAdoption) return@collect
                seenAdoption = adoption.generation
                adoptCompressed(adoption)
            }
        }
    }

    override fun onCleared() {
        // 系统授权还在等用户时，页面已经没了。结束等待，后面已经接纳的写入才能继续，队列不会停在这次授权上。
        alive = false
        videoCompressController.setReviewFocusedPhoto(null)
        pendingApproval?.complete(false)
        pendingApproval = null
        super.onCleared()
    }

    /** 这次进入清理页记住静音，不写 DataStore。 */
    fun onPlaybackMuted(muted: Boolean) {
        playbackMuted.value = muted
    }

    private fun resolvePlayback(key: String?) {
        playbackJob?.cancel()
        val photo = photoOf(key)
        if (photo == null) {
            playbackTarget.value = null
            return
        }
        if (photo.mediaType == MediaType.Video) {
            playbackTarget.value = PlaybackTarget.Video(photo.uri)
            prefetchNext(photo.id)
            return
        }
        playbackTarget.value = null
        playbackJob = viewModelScope.launch {
            val target = locateOrNull(photo)
            if (core.value.currentKey == key) playbackTarget.value = target
        }
        prefetchNext(photo.id)
    }

    /** 下一张如果是图片，提前识别。失败只记日志，不发布到界面。 */
    private fun prefetchNext(photoId: Long) {
        val next = (neighborsOf(core.value, photoId)?.next as? ReviewPage.Photo)?.photo ?: return
        if (next.mediaType != MediaType.Image) return
        prefetchJob?.cancel()
        prefetchJob = viewModelScope.launch {
            locateOrNull(next)
        }
    }

    private suspend fun locateOrNull(photo: PhotoItem): PlaybackTarget? = try {
        locateMotionPhotoVideoUseCase.playbackTarget(photo)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Log.w(TAG, "动态照片识别失败 id=${photo.id}", e)
        null
    }

    private fun photoOf(key: String?): PhotoItem? {
        val id = photoIdOf(key) ?: return null
        val ledger = core.value.ledger ?: return null
        val index = ledger.indexOrNull(id) ?: return null
        return ledger.orderedPhotos[index]
    }

    /** 携带入口页的排序、过滤和 scope。旋转屏幕时 ViewModel 存活，不重复初始化。 */
    fun initialize(photoId: Long, sortOrder: String, filterMode: String, scope: String, unseenOnly: Boolean = false,
        unfiledOnly: Boolean = savedStateHandle.get<Boolean>("unfiledOnly") ?: false,
    ) {
        if (initialized) return
        initialized = true
        val reviewScope = ReviewScope.valueOf(scope)
        core.update { it.copy(scope = reviewScope, defaultDropTarget = ReviewDockRules.firstTarget(reviewScope)) }
        viewModelScope.launch {
            try {
                // 进程重建：从上次正在看的照片开始；它已被处理 / 不在列表里时由 UseCase 就近选一张
                val startId = savedStateHandle.get<Long>(KEY_CURRENT_PHOTO) ?: photoId
                val order = PhotoSortOrder.valueOf(sortOrder)
                val session = startReviewSessionUseCase(
                    startId,
                    order,
                    PhotoFilterMode.valueOf(filterMode),
                    reviewScope,
                    unseenOnly,
                    unfiledOnly,
                )
                val start = session.photos[session.currentIndex]
                core.update {
                    it.copy(
                        loading = false,
                        ledger = ReviewLedger(session.photos, sortOrder = order),
                        currentKey = ReviewPage.keyOf(start.id),
                    )
                }
                runCatchingNonCancel { markPhotoSeenUseCase(start.id) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "清理会话启动失败", e)
                core.update { it.copy(loading = false, loadFailed = true, error = UiText.Res(R.string.error_load_photos)) }
            }
        }
    }

    /**
     * 以「随机一天」单日正序全量队列初始化（或换天重置）清理会话。
     * 同一 [sessionId] 旋转屏幕不重复重置；换天时传入新 [sessionId]。
     */
    fun initializeRandomDay(sessionId: Long, photos: List<PhotoItem>, context: RandomDayContext) {
        if (randomDaySessionId == sessionId) return
        randomDaySessionId = sessionId
        initialized = true
        require(photos.isNotEmpty()) { "随机一天队列不能为空：${context.dayKey}" }
        playbackJob?.cancel()
        prefetchJob?.cancel()
        playbackTarget.value = null
        settledAct.clear()
        lastUi = null
        savedStateHandle.remove<Long>(KEY_CURRENT_PHOTO)
        val start = photos.first()
        core.value = Core(
            loading = false,
            scope = ReviewScope.AllPhotos,
            ledger = ReviewLedger(
                orderedPhotos = photos,
                sortOrder = PhotoSortOrder.OldestFirst,
                minSummaryPhotos = 1,
            ),
            currentKey = ReviewPage.keyOf(start.id),
            randomDay = context,
        )
        viewModelScope.launch { runCatchingNonCancel { markPhotoSeenUseCase(start.id) } }
    }

    /** 上滑移入垃圾桶，返回切到的页 key。 */
    fun onSwipeUp(photoId: Long): String? = act(photoId, PhotoActionType.MoveToTrash)

    /** 直下滑收入默认袋。横移选袋时由 UI 传入明确目标；「更多」由 UI 打开面板。 */
    fun onSwipeDown(photoId: Long): String? = dropPhoto(photoId, core.value.defaultDropTarget)

    fun dropPhoto(photoId: Long, target: ReviewDropTarget): String? = when (target) {
        ReviewDropTarget.Favorite -> act(photoId, PhotoActionType.Favorite)
        ReviewDropTarget.Unfavorite -> act(photoId, PhotoActionType.Unfavorite)
        is ReviewDropTarget.Album -> act(photoId, PhotoActionType.FileToAlbum, target.album)
        ReviewDropTarget.More -> error("更多不是归档目标")
    }

    fun fileCurrentToAlbum(album: PhotoAlbum): String? =
        photoIdOf(core.value.currentKey)?.let { dropPhoto(it, ReviewDropTarget.Album(album)) }

    fun selectDefaultTarget(target: ReviewDropTarget) = core.update {
        require(target == ReviewDockRules.firstTarget(it.scope) || target is ReviewDropTarget.Album)
        it.copy(defaultDropTarget = target)
    }

    /** 实际文件夹等到首页写入时由 MediaStore 创建。 */
    fun createAlbum(name: String, fileCurrent: Boolean = false): String? {
        require(AlbumRules.isValidName(name))
        val album = AlbumRules.existingFor(name, uiState.value.allAlbums + core.value.newAlbums)
            ?: PhotoAlbum(AlbumRules.pathFor(name), name.trim(), 0, emptyList()).also { fresh ->
                core.update { it.copy(newAlbums = it.newAlbums + fresh) }
            }
        selectDefaultTarget(ReviewDropTarget.Album(album))
        return if (fileCurrent) fileCurrentToAlbum(album) else null
    }

    /** 左右翻页落定（或点小结「下一天」）。 */
    fun onPageSettled(key: String) {
        val c = core.value
        val ledger = c.ledger ?: return
        if (key == c.currentKey) return
        // 清理页按旧序列翻到了刚滑走的照片（新序列还没到）：不认它当当前页，界面随后回到 ViewModel 的当前页
        if (photoIdOf(key)?.let { it in c.removed } == true) return
        var newLedger = ledger
        photoIdOf(c.currentKey)?.let { prev -> if (prev !in c.removed) newLedger = newLedger.markViewed(prev) }
        val summaryDay = summaryDayOf(key)
        if (summaryDay != null) newLedger = newLedger.markSummarized(summaryDay)
        core.value = c.copy(ledger = newLedger, currentKey = key, activeSummaryDay = summaryDay)
        photoIdOf(key)?.let { id -> viewModelScope.launch { runCatchingNonCancel { markPhotoSeenUseCase(id) } } }
        dismissTutorial()
    }

    /**
     * 撤回胶囊上的那一次：照片插回原位并切回它。返回切到的页 key。
     * [seq] 对不上当前操作（界面还显示上一张）时不执行。过了截止时间的不再执行。
     */
    fun onUndo(seq: Long): String? {
        val c = core.value
        val ledger = c.ledger ?: return null
        val undo = c.undo ?: return null
        if (undo.seq != seq) return null
        if (uptimeClock.uptimeMillis() >= undo.deadlineUptimeMillis) {
            core.update { if (it.undo?.version == undo.version) it.copy(undo = null) else it }
            return null
        }
        val photo = undo.photo
        if (undo.keepPage) {
            val actVersion = undo.version
            core.value = c.copy(undo = null)
            enqueue {
                if (settledAct[actVersion] != true) return@enqueue
                val result = safeOperation { undoPhotoActionUseCase(PhotoAction(photo, undo.type, 0, System.currentTimeMillis())) }
                if (!awaitSuccess(result)) {
                    core.update { it.copy(error = UiText.Res(R.string.error_undo)) }
                }
            }
            return c.currentKey
        }
        if (photo.id !in c.removed) return null
        val previousOutcome = ledger.outcomes[photo.id]
        var newLedger = ledger.undoOutcome(photo.id)
        if (c.activeSummaryDay == photo.dateGroup) {
            newLedger = newLedger.copy(summarizedDays = newLedger.summarizedDays - photo.dateGroup)
        }
        val key = ReviewPage.keyOf(photo.id)
        val actVersion = undo.version
        val undoVersion = nextVersion++
        core.value = c.copy(
            ledger = newLedger, removed = c.removed - photo.id, currentKey = key,
            activeSummaryDay = null, undo = null,
            photoVersion = c.photoVersion + (photo.id to undoVersion),
        )
        enqueue {
            // 原动作还在这条队列前面。它失败时会话里的乐观撤回就是终态，不能再做一次逆写入。
            if (settledAct[actVersion] != true) return@enqueue
            val result = safeOperation { undoPhotoActionUseCase(PhotoAction(photo, undo.type, 0, System.currentTimeMillis())) }
            if (!awaitSuccess(result)) {
                core.update { s ->
                    if (s.photoVersion[photo.id] != undoVersion) return@update s
                    val l = s.ledger ?: return@update s
                    s.copy(
                        ledger = previousOutcome?.let { l.recordOutcome(photo.id, it) } ?: l,
                        removed = s.removed + photo.id,
                        currentKey = if (s.currentKey == key) nextKeyAfterRemoval(s, photo.id) else s.currentKey,
                        error = UiText.Res(R.string.error_undo),
                    )
                }
            }
        }
        return key
    }

    /** 撤回条到时。 */
    fun onUndoExpired(seq: Long) {
        core.update { if (it.undo?.seq == seq) it.copy(undo = null) else it }
    }

    fun onSystemMediaActionResult(authorized: Boolean) {
        pendingApproval?.complete(authorized)
        pendingApproval = null
    }

    fun dismissError() = core.update { it.copy(error = null) }

    suspend fun inspectCompress(photo: PhotoItem): List<CompressVideoPlan.Request> {
        return videoCompressController.inspect(listOf(photo)).mapNotNull { it.request }
    }

    fun enqueueCompress(photo: PhotoItem, preset: CompressVideoPlan.Preset) {
        if (photo.mediaType != MediaType.Video || photo.isTrashed) return
        videoCompressController.enqueue(listOf(photo), preset, CompressOrigin.Review)
    }

    fun openCompressDrawer() {
        videoCompressController.openDrawer()
    }

    /** 点「知道了」或完成任意一次滑动后永久关闭教学。 */
    fun dismissTutorial() {
        if (core.value.tutorialDismissed) return
        core.update { it.copy(tutorialDismissed = true) }
        viewModelScope.launch { runCatchingNonCancel { setTutorialSeenUseCase() } }
    }

    // —— 内部 ——

    private fun act(photoId: Long, type: PhotoActionType, album: PhotoAlbum? = null): String? {
        val c = core.value
        val ledger = c.ledger ?: return null
        if (photoId in c.removed) return null
        if (videoCompressController.state.value.activeSourceId == photoId) return null
        // 只取相邻两页，不在主线程重建整条序列（几千张时每次滑动都是 O(n) + 小结判断）
        val neighbors = neighborsOf(c, photoId) ?: return null
        val photo = ledger.photo(photoId)
        val next = neighbors.next ?: neighbors.previous
        var newLedger = ledger.recordOutcome(photoId, outcomeOf(type))
        val summaryDay = (next as? ReviewPage.Summary)?.dayKey
        if (summaryDay != null) newLedger = newLedger.markSummarized(summaryDay)
        val version = nextVersion++
        val undo = UndoInfo(
            ++undoSeq, photo, type, undoTitle(type, album), undoSubtitle(ledger, photo, type),
            version, uptimeClock.uptimeMillis() + REVIEW_UNDO_DURATION_MS,
        )
        val nextDefaultTarget = when (type) {
            PhotoActionType.FileToAlbum -> ReviewDropTarget.Album(requireNotNull(album))
            PhotoActionType.Favorite -> ReviewDropTarget.Favorite
            PhotoActionType.Unfavorite -> ReviewDropTarget.Unfavorite
            PhotoActionType.MoveToTrash -> c.defaultDropTarget
        }
        core.value = c.copy(
            ledger = newLedger, removed = c.removed + photoId, currentKey = next?.key,
            activeSummaryDay = summaryDay, undo = undo,
            photoVersion = c.photoVersion + (photoId to version),
            defaultDropTarget = nextDefaultTarget,
            recentAlbums = if (album == null) c.recentAlbums else
                (listOf(album) + c.recentAlbums.filterNot { it.relativePath == album.relativePath }).take(3),
        )
        val nextPhotoId = (next as? ReviewPage.Photo)?.photo?.id
        dismissTutorial()
        enqueue {
            // 操作 + 下一张看过 + 滑动计数在仓库里合成一次 DataStore 写入（一次滑动只重写一次文件）
            val effects = SwipeSideEffects(markSeenId = nextPhotoId, countSwipe = true)
            val result = safeOperation {
                when (type) {
                    PhotoActionType.Favorite -> favoritePhotoUseCase(photo, effects)
                    PhotoActionType.Unfavorite -> removeFavoritePhotoUseCase(photo, effects)
                    PhotoActionType.FileToAlbum -> queueFiling(photo, requireNotNull(album), c.scope == ReviewScope.Favorites, effects)
                    PhotoActionType.MoveToTrash -> movePhotoToTrashUseCase(photo, effects)
                }
            }
            val ok = awaitSuccess(result)
            settledAct[version] = ok
            if (!ok) {
                // 操作没写成，附带写入也没落盘：下一张照样记为看过（它已经显示出来了），计数不加
                nextPhotoId?.let { id -> runCatchingNonCancel { markPhotoSeenUseCase(id) } }
                // 只收回仍属于这次操作的乐观状态。撤回后又滑了一次时，photoVersion 已经换成新动作。
                core.update { s ->
                    if (s.photoVersion[photoId] != version) return@update s
                    val l = s.ledger ?: return@update s
                    var ledgerNow = l.undoOutcome(photoId)
                    if (summaryDay != null) ledgerNow = ledgerNow.copy(summarizedDays = ledgerNow.summarizedDays - summaryDay)
                    val summaryKey = summaryDay?.let { "s$it" }
                    val restoreHere = s.currentKey == null || (summaryKey != null && s.currentKey == summaryKey)
                    s.copy(
                        ledger = ledgerNow,
                        removed = s.removed - photoId,
                        currentKey = if (restoreHere) ReviewPage.keyOf(photoId) else s.currentKey,
                        activeSummaryDay = if (restoreHere) null else s.activeSummaryDay,
                        undo = if (s.undo?.version == version) null else s.undo,
                        error = failureMessage(result, type),
                        restoreEpoch = if (restoreHere) s.restoreEpoch + 1 else s.restoreEpoch,
                    )
                }
            }
        }
        return next?.key
    }

    private fun enqueue(op: suspend () -> Unit) {
        core.update { it.copy(pendingOps = it.pendingOps + 1) }
        operationQueue.enqueue {
            try {
                op()
            } finally {
                core.update { it.copy(pendingOps = it.pendingOps - 1) }
            }
        }
    }

    /** 写入失败（存储满等）按普通失败处理：照片插回原位并提示，而不是让异常打断队列或闪退。 */
    private suspend fun safeOperation(block: suspend () -> PhotoOperationResult): PhotoOperationResult = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Log.e(TAG, "清理操作写入失败", e)
        PhotoOperationResult.Failure(PhotoOperationFailureReason.MediaStoreFailed)
    }

    /** 尽力而为的附带写入（看过 / 计数）：失败忽略，但不吞掉取消。 */
    private suspend fun runCatchingNonCancel(block: suspend () -> Unit) {
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "附带写入失败", e)
        }
    }

    /** NeedSystemApproval 时等用户在系统页的结果；取消算失败但不提示。 */
    private suspend fun awaitSuccess(result: PhotoOperationResult): Boolean {
        return when (result) {
            is PhotoOperationResult.Success -> true
            is PhotoOperationResult.Failure -> false
            is PhotoOperationResult.NeedSystemApproval -> {
                if (!alive) return false
                val deferred = CompletableDeferred<Boolean>()
                pendingApproval = deferred
                if (!alive) {
                    pendingApproval = null
                    return false
                }
                _effects.send(ReviewEffect.LaunchSystemMediaAction(result.request))
                deferred.await()
            }
        }
    }

    private fun nextKeyAfterRemoval(c: Core, photoId: Long): String? {
        val n = neighborsOf(c, photoId) ?: return null
        return (n.next ?: n.previous)?.key
    }

    private fun neighborsOf(c: Core, photoId: Long): BuildReviewPagesUseCase.Neighbors? {
        val ledger = c.ledger ?: return null
        return buildReviewPagesUseCase.neighborsOf(ledger, c.removed, photoIdOf(c.currentKey), c.activeSummaryDay, photoId)
    }

    private fun pagesOf(c: Core): List<ReviewPage> {
        val ledger = c.ledger ?: return emptyList()
        return buildReviewPagesUseCase(ledger, c.removed, photoIdOf(c.currentKey), c.activeSummaryDay)
    }

    private fun buildUiState(
        c: Core,
        library: LibraryDayState,
        dock: DockLibrary,
        tutorialSeen: Boolean,
    ): ReviewUiState {
        val ledger = c.ledger
        val pages = pagesOf(c)
        val progress = HashMap<String, com.winters.cleanphotos.domain.model.SessionDayProgress>()
        val summaries = HashMap<String, com.winters.cleanphotos.domain.model.DaySummary>()
        if (ledger != null) {
            val i = pages.indexOfFirst { it.key == c.currentKey }
            if (i >= 0) {
                for (j in (i - 1).coerceAtLeast(0)..(i + 1).coerceAtMost(pages.lastIndex)) {
                    val page = pages[j]
                    progress[page.key] = when (page) {
                        is ReviewPage.Photo -> buildSessionDayProgressUseCase(ledger, page.photo.id)
                        is ReviewPage.Summary -> buildSessionDayProgressUseCase(ledger, page.dayKey, null)
                    }
                }
            }
            pages.filterIsInstance<ReviewPage.Summary>().forEach { s ->
                summaries[s.dayKey] = buildDaySummaryUseCase(
                    ledger, s.dayKey, library.libraryPhotos, library.processedIds, library.seenIds, LocalDate.now(),
                )
            }
        }
        val allAlbums = (dock.albums + c.newAlbums).distinctBy { it.relativePath }
        val dayKey = photoIdOf(c.currentKey)?.let { ledger?.photo(it)?.dateGroup }
        val selectedAlbum = (c.defaultDropTarget as? ReviewDropTarget.Album)?.album
        val pinned = listOfNotNull(selectedAlbum) + c.recentAlbums
        return ReviewUiState(
            allAlbums = allAlbums,
            defaultDropTarget = c.defaultDropTarget,
            dockTargets = ReviewDockRules.targets(
                allAlbums, pinned, dayKey, dock.log, c.scope, dock.dayPaths[dayKey].orEmpty(),
            ),
            isLoading = c.loading,
            scope = c.scope,
            pages = pages,
            currentKey = c.currentKey,
            progress = progress,
            summaries = summaries,
            showTutorial = !tutorialSeen && !c.tutorialDismissed && !c.loading,
            undo = c.undo,
            errorMessage = c.error,
            loadFailed = c.loadFailed,
            isCompleted = !c.loading && ledger != null && c.currentKey == null && c.pendingOps == 0,
            restoreEpoch = c.restoreEpoch,
            randomDay = c.randomDay,
        )
    }

    /**
     * 内容没变的部分沿用上一份实例：看过状态这类变化不该让清理页按「序列变了」整台重组。
     */
    private fun reuseUnchanged(next: ReviewUiState): ReviewUiState {
        val prev = lastUi
        val result = if (prev == null) next else next.copy(
            pages = if (next.pages == prev.pages) prev.pages else next.pages,
            progress = if (next.progress == prev.progress) prev.progress else next.progress,
            summaries = if (next.summaries == prev.summaries) prev.summaries else next.summaries,
        )
        lastUi = result
        return result
    }

    /** 成品已经进相册、原片已经进垃圾桶。停在原视频页则无感原位替换并给撤回；否则只更新账本。 */
    private fun adoptCompressed(event: CompressAdoptionEvent) {
        val c = core.value
        val ledger = c.ledger ?: return
        val sourceId = event.sourcePhoto.id
        if (ledger.indexOrNull(sourceId) == null) return
        val newLedger = ledger.replacePhoto(sourceId, event.created)
        if (c.currentKey == ReviewPage.keyOf(sourceId) && sourceId !in c.removed) {
            videoCompressController.markAdoptedInReview(sourceId)
            val savedBytes = (event.originalBytes - event.outputBytes).coerceAtLeast(0L)
            val version = nextVersion++
            settledAct[version] = true
            val undo = UndoInfo(
                seq = ++undoSeq,
                photo = event.sourcePhoto,
                type = PhotoActionType.MoveToTrash,
                title = UiText.Res(R.string.compress_done_single_title, UiText.Bytes(savedBytes)),
                subtitle = UiText.Res(
                    R.string.compress_done_single_subtitle,
                    UiText.Bytes(event.originalBytes),
                    UiText.Bytes(event.outputBytes),
                ),
                version = version,
                deadlineUptimeMillis = uptimeClock.uptimeMillis() + REVIEW_UNDO_DURATION_MS,
                keepPage = true,
            )
            core.value = c.copy(
                ledger = newLedger,
                currentKey = ReviewPage.keyOf(event.created.id),
                activeSummaryDay = null,
                undo = undo,
            )
        } else {
            core.value = c.copy(ledger = newLedger)
        }
    }

    private fun undoTitle(type: PhotoActionType, album: PhotoAlbum?) = when (type) {
        PhotoActionType.Favorite -> UiText.Res(R.string.undo_favorited)
        PhotoActionType.Unfavorite -> UiText.Res(R.string.undo_unfavorited)
        PhotoActionType.FileToAlbum -> UiText.Plural(R.plurals.sheet_undo_filed, 1, listOf(1, requireNotNull(album).name))
        PhotoActionType.MoveToTrash -> UiText.Res(R.string.undo_trashed)
    }

    /** 移走：「可释放 2.4 MB」；收藏 / 取消收藏：「9月21日 · 第 3 张」（这一天会话里的第几张）。 */
    private fun undoSubtitle(ledger: ReviewLedger, photo: PhotoItem, type: PhotoActionType): UiText = when (type) {
        PhotoActionType.MoveToTrash -> UiText.Res(R.string.undo_sub_freeable, UiText.Bytes(photo.size ?: 0L))
        else -> {
            val n = ledger.photosOfDay(photo.dateGroup).indexOfFirst { it.id == photo.id } + 1
            UiText.Res(R.string.undo_sub_position, UiText.Date(DayDisplay.reviewDayOrdinal(photo)), n)
        }
    }

    private fun failureMessage(result: PhotoOperationResult, type: PhotoActionType): UiText? {
        val reason = (result as? PhotoOperationResult.Failure)?.reason ?: return null
        val id = when (reason) {
            PhotoOperationFailureReason.SystemFavoriteUnsupported -> R.string.fail_favorite_unsupported
            PhotoOperationFailureReason.PermissionDenied -> when (type) {
                PhotoActionType.Favorite -> R.string.fail_permission_favorite
                PhotoActionType.Unfavorite -> R.string.fail_permission_unfavorite
                PhotoActionType.FileToAlbum -> R.string.fail_permission
                PhotoActionType.MoveToTrash -> R.string.fail_permission_trash
            }
            PhotoOperationFailureReason.UserCancelled -> return null
            PhotoOperationFailureReason.MediaStoreFailed -> when (type) {
                PhotoActionType.Favorite -> R.string.fail_favorite
                PhotoActionType.Unfavorite -> R.string.fail_unfavorite
                PhotoActionType.FileToAlbum -> R.string.fail_generic
                PhotoActionType.MoveToTrash -> R.string.fail_trash
            }
            PhotoOperationFailureReason.WritePermissionRequired -> R.string.fail_permission
        }
        return UiText.Res(id)
    }

    companion object {
        private const val TAG = "ReviewViewModel"
        internal const val KEY_CURRENT_PHOTO = "review_current_photo"
        private val EMPTY_LIBRARY = LibraryDayState(emptyList(), emptySet(), emptySet())

        fun photoIdOf(key: String?): Long? =
            key?.takeIf { it.startsWith("p") }?.substring(1)?.toLongOrNull()

        fun summaryDayOf(key: String?): String? = key?.takeIf { it.startsWith("s") }?.substring(1)

        private fun outcomeOf(type: PhotoActionType) = when (type) {
            PhotoActionType.Favorite -> ReviewOutcome.Favorited
            PhotoActionType.Unfavorite -> ReviewOutcome.Unfavorited
            PhotoActionType.FileToAlbum -> ReviewOutcome.Filed
            PhotoActionType.MoveToTrash -> ReviewOutcome.Trashed
        }
    }
}
