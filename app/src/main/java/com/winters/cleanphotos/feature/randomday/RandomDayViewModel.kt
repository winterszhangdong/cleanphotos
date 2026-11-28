package com.winters.cleanphotos.feature.randomday

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.model.RandomDayCandidate
import com.winters.cleanphotos.domain.model.RandomDayContext
import com.winters.cleanphotos.domain.rules.RandomDayBrowseStack
import com.winters.cleanphotos.domain.rules.RandomDayRules
import com.winters.cleanphotos.domain.usecase.PickRandomDayUseCase
import com.winters.cleanphotos.domain.usecase.RandomDaySnapshot
import com.winters.cleanphotos.domain.usecase.ResolveDayPlaceUseCase
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId
import javax.inject.Inject
import kotlin.random.Random

/** 单次抽到的某一天（含封面 3 张、环境光种子图、全天正序列表及离线地名）。 */
data class DrawnDay(
    val candidate: RandomDayCandidate,
    val coverPhotos: List<PhotoItem>,
    val glowPhoto: PhotoItem?,
    val dayPhotos: List<PhotoItem>,
    val place: PlaceName? = null,
) {
    val dayKey: String get() = candidate.dayKey
}

/** 「随机一天」单宿主双阶段状态机：Loading → Cover ↔ Review，或无可用日期时的 Empty。 */
sealed interface RandomDayPhase {
    data object Loading : RandomDayPhase

    data class Cover(
        val drawn: DrawnDay,
        val totalCandidateCount: Int,
        val canGoBack: Boolean,
        val transitionStep: Int,
        val isBackward: Boolean,
    ) : RandomDayPhase

    data class Review(
        val sessionId: Long,
        val photos: List<PhotoItem>,
        val context: RandomDayContext,
    ) : RandomDayPhase

    data object Empty : RandomDayPhase
}

/**
 * 管理「随机一天（暗房抽片）」的选片栈、地名解析与 Cover ↔ Review 阶段切换。
 */
@HiltViewModel
class RandomDayViewModel private constructor(
    private val pickRandomDayUseCase: PickRandomDayUseCase,
    private val resolveDayPlaceUseCase: ResolveDayPlaceUseCase,
    private val todayProvider: () -> LocalDate,
    private val random: Random,
    private val zoneProvider: () -> ZoneId,
) : ViewModel() {

    @Inject
    constructor(
        pickRandomDayUseCase: PickRandomDayUseCase,
        resolveDayPlaceUseCase: ResolveDayPlaceUseCase,
    ) : this(
        pickRandomDayUseCase = pickRandomDayUseCase,
        resolveDayPlaceUseCase = resolveDayPlaceUseCase,
        todayProvider = { LocalDate.now() },
        random = Random.Default,
        zoneProvider = { ZoneId.systemDefault() },
    )

    private val _phase = MutableStateFlow<RandomDayPhase>(RandomDayPhase.Loading)
    val phase: StateFlow<RandomDayPhase> = _phase.asStateFlow()

    private var started = false
    private var snapshot: RandomDaySnapshot? = null
    private val browseStack = RandomDayBrowseStack<DrawnDay>()
    private val drawnHistory = HashSet<String>()
    private var transitionStep = 0
    private var nextSessionId = 1L
    private var placeJob: Job? = null
    private var lastHasMediaLocation: Boolean? = null

    /** 初次进入路由时加载库快照并抽取（或还原引导卡预抽的）第一天。旋转屏幕不重复重抽。 */
    fun start(seedDayKey: String? = null, seedPlace: PlaceName? = null) {
        if (started) return
        started = true
        viewModelScope.launch {
            val snap = pickRandomDayUseCase.loadSnapshot(zoneProvider())
            snapshot = snap
            if (snap.candidates.isEmpty()) {
                _phase.value = RandomDayPhase.Empty
                return@launch
            }
            val seedCandidate = seedDayKey?.let { key -> snap.candidates.firstOrNull { it.dayKey == key } }
            val chosen = seedCandidate ?: pickRandomDayUseCase.pickNext(
                candidates = snap.candidates,
                excluding = emptySet(),
                lastDayKey = null,
                today = todayProvider(),
                random = random,
            )
            if (chosen == null) {
                _phase.value = RandomDayPhase.Empty
                return@launch
            }
            val drawn = buildDrawnDay(snap, chosen, place = if (seedCandidate != null) seedPlace else null)
            browseStack.reset(drawn)
            drawnHistory.clear()
            drawnHistory.add(chosen.dayKey)
            transitionStep = 0
            emitCover(drawn, snap.candidates.size, isBackward = false)
            if (drawn.place == null) resolvePlaceAsync(drawn)
        }
    }

    /** 封皮左滑 / 点「换一天」：优先沿着已抽浏览栈前进，到栈顶后再抽新的一天。 */
    fun onForward() {
        val snap = snapshot ?: return
        if (snap.candidates.size <= 1) return

        val forward = browseStack.stepForward()
        if (forward != null) {
            transitionStep += 1
            emitCover(forward, snap.candidates.size, isBackward = false)
            if (forward.place == null) resolvePlaceAsync(forward)
            return
        }

        val lastKey = browseStack.current?.dayKey
        if (snap.candidates.all { it.dayKey in drawnHistory }) {
            drawnHistory.clear()
            if (lastKey != null) drawnHistory.add(lastKey)
        }
        val next = pickRandomDayUseCase.pickNext(
            candidates = snap.candidates,
            excluding = drawnHistory,
            lastDayKey = lastKey,
            today = todayProvider(),
            random = random,
        ) ?: return
        val drawn = buildDrawnDay(snap, next)
        browseStack.push(drawn)
        drawnHistory.add(next.dayKey)
        transitionStep += 1
        emitCover(drawn, snap.candidates.size, isBackward = false)
        resolvePlaceAsync(drawn)
    }

    /** 封皮右滑：回看上一次抽过的日子；栈底无上一天时返回 false 交给舞台做阻尼回弹。 */
    fun onBack(): Boolean {
        val snap = snapshot ?: return false
        val previous = browseStack.stepBack() ?: return false
        transitionStep += 1
        emitCover(previous, snap.candidates.size, isBackward = true)
        if (previous.place == null) resolvePlaceAsync(previous)
        return true
    }

    /** 从系统设置等恢复时检测媒体定位权限是否刚从无变为有；仅在此时且尚无地名时重试一次解析。 */
    fun onMediaLocationAvailabilityChanged(granted: Boolean) {
        val previous = lastHasMediaLocation
        lastHasMediaLocation = granted
        if (previous == false && granted) {
            val current = _phase.value
            if (current is RandomDayPhase.Cover && current.drawn.place == null && placeJob?.isActive != true) {
                resolvePlaceAsync(current.drawn)
            }
        }
    }

    /** 点封皮主按钮「打开这一天」：切入清理阶段并构造单日正序会话上下文。 */
    fun onOpenDay(chinese: Boolean) {
        val snap = snapshot ?: return
        val current = browseStack.current ?: return
        if (current.dayPhotos.isEmpty()) {
            _phase.value = RandomDayPhase.Empty
            return
        }
        val remainingUnseenDays = snap.candidates.count { it.dayKey != current.dayKey && it.unseenCount > 0 }
        val context = RandomDayContext(
            dayKey = current.dayKey,
            relativeAge = RandomDayRules.relativeAge(current.candidate.date, todayProvider(), chinese),
            placeName = current.place?.localized(chinese),
            remainingUnseenDays = remainingUnseenDays,
        )
        _phase.value = RandomDayPhase.Review(
            sessionId = nextSessionId++,
            photos = current.dayPhotos,
            context = context,
        )
    }

    /** 从清理页右上角或日结「再抽一天」退回封皮并重新计算候选后抽下一天。 */
    fun onShuffleFromReview() {
        val currentDayKey = (phase.value as? RandomDayPhase.Review)?.context?.dayKey ?: browseStack.current?.dayKey
        placeJob?.cancel()
        viewModelScope.launch {
            val freshSnap = pickRandomDayUseCase.loadSnapshot(zoneProvider())
            snapshot = freshSnap
            if (freshSnap.candidates.isEmpty()) {
                _phase.value = RandomDayPhase.Empty
                return@launch
            }
            if (freshSnap.candidates.all { it.dayKey in drawnHistory }) {
                drawnHistory.clear()
            }
            if (currentDayKey != null && freshSnap.candidates.size > 1) {
                drawnHistory.add(currentDayKey)
            }
            val next = pickRandomDayUseCase.pickNext(
                candidates = freshSnap.candidates,
                excluding = drawnHistory,
                lastDayKey = currentDayKey,
                today = todayProvider(),
                random = random,
            )
            if (next == null) {
                _phase.value = RandomDayPhase.Empty
                return@launch
            }
            val drawn = buildDrawnDay(freshSnap, next)
            browseStack.reset(drawn)
            drawnHistory.add(next.dayKey)
            transitionStep += 1
            emitCover(drawn, freshSnap.candidates.size, isBackward = false)
            resolvePlaceAsync(drawn)
        }
    }

    private fun buildDrawnDay(
        snap: RandomDaySnapshot,
        candidate: RandomDayCandidate,
        place: PlaceName? = null,
    ): DrawnDay {
        val byId = snap.photosById
        val dayPhotos = candidate.orderedPhotoIds.mapNotNull(byId::get)
        val coverPhotos = candidate.coverPhotoIds.mapNotNull(byId::get)
        val glowPhoto = candidate.glowPhotoId?.let(byId::get) ?: coverPhotos.firstOrNull()
        return DrawnDay(
            candidate = candidate,
            coverPhotos = coverPhotos,
            glowPhoto = glowPhoto,
            dayPhotos = dayPhotos,
            place = place,
        )
    }

    private fun emitCover(drawn: DrawnDay, totalCandidateCount: Int, isBackward: Boolean) {
        _phase.value = RandomDayPhase.Cover(
            drawn = drawn,
            totalCandidateCount = totalCandidateCount,
            canGoBack = browseStack.canGoBack,
            transitionStep = transitionStep,
            isBackward = isBackward,
        )
    }

    private fun resolvePlaceAsync(target: DrawnDay) {
        placeJob?.cancel()
        placeJob = viewModelScope.launch {
            val place = try {
                resolveDayPlaceUseCase(target.dayPhotos)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            } ?: return@launch

            var updatedDay: DrawnDay? = null
            browseStack.updateFirst({ it.dayKey == target.dayKey }) { existing ->
                existing.copy(place = place).also { updatedDay = it }
            }
            val currentPhase = _phase.value
            val latest = updatedDay ?: return@launch
            if (currentPhase is RandomDayPhase.Cover && currentPhase.drawn.dayKey == target.dayKey) {
                _phase.value = currentPhase.copy(drawn = latest)
            }
        }
    }

    companion object {
        internal fun createForTest(
            pickRandomDayUseCase: PickRandomDayUseCase,
            resolveDayPlaceUseCase: ResolveDayPlaceUseCase,
            todayProvider: () -> LocalDate = { LocalDate.now() },
            random: Random = Random.Default,
            zoneProvider: () -> ZoneId = { ZoneId.systemDefault() },
        ): RandomDayViewModel = RandomDayViewModel(
            pickRandomDayUseCase = pickRandomDayUseCase,
            resolveDayPlaceUseCase = resolveDayPlaceUseCase,
            todayProvider = todayProvider,
            random = random,
            zoneProvider = zoneProvider,
        )
    }
}
