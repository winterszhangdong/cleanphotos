package com.winters.cleanphotos.feature.review

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Velocity
import com.winters.cleanphotos.core.design.DevelopProfiles
import com.winters.cleanphotos.core.design.GestureTokens
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.core.design.MotionSprings
import com.winters.cleanphotos.core.util.ReviewTrace
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import com.winters.cleanphotos.domain.model.ReviewPage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/** 离场去向：上滑（移到垃圾桶）或下滑（收入底片袋：收藏 / 取消收藏 / 相册）。 */
internal enum class ExitKind { Up, Down }

/**
 * 舞台里的一次离场（按用户决定主体位移 250ms 内完成），起点是松手时的实际位移、缩放与色调。
 * 上滑：整页飞向上方退场位（相对屏幕中心）。
 * 下滑：照片本身由 [DockFlight] 画在托盘上面飞进袋口；舞台里只剩这一页没铺满时的环境光，原地淡掉
 * （跟着缩小就是一块深色方块）。进度 0..1 线性推进，形状由 [ExitPath] 计算；不持有任何输入锁。
 */
internal class ExitFlight(
    val page: ReviewPage,
    val kind: ExitKind,
    val startY: Float,
    val startScale: Float,
    val startSaturation: Float,
    val startBrightness: Float,
    val target: Offset,
    val rise: Float,
    val startX: Float = 0f,
) {
    val progress = Animatable(0f)
    /** 主体已经到位（进度 1）：舞台不再画这一层。 */
    var mainDone by mutableStateOf(false)
}

/**
 * 一次下滑收进底片袋的飞入：照片从松手的位置缩成小相纸，落进托盘里命中格的袋口（[DockFlightPath]）。
 * 画在托盘上面（[ReviewDockFlights]），[fit] 是照片在 1× 时的显示大小（px）。
 */
internal class DockFlight(
    val page: ReviewPage.Photo,
    val path: DockFlightPath,
    val fit: androidx.compose.ui.geometry.Size,
    val trails: Boolean,
) {
    val progress = Animatable(0f)
}

/** 松手收进底片袋后托盘停在命中格，等 [owner] 飞进去。[targets] 是松手那一刻的格子（归入后「刚用过」会重排）。 */
internal class DockHold(val index: Int, val targets: List<ReviewDropTarget>, val owner: DockFlight)

/**
 * 撤回飞回：照片从去处减速飞回中央 450ms，飞到一半开始重新显影；原当前页退后压暗让位。
 * [from] 是整页中心相对屏幕中心的起点，[fromScale] 是起始缩放：垃圾桶是顶部的小点（0.05），底片袋是袋口那张小相纸。
 */
internal class UndoFlight(val key: String, val kind: ExitKind, val from: Offset, val fromScale: Float, val recedeKey: String?) {
    val progress = Animatable(0f)
}

/** 离场 / 撤回的几何与色调（纯函数，便于单测与余影取延迟样本）。 */
internal object ExitPath {
    data class Pose(val x: Float, val y: Float, val scale: Float, val saturation: Float, val brightness: Float, val alpha: Float)

    fun pose(f: ExitFlight, t: Float): Pose {
        val p = t.coerceIn(0f, 1f)
        val acc = MotionEasings.Accelerate
        val q = acc.transform(p)
        return when (f.kind) {
            ExitKind.Up -> Pose(
                x = f.startX + (f.target.x - f.startX) * q,
                y = f.startY + (f.target.y - f.startY) * q,
                scale = f.startScale + (EXIT_END_SCALE - f.startScale) * q,
                saturation = f.startSaturation * (1f - q),
                brightness = f.startBrightness + (TRASH_END_BRIGHTNESS - f.startBrightness) * q,
                alpha = fadeOut(p),
            )
            // 只剩环境光：停在松手的位置，MICRO 内淡掉
            ExitKind.Down -> Pose(
                x = f.startX,
                y = f.startY,
                scale = f.startScale,
                saturation = f.startSaturation,
                brightness = f.startBrightness,
                alpha = 1f - (p / AMBIENT_FADE).coerceIn(0f, 1f),
            )
        }
    }

    /** 撤回：从去处（[UndoFlight.fromScale]）减速飞回中央；后半段重新显影。 */
    fun undoPose(u: UndoFlight, t: Float): Pose {
        val q = MotionEasings.Decelerate.transform(t.coerceIn(0f, 1f))
        val develop = ((t - 0.5f) / 0.5f).coerceIn(0f, 1f)
        val (s0, b0) = when (u.kind) {
            ExitKind.Up -> 0f to TRASH_END_BRIGHTNESS
            ExitKind.Down -> 1f to DevelopProfiles.ReviewNext.brightness.start
        }
        return Pose(
            x = u.from.x * (1f - q),
            y = u.from.y * (1f - q),
            scale = u.fromScale + (1f - u.fromScale) * q,
            saturation = s0 + (1f - s0) * develop,
            brightness = b0 + (1f - b0) * develop,
            alpha = (t / 0.15f).coerceIn(0f, 1f),
        )
    }

    /**
     * 当前页让位的进度：随飞回前 30%（约 135ms）减速退到 0.94 / 0.35，不在一帧里跳变
     * （P5 录屏 06-undo-sheet：原先第 1 帧就整页压暗，相邻帧差 50）。
     */
    fun recede(t: Float): Float = MotionEasings.Decelerate.transform((t / RECEDE_PORTION).coerceIn(0f, 1f))
    private const val RECEDE_PORTION = 0.3f

    /**
     * 从底片袋撤回时，飞回来的先只是那张相纸（不带整页环境光），后半段和重新显影同步铺回整页：0 = 只露照片框，1 = 整页。
     */
    fun undoReveal(t: Float): Float = ((t - 0.5f) / 0.5f).coerceIn(0f, 1f)

    private fun fadeOut(p: Float) = if (p < 0.8f) 1f else 1f - (p - 0.8f) / 0.2f

    const val EXIT_END_SCALE = 0.05f
    /** 下滑时环境光原地淡掉的进度（MICRO 100ms / EXIT_MAIN_MAX 250ms）。 */
    const val AMBIENT_FADE = MotionDurations.MICRO.toFloat() / MotionDurations.EXIT_MAIN_MAX
    /** 移入垃圾桶时亮度到 0.14、饱和到 0。 */
    const val TRASH_END_BRIGHTNESS = 0.14f
    /** 当前页退后 0.94、亮度 0.35。 */
    const val RECEDE_SCALE = 0.94f
    const val RECEDE_BRIGHTNESS = 0.35f
}

/**
 * 清理页舞台状态：三页自绘（上一张 / 当前 / 下一张）+ 离场层，全部手势即时值都是 MutableState，
 * Animatable 只用于松手后的动画：手势回调跑在 AwaitPointerEventScope 里，不能调用挂起的 snapTo。
 *
 * 「当前页」以 UI 本地的 [currentKey] 为准：翻页 / 处理 / 撤回在同一帧内同时改 key 与位移，
 * 不等 ViewModel 的下一次状态，避免切页那一帧闪一下。
 */
@Stable
internal class ReviewStageState(private val scope: CoroutineScope) {
    var width by mutableFloatStateOf(1f)
    var height by mutableFloatStateOf(1f)
    var thresholds: ReviewThresholds = ReviewThresholds(1f, 1f, 1f, 1f, 1f, 1f, 1f)

    var pages: List<ReviewPage> by mutableStateOf(emptyList())
    var currentKey: String? by mutableStateOf(null)

    var dx by mutableFloatStateOf(0f)
        private set
    var dy by mutableFloatStateOf(0f)
        private set
    /** 下滑解锁进入选袋态后的手指横向微移（px），用于让照片轻微跟手横移；直滑锁定默认袋时保持 0。 */
    var verticalDx by mutableFloatStateOf(0f)
        private set
    /** 当前下滑锁轴后命中的底片袋下标；仅在切格时改变，不引起每帧重组。 */
    var dockHoverIndex by mutableIntStateOf(0)
        private set
    /** 是否已通过明确横拨解锁选袋；解锁期间托盘保持显示、格子进入就绪态，松手直接收入命中袋。 */
    var dockUnlocked by mutableStateOf(false)
        private set
    /** 密度（用于把位移、起手横坐标和宽度换算成 dp 交给 [DockSelectionTracker]）。 */
    var densityValue: Float = 1f
    var dockTargets: List<ReviewDropTarget> = emptyList()
    var defaultDropTarget: ReviewDropTarget = ReviewDropTarget.Favorite
    private val dockSelector = DockSelectionTracker()
    private var rawDx = 0f

    /**
     * 小结插页上的上下拖动（用户决定 2026-10-11）：不触发任何操作，只按边缘阻尼跟手一点，
     * 松手用 settle 弹簧回弹。独立于 dy，不触发拖动压暗、提示圆和缩放；不阻塞左右翻页和下一次手势。
     */
    var summaryBounce by mutableFloatStateOf(0f)
        private set
    private var rawBounce = 0f
    private var bounceBase = 0f
    private var bounceJob: Job? = null
    var axis by mutableStateOf(DragAxis.None)
        private set
    var dragging by mutableStateOf(false)
        private set
    var pastThreshold by mutableStateOf(false)
        private set
    /** 过阈值形态 0..1（空心细线圆 → 实心）。 */
    val pastAnim = Animatable(0f)
    val popScale = Animatable(1f)
    /**
     * 松手那一刻「松手收藏」圆钮与底部琥珀光不立即消失，保持满强度后 266ms 淡出
     * （周期 3800ms 的 18% 松手 → 25% 透明），与离场照片同时进行。
     */
    val releaseCue = Animatable(0f)
    var releaseCueUp by mutableStateOf(true)
        private set
    /** 下滑松手后底部那片光的颜色：琥珀只给收藏，相册袋暖褐，其余中性。 */
    var releaseCueTint by mutableStateOf(DockTint.Neutral)
        private set
    val chromeAlpha = Animatable(1f)

    var entryKey: String? by mutableStateOf(null)
        private set
    val entryScale = Animatable(1f)
    val entryBrightness = Animatable(1f)

    var zoom by mutableFloatStateOf(1f)
        private set
    var zoomOffset by mutableStateOf(Offset.Zero)
        private set

    val flights = mutableStateListOf<ExitFlight>()
    val dockFlights = mutableStateListOf<DockFlight>()
    /** 非 null 时托盘停在命中格等照片飞进袋口；新的手势开始或这次飞完就放开。 */
    var dockHold: DockHold? by mutableStateOf(null)
        private set
    /** 每张照片最近一次收进底片袋时小相纸停在袋口的位置（整页中心相对屏幕中心）和缩放，撤回从这里飞回。 */
    private val dockLandings = HashMap<String, Pair<Offset, Float>>()
    var undoFlight: UndoFlight? by mutableStateOf(null)
        private set

    /**
     * 播放器只在没有拖动、没有翻页弹簧、没有离场占着它、撤回飞回结束之后才算落定。
     * 这些标记只在手势边界改，不读 dx，避免每帧重组。
     */
    var playbackSettled by mutableStateOf(false)
        private set
    /** 离场页或左右滑出的那页还拿着播放器时，不把播放器挂到新的当前页。 */
    var playbackPinnedKey by mutableStateOf<String?>(null)
        private set
    /** 横向翻页钉住的，弹簧落定就放开。离场飞行钉住的要等主体飞完。 */
    private var playbackPinIsHorizontal = false
    /**
     * 屏幕每帧写入：没有钉住时，播放器正在画的页。
     * 横向提交用它判断旧当前页是不是视频宿主。不是状态，写入不触发重组。
     */
    var activeVideoHostKey: String? = null

    fun markPlaybackIdle() {
        if (!dragging && playbackPinnedKey == null && undoFlight == null && pendingCommitKey == null) {
            playbackSettled = true
        }
    }

    // 外部回调（由 Screen 每次组合时更新）
    var onSettled: (String) -> Unit = {}
    var onSwipe: (VerticalRelease, Long) -> String? = { _, _ -> null }
    var onDropTarget: ((Long, ReviewDropTarget) -> String?)? = null
    var onOpenMoreAlbums: () -> Unit = {}
    var onDockIndexChanged: () -> Unit = {}
    var onThresholdChanged: (Boolean) -> Unit = {}
    var onDayChanged: () -> Unit = {}
    /** 上滑移入垃圾桶的离场终点（相对屏幕中心）。 */
    var trashTarget: () -> Offset = { Offset.Zero }
    /** 托盘几何（按格子数）：飞入落点和托盘画法用同一份。 */
    var dockGeometry: (Int) -> ReviewDockGeometry = { ReviewDockGeometry(it, width, height, 0f, false, densityValue) }
    /** 拖动时照片圆角（px，[LIFT_CORNER]）。 */
    var liftCornerPx: Float = 0f
    /** 这张照片在清理页有没有铺环境光（没铺满且这一档 API 画模糊）。 */
    var hasAmbient: (com.winters.cleanphotos.domain.model.PhotoItem) -> Boolean = { false }
    var verticalEnabled: () -> Boolean = { true }
    /** 最后一张被处理、没有下一页：不再回退到 ViewModel 的旧 currentKey。撤回或失败恢复序号变化时清掉。 */
    var sessionEndedLocally: Boolean = false
    private var lastVmPages: List<ReviewPage>? = null
    private var lastVmKey: String? = null
    private var seenRestoreEpoch = 0L

    /**
     * 本地页优先。ViewModel 的页或 key 变了，且本地 key 已经不在序列里，才改跟 ViewModel。
     * 失败把照片还回有效页时 [restoreEpoch] 递增。序号变了只说明这次失败恢复过：撤掉「已经滑完」，
     * 然后仍走下面的判断。本地 key 还在序列里就留在这一页，不因为序号变了跳回 ViewModel。
     * 末张已经滑成空白时本地 key 无效，才会采用 ViewModel 还回来的那张。
     * 计算线程还没发布空页时，界面仍是滑之前的 pages 和 key，序号没变，不能把刚滑走的末张拉回来。
     * 本地 key 已在舞台列表里、传入 [pages] 还没有它（快滑补上的小结）时，不用传入列表盖掉。
     */
    fun syncFromViewModel(pages: List<ReviewPage>, vmKey: String?, restoreEpoch: Long) {
        val key = currentKey
        val keepLocalPages = key != null && this.pages.any { it.key == key } && !pages.any { it.key == key }
        if (!keepLocalPages && this.pages !== pages) this.pages = pages
        val epochChanged = restoreEpoch != seenRestoreEpoch
        if (epochChanged) {
            seenRestoreEpoch = restoreEpoch
            sessionEndedLocally = false
        }
        if (!epochChanged && lastVmPages === pages && lastVmKey == vmKey) return
        lastVmPages = pages
        lastVmKey = vmKey
        val localValid = currentKey != null && this.pages.any { it.key == currentKey }
        if (!localValid && !sessionEndedLocally && vmKey != null) {
            ReviewTrace.log("vmSync", "local" to currentKey, "vm" to vmKey, "pages" to pages.size)
            currentKey = vmKey
            noteCurrentDay(tick = false)
            markPlaybackIdle()
        }
    }

    private var settleJob: Job? = null
    /** 上下拖动开始时残留横向位移的回弹（独立于 settleJob，竖拖期间继续）。 */
    private var dxSettleJob: Job? = null
    /** 选袋上推取消回到锁定时，照片横向跟手位移平滑回中（不瞬移跳回）。 */
    private var verticalDxSettleJob: Job? = null
    private var zoomJob: Job? = null
    /** 手指实际捏合的倍率；低于 1× 时显示值走阻尼，最多到 0.8。 */
    private var rawZoom = 1f
    private var entryJob: Job? = null
    private var pendingCommitKey: String? = null
    private var pendingCommitShift = 0f

    /** 按 (pages 实例, currentKey) 缓存：拖动中每个 MOVE、EdgeHint 每帧都要取相邻页，不能每次整表扫描。 */
    private var indexOfPages: List<ReviewPage>? = null
    private var indexOfKey: String? = null
    private var cachedIndex = -1
    val currentIndex: Int
        get() {
            val p = pages
            val k = currentKey
            if (p !== indexOfPages || k != indexOfKey) {
                cachedIndex = p.indexOfFirst { it.key == k }
                indexOfPages = p
                indexOfKey = k
            }
            return cachedIndex
        }
    /** 撤回后 ViewModel 的新序列还没到的那一帧，当前页先用撤回的照片顶上。 */
    private var pinned: ReviewPage? by mutableStateOf(null)
    val currentPage: ReviewPage? get() = pages.getOrNull(currentIndex) ?: pinned?.takeIf { it.key == currentKey }
    val previousPage: ReviewPage? get() = currentIndex.takeIf { it >= 0 }?.let { pages.getOrNull(it - 1) }
    val nextPage: ReviewPage? get() = currentIndex.takeIf { it >= 0 }?.let { pages.getOrNull(it + 1) }
    /** 上下拖动时垫在下面的那页：与 ViewModel 处理后切到的页一致（下一页，没有则上一页）。 */
    val beneathPage: ReviewPage? get() = nextPage ?: previousPage

    val isVerticalDrag: Boolean get() = axis == DragAxis.Vertical && dy != 0f
    val isDockVisible: Boolean get() =
        (axis == DragAxis.Vertical && dockTargets.isNotEmpty() && (dy >= thresholds.minFlingDistance || dockUnlocked)) || dockHold != null
    val hoveredDropTarget: ReviewDropTarget? get() = dockTargets.getOrNull(dockHoverIndex)

    private fun resolveDefaultDockIndex(): Int {
        val list = dockTargets
        if (list.isEmpty()) return 0
        val found = list.indexOfFirst { sameDropTarget(it, defaultDropTarget) }
        return if (found >= 0) found else 0
    }

    private fun sameDropTarget(a: ReviewDropTarget, b: ReviewDropTarget): Boolean = when {
        a === b -> true
        a is ReviewDropTarget.Album && b is ReviewDropTarget.Album -> a.album.relativePath == b.album.relativePath
        else -> a == b
    }

    /** 单击当前照片（已排除双击）。由清理页用来显隐详情。 */
    var onPhotoTap: () -> Unit = {}

    /** 左右滑或上下拖一开始，以及与之等价的翻页 / 上下滑操作：收回详情。进度条不走这里。 */
    var onDetailsDismiss: () -> Unit = {}

    // —— 手势 ——

    val handler = object : ReviewGestureHandler {
        override val isZoomed: Boolean get() = zoom > 1.01f

        override fun onDown() {
            settleJob?.cancel()
            settleJob = null
            dxSettleJob?.cancel()
            dxSettleJob = null
            pendingCommitKey?.let { key ->
                // 翻页动画还没落定就按下：直接落定到目标页，位移连续接上
                pendingCommitKey = null
                if (isListed(key)) {
                    commit(key)
                    dx += pendingCommitShift
                }
            }
            rawDx = dx
        }

        override fun onDragStart(axis: DragAxis, position: Offset) {
            if (axis == DragAxis.Vertical && currentPage is ReviewPage.Photo && !verticalEnabled()) return
            // 上一张还在飞进袋口时又开始拖：托盘不再停着等它（飞入自己按原来的落点飞完）。
            dockHold = null
            this@ReviewStageState.axis = axis
            dragging = true
            if (axis == DragAxis.Horizontal || axis == DragAxis.Vertical) {
                onDetailsDismiss()
                playbackSettled = false
            }
            when (axis) {
                DragAxis.Vertical -> {
                    // 翻页动画中途按下又改成上下拖：剩下的横向位移弹回 0，而不是一帧跳回中间
                    if (dx != 0f) settleDx() else dx = 0f
                    verticalDxSettleJob?.cancel()
                    verticalDxSettleJob = null
                    rawDx = 0f
                    verticalDx = 0f
                    val startIdx = resolveDefaultDockIndex()
                    val d = densityValue.coerceAtLeast(0.01f)
                    dockSelector.reset(startIdx, dockTargets.size, position.x / d, width / d)
                    dockHoverIndex = dockSelector.activeIndex
                    dockUnlocked = false
                    // 回弹中又按住上下拖：从当前位置接着跟手，不跳
                    bounceJob?.cancel()
                    bounceBase = summaryBounce
                    rawBounce = 0f
                    // 立即开始：同一批输入里就松手回弹时，restoreChrome 要能看到目标已是 0，否则淡出排在还原之后、停在全透明
                    scope.launch(start = CoroutineStart.UNDISPATCHED) {
                        chromeAlpha.animateTo(0f, tween(MotionDurations.CHROME_FADE_ON_DRAG, easing = LinearEasing))
                    }
                }
                DragAxis.Horizontal -> {
                    dy = 0f
                    rawDx = dx
                    // 竖拖把进度条淡出后被打断：横滑不淡出进度条。详情已在上面收回，这里不把它拉回来。
                    restoreChrome()
                }
                else -> Unit
            }
        }

        override fun onDrag(axis: DragAxis, delta: Offset) {
            when (axis) {
                DragAxis.Horizontal -> {
                    rawDx += delta.x
                    dx = ReviewGestureMath.horizontalOffset(rawDx, previousPage != null, nextPage != null, thresholds)
                }
                DragAxis.Vertical -> {
                    if (currentPage is ReviewPage.Summary) {
                        rawBounce += delta.y
                        summaryBounce = bounceBase + GestureTokens.edgeResistance(rawBounce, thresholds.edgeLength)
                        return
                    }
                    if (currentPage !is ReviewPage.Photo || !verticalEnabled()) return
                    dy += delta.y
                    if (dockTargets.isNotEmpty()) {
                        val d = densityValue.coerceAtLeast(0.01f)
                        val wasUnlocked = dockSelector.unlocked
                        val changed = dockSelector.onMove(delta.x / d, delta.y / d, dy / d)
                        val nowUnlocked = dockSelector.unlocked
                        if (nowUnlocked != dockUnlocked) dockUnlocked = nowUnlocked
                        if (dy > 0f && nowUnlocked) {
                            verticalDxSettleJob?.cancel()
                            verticalDxSettleJob = null
                            verticalDx += if (wasUnlocked) delta.x else dockSelector.lastUnlockOverflowDp * d
                        } else if (dy <= 0f) {
                            verticalDxSettleJob?.cancel()
                            verticalDxSettleJob = null
                            verticalDx = 0f
                        } else if (wasUnlocked && !nowUnlocked) {
                            settleVerticalDx()
                        }
                        if (changed) {
                            dockHoverIndex = dockSelector.activeIndex
                            if (dy > 0f && nowUnlocked) onDockIndexChanged()
                        }
                    } else if (dy <= 0f) {
                        verticalDxSettleJob?.cancel()
                        verticalDxSettleJob = null
                        verticalDx = 0f
                    }
                    val past = kotlin.math.abs(dy) > thresholds.vertical || (dy > 0f && dockUnlocked)
                    if (past != pastThreshold) setPast(past)
                }
                DragAxis.Pan -> {
                    zoomOffset = clampZoomOffset(zoomOffset + delta, zoom)
                }
                DragAxis.None -> Unit
            }
        }

        override fun onDragEnd(axis: DragAxis, velocity: Velocity) {
            dragging = false
            if (axis == DragAxis.Vertical && currentPage is ReviewPage.Photo && !verticalEnabled()) {
                if (dy != 0f) settleBack(0f, 0f)
                return
            }
            when (axis) {
                DragAxis.Horizontal -> releaseHorizontal(velocity.x)
                DragAxis.Vertical -> releaseVertical(velocity.y)
                DragAxis.Pan -> Unit
                DragAxis.None -> Unit
            }
        }

        override fun onDragCancel() {
            dragging = false
            dockUnlocked = false
            if (pastThreshold) setPast(false)
            releaseSummaryBounce(0f)
            settleBack(0f, 0f)
        }

        override fun onUpWithoutDrag() {
            if (dx != 0f || dy != 0f) settleBack(0f, 0f)
        }

        override fun onSingleTap() {
            if (currentPage is ReviewPage.Photo) onPhotoTap()
        }

        override fun onDoubleTap(position: Offset) {
            if (currentPage !is ReviewPage.Photo) return
            val target = if (zoom > 1.01f) 1f else GestureTokens.DOUBLE_TAP_SCALE
            val center = Offset(width / 2f, height / 2f)
            val targetOffset = if (target == 1f) Offset.Zero
            else clampZoomOffset((position - center) * (1f - target), target)
            animateZoom(target, targetOffset, MotionSprings.Settle)
        }

        override fun onPinch(centroid: Offset, zoomChange: Float, pan: Offset) {
            if (currentPage !is ReviewPage.Photo) return
            zoomJob?.cancel()
            val center = Offset(width / 2f, height / 2f)
            if (zoom >= GestureTokens.ZOOM_REST_MIN) rawZoom = zoom
            rawZoom = (rawZoom * zoomChange).coerceIn(PINCH_RAW_MIN, GestureTokens.ZOOM_MAX)
            val newZoom = GestureTokens.pinchResistance(rawZoom)
            val c = centroid - center
            val k = newZoom / zoom
            zoomOffset = (zoomOffset - c) * k + c + pan
            zoom = newZoom
        }

        override fun onPinchEnd() {
            // 打断翻页 / 回弹后直接捏合：不经过 onUpWithoutDrag，残留位移和横滑钉住的视频要在这里收回
            if (dx != 0f || dy != 0f) settleBack(0f, 0f)
            if (zoom < GestureTokens.ZOOM_REST_MIN) {
                animateZoom(1f, Offset.Zero, MotionSprings.Bouncy)
            } else {
                animateZoom(zoom, clampZoomOffset(zoomOffset, zoom), MotionSprings.Settle)
            }
        }
    }

    private fun setPast(past: Boolean) {
        pastThreshold = past
        onThresholdChanged(past)
        scope.launch {
            if (past) {
                pastAnim.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate))
            } else {
                pastAnim.animateTo(0f, tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate))
            }
        }
        if (past) scope.launch {
            popScale.snapTo(1f)
            popScale.animateTo(POP_OVERSHOOT, tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate))
            popScale.animateTo(1f, MotionSprings.Settle.spec())
        }
    }

    private fun releaseHorizontal(vx: Float, dir: Int = ReviewGestureMath.horizontalRelease(dx, vx, thresholds)) {
        val target = when (dir) {
            -1 -> nextPage
            1 -> previousPage
            else -> null
        }
        com.winters.cleanphotos.core.util.ReviewTrace.log("hRelease", "dir" to dir, "dx" to dx.toInt(), "vx" to vx.toInt(), "from" to currentKey, "to" to target?.key)
        if (target == null) {
            settleBack(vx, 0f)
            return
        }
        playbackSettled = false
        val leavingKey = currentKey
        if (playbackPinnedKey == null && activeVideoHostKey != null && activeVideoHostKey == leavingKey) {
            playbackPinnedKey = leavingKey
            playbackPinIsHorizontal = true
        }
        val end = if (dir == -1) -width else width
        pendingCommitKey = target.key
        pendingCommitShift = if (dir == -1) width else -width
        settleJob = scope.launch {
            val a = Animatable(dx)
            a.animateTo(end, MotionSprings.Snappy.spec(), initialVelocity = vx) { dx = value }
            pendingCommitKey = null
            // 目标是在新序列到达前选的：刚滑走的照片在旧序列里仍是邻页。它已不在序列里就留在原页，否则会停在一页空白上
            if (isListed(target.key)) commit(target.key)
            dx = 0f
            rawDx = 0f
            axis = DragAxis.None
            clearHorizontalPlaybackPin()
        }
    }

    /** 左右滑的弹簧已经落定，旧页在屏外，播放器可以交给新的当前页。 */
    private fun clearHorizontalPlaybackPin() {
        if (!playbackPinIsHorizontal) return
        playbackPinnedKey = null
        playbackPinIsHorizontal = false
        markPlaybackIdle()
    }

    private fun releaseVertical(vy: Float) {
        if (currentPage is ReviewPage.Summary || summaryBounce != 0f) {
            releaseSummaryBounce(vy)
            if (currentPage is ReviewPage.Summary) {
                axis = DragAxis.None
                // 上下拖动开始时把顶栏等淡出了，这里不还原的话翻到下一张照片时它们一直是透明的
                scope.launch { chromeAlpha.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) }
                return
            }
        }
        val photo = (currentPage as? ReviewPage.Photo)
        val release = if (photo != null && verticalEnabled()) {
            ReviewGestureMath.verticalRelease(dy, vy, thresholds, dockUnlocked = dockUnlocked)
        } else {
            VerticalRelease.None
        }
        if (release == VerticalRelease.None || photo == null) {
            dockUnlocked = false
            if (pastThreshold) setPast(false)
            settleBack(0f, vy)
            return
        }
        if (release == VerticalRelease.Down) {
            val target = dockTargets.getOrNull(dockHoverIndex) ?: defaultDropTarget
            if (target == ReviewDropTarget.More) {
                dockUnlocked = false
                if (pastThreshold) setPast(false)
                settleBack(0f, vy)
                onOpenMoreAlbums()
                return
            }
            trigger(photo, release, vy, target = target, slotIndex = dockHoverIndex)
            return
        }
        trigger(photo, release, vy)
    }

    /** 过阈值松手：离场层独立播放，当前页立刻换成下一页并可以接受下一次手势。 */
    private fun trigger(
        photoPage: ReviewPage.Photo,
        release: VerticalRelease,
        vy: Float,
        target: ReviewDropTarget? = null,
        slotIndex: Int = 0,
    ) {
        onDetailsDismiss()
        val kind = if (release == VerticalRelease.Up) ExitKind.Up else ExitKind.Down
        val y = dy
        val startX = if (kind == ExitKind.Down) verticalDx * VERTICAL_DX_FOLLOW else 0f
        val startScale = ReviewGestureMath.dragScale(y, thresholds) * currentEntryScale(photoPage.key)
        val dropTarget = target ?: defaultDropTarget
        if (kind == ExitKind.Up) {
            val flight = ExitFlight(
                page = photoPage,
                kind = kind,
                startY = y,
                startScale = startScale,
                startSaturation = ReviewGestureMath.dragSaturation(y, thresholds),
                startBrightness = ReviewGestureMath.dragBrightness(y, thresholds) * currentEntryBrightness(photoPage.key),
                target = trashTarget(),
                rise = 0f,
            )
            flights.add(flight)
            scope.launch {
                flight.progress.animateTo(1f, tween(MotionDurations.EXIT_MAIN_MAX, easing = LinearEasing))
                flight.mainDone = true
                releaseExitPin(flight.page.key)
                flights.remove(flight)
            }
        } else {
            startDockFlight(photoPage, dropTarget, slotIndex, y, startX, startScale)
        }
        if (playbackPinIsHorizontal && playbackPinnedKey != photoPage.key) {
            playbackPinnedKey = null
            playbackPinIsHorizontal = false
        }
        if (playbackPinnedKey == null) {
            playbackPinnedKey = photoPage.key
            playbackPinIsHorizontal = false
        }
        playbackSettled = false
        releaseCueUp = kind == ExitKind.Up
        releaseCueTint = DockTint.of(dropTarget)
        scope.launch {
            releaseCue.snapTo(1f)
            releaseCue.animateTo(0f, tween(MotionDurations.RELEASE_CUE_FADE, easing = LinearEasing))
        }
        val newKey = if (kind == ExitKind.Down && target != null && onDropTarget != null) {
            onDropTarget?.invoke(photoPage.photo.id, target)
        } else {
            onSwipe(release, photoPage.photo.id)
        }
        dxSettleJob?.cancel()
        dxSettleJob = null
        verticalDxSettleJob?.cancel()
        verticalDxSettleJob = null
        dy = 0f
        dx = 0f
        verticalDx = 0f
        rawDx = 0f
        axis = DragAxis.None
        dockUnlocked = false
        pastThreshold = false
        scope.launch { pastAnim.snapTo(0f) }
        resetZoom()
        // 小结 key 以 s 开头。快滑时它可能还不在舞台列表里，先插到当前页后面，避免 currentIndex 变成 -1。
        if (newKey != null && !pages.any { it.key == newKey } && newKey.startsWith("s")) {
            val summary = ReviewPage.Summary(newKey.removePrefix("s"))
            val at = currentIndex
            val inserted = pages.toMutableList()
            if (at >= 0) inserted.add(at + 1, summary) else inserted.add(summary)
            pages = inserted
        }
        currentKey = newKey
        if (newKey != null) {
            startEntry(newKey)
            noteCurrentDay(tick = true)
        }
        scope.launch { chromeAlpha.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) }
    }

    /**
     * 下滑：照片从松手的位置和大小起飞，缩成小相纸落进托盘第 [slotIndex] 格；托盘停在这一格等它塞进去。
     * 这一页没铺满时，环境光留在舞台里原地淡掉。
     */
    private fun startDockFlight(
        photoPage: ReviewPage.Photo,
        target: ReviewDropTarget,
        slotIndex: Int,
        y: Float,
        startX: Float,
        startScale: Float,
    ) {
        val photo = photoPage.photo
        val targets = dockTargets.ifEmpty { listOf(target) }
        val slot = slotIndex.coerceIn(0, targets.size - 1)
        val fit = ReviewGestureMath.fitSize(photo.width, photo.height, width, height)
        val fullBleed = fit.width >= width - 1f && fit.height >= height - 1f
        val path = DockFlightPath(
            startCenter = Offset(width / 2f + startX, height / 2f + y),
            startSize = androidx.compose.ui.geometry.Size(fit.width * startScale, fit.height * startScale),
            startCorner = if (fullBleed) liftCornerPx * ReviewGestureMath.cueProgress(y, thresholds) * startScale else 0f,
            geometry = dockGeometry(targets.size),
            slot = slot,
            landing = DockTint.landing(target),
            density = densityValue,
        )
        dockLandings[photoPage.key] = Offset(path.hoverCenter.x - width / 2f, path.hoverCenter.y - height / 2f) to
            path.endSize.width / fit.width.coerceAtLeast(1f)
        val flight = DockFlight(photoPage, path, fit, trails = DockTint.of(target) == DockTint.Amber)
        dockFlights.add(flight)
        dockHold = DockHold(slot, targets, flight)
        if (hasAmbient(photo)) {
            val ambient = ExitFlight(
                page = photoPage,
                kind = ExitKind.Down,
                startY = y,
                startScale = startScale,
                startSaturation = 1f,
                startBrightness = currentEntryBrightness(photoPage.key),
                target = Offset.Zero,
                rise = 0f,
                startX = startX,
            )
            flights.add(ambient)
            scope.launch {
                ambient.progress.animateTo(1f, tween(MotionDurations.EXIT_MAIN_MAX, easing = LinearEasing))
                ambient.mainDone = true
                flights.remove(ambient)
            }
        }
        scope.launch {
            flight.progress.animateTo(1f, tween(MotionDurations.EXIT_MAIN_MAX, easing = LinearEasing))
            releaseExitPin(photoPage.key)
            if (flight.trails) {
                val tail = DockFlightPath.TRAIL_TAIL
                flight.progress.animateTo(1f + tail, tween((MotionDurations.EXIT_MAIN_MAX * tail).roundToInt(), easing = LinearEasing))
            }
            dockFlights.remove(flight)
            if (dockHold?.owner === flight) dockHold = null
        }
    }

    private fun releaseExitPin(key: String) {
        if (playbackPinnedKey == key) {
            playbackPinnedKey = null
            playbackPinIsHorizontal = false
            markPlaybackIdle()
        }
    }

    /** 顶栏 / 渐变 / 元信息回到不透明（已在还原或已是 1 时不重启动画）。 */
    private fun restoreChrome() {
        if (chromeAlpha.targetValue == 1f && chromeAlpha.value == 1f) return
        if (chromeAlpha.isRunning && chromeAlpha.targetValue == 1f) return
        scope.launch { chromeAlpha.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) }
    }

    /** 撤回：照片从去处飞回，原当前页退后压暗让位。 */
    fun undo(page: ReviewPage, kind: ExitKind) {
        val key = page.key
        pinned = page
        settleJob?.cancel()
        pendingCommitKey = null
        playbackPinnedKey = null
        playbackPinIsHorizontal = false
        playbackSettled = false
        flights.removeAll { it.page.key == key }
        dockFlights.removeAll { it.page.key == key }
        if (dockHold?.owner?.page?.key == key) dockHold = null
        dxSettleJob?.cancel()
        dxSettleJob = null
        verticalDxSettleJob?.cancel()
        verticalDxSettleJob = null
        dockUnlocked = false
        val recede = currentKey
        val (from, fromScale) = when (kind) {
            ExitKind.Up -> trashTarget() to ExitPath.EXIT_END_SCALE
            // 撤回条比舞台活得久（旋转屏幕会重建舞台）：没记下落点就按默认袋那一格的袋口算
            ExitKind.Down -> dockLandings[key] ?: defaultLanding(page)
        }
        val flight = UndoFlight(key, kind, from, fromScale, recede)
        undoFlight = flight
        currentKey = key
        dx = 0f
        dy = 0f
        rawDx = 0f
        axis = DragAxis.None
        resetZoom()
        entryKey = null
        noteCurrentDay(tick = false)
        restoreChrome()
        scope.launch {
            flight.progress.animateTo(1f, tween(MotionDurations.LONG, easing = LinearEasing))
            if (undoFlight === flight) undoFlight = null
            markPlaybackIdle()
        }
    }

    private fun defaultLanding(page: ReviewPage): Pair<Offset, Float> {
        val photo = (page as? ReviewPage.Photo)?.photo
        val fit = ReviewGestureMath.fitSize(photo?.width, photo?.height, width, height)
        val geometry = dockGeometry(dockTargets.size.coerceAtLeast(1))
        val c = geometry.liftedCenter(resolveDefaultDockIndex())
        val scale = DockFlightPath.PRINT_SIDE * densityValue / maxOf(1f, maxOf(fit.width, fit.height))
        return Offset(c.x - width / 2f, c.y - height / 2f) to scale
    }

    /** 面板选完相册直接归档当前张时，复用同一套下滑入袋离场动画。 */
    fun fileCurrentFromPicker(target: ReviewDropTarget): Boolean {
        val photo = currentPage as? ReviewPage.Photo ?: return false
        if (dragging || !verticalEnabled()) return false
        // 面板里选的相册不一定在托盘那 3 只袋子里：不在就落进最后的「更多」那一格
        val idx = dockTargets.indexOfFirst { sameDropTarget(it, target) }.takeIf { it >= 0 } ?: dockTargets.lastIndex.coerceAtLeast(0)
        trigger(photo, VerticalRelease.Down, 0f, target = target, slotIndex = idx)
        return true
    }

    /**
     * TalkBack 自定义操作「移入垃圾桶 / 收入默认袋」：与上下滑过阈值松手走同一条路径（离场动画 + 同一个回调）。
     * 返回是否执行。
     */
    fun accessibilitySwipe(up: Boolean): Boolean {
        val photo = currentPage as? ReviewPage.Photo ?: return false
        if (dragging || !verticalEnabled()) return false
        if (up) {
            trigger(photo, VerticalRelease.Up, 0f)
        } else {
            val idx = resolveDefaultDockIndex()
            trigger(photo, VerticalRelease.Down, 0f, target = defaultDropTarget, slotIndex = idx)
        }
        return true
    }

    /** TalkBack「上一张」：与右滑一样走翻页动画。 */
    fun goPrevious() {
        if (previousPage == null || pendingCommitKey != null) return
        onDetailsDismiss()
        axis = DragAxis.Horizontal
        releaseHorizontal(thresholds.horizontalFlingVelocity * 2f, dir = 1)
    }

    /** 小结「下一天」：与左滑一样走翻页动画。 */
    fun goNext() {
        if (nextPage == null || pendingCommitKey != null) return
        onDetailsDismiss()
        axis = DragAxis.Horizontal
        // 静止时 dx = 0，按位移推不出方向，直接指定去下一页
        releaseHorizontal(-thresholds.horizontalFlingVelocity * 2f, dir = -1)
    }

    private fun releaseSummaryBounce(vy: Float) {
        rawBounce = 0f
        bounceBase = 0f
        if (summaryBounce == 0f) return
        bounceJob = scope.launch {
            val a = Animatable(summaryBounce)
            a.animateTo(0f, MotionSprings.Settle.spec(), initialVelocity = vy) { summaryBounce = value }
        }
    }

    private fun settleDx() {
        dxSettleJob?.cancel()
        dxSettleJob = scope.launch {
            val a = Animatable(dx)
            a.animateTo(0f, MotionSprings.Settle.spec()) { dx = value }
            clearHorizontalPlaybackPin()
        }
    }

    private fun settleVerticalDx() {
        verticalDxSettleJob?.cancel()
        if (verticalDx == 0f) return
        verticalDxSettleJob = scope.launch {
            val a = Animatable(verticalDx)
            a.animateTo(0f, MotionSprings.Settle.spec()) { verticalDx = value }
        }
    }

    private fun settleBack(vx: Float, vy: Float) {
        dxSettleJob?.cancel()
        dxSettleJob = null
        verticalDxSettleJob?.cancel()
        verticalDxSettleJob = null
        dockUnlocked = false
        settleJob = scope.launch {
            launch {
                val a = Animatable(dx)
                a.animateTo(0f, MotionSprings.Settle.spec(), initialVelocity = vx) { dx = value }
                rawDx = 0f
            }
            launch {
                val a = Animatable(dy)
                a.animateTo(0f, MotionSprings.Settle.spec(), initialVelocity = vy) { dy = value }
            }
            launch {
                if (verticalDx != 0f) {
                    val a = Animatable(verticalDx)
                    a.animateTo(0f, MotionSprings.Settle.spec()) { verticalDx = value }
                }
            }
        }.also { job ->
            job.invokeOnCompletion { cause ->
                if (!dragging) axis = DragAxis.None
                if (cause == null) clearHorizontalPlaybackPin()
                markPlaybackIdle()
            }
        }
        // 顶栏等的还原不挂在 settleJob 下：回弹中再次按下会取消 settleJob，挂在下面会让它们停在半透明 / 全透明
        restoreChrome()
    }

    private fun isListed(key: String): Boolean = pages.any { it.key == key }

    private fun commit(key: String) {
        currentKey = key
        resetZoom()
        noteCurrentDay(tick = true)
        onSettled(key)
        markPlaybackIdle()
    }

    /** 上一次作为「当前」的照片所在日期；小结插页不改变它。 */
    private var lastPhotoDay: String? = null

    /**
     * 跨天 CLOCK_TICK：每当一张与上一张「当前照片」不同日期的照片成为当前页时恰好触发一次。
     * 经过小结插页（照片 → 小结 → 下一天照片）也算一次跨天，在落到下一天照片时触发。
     * 进入会话的第一张、撤回飞回只同步日期，不触发。
     */
    fun noteCurrentDay(tick: Boolean) {
        val photo = (currentPage as? ReviewPage.Photo)?.photo ?: return
        val day = photo.dateGroup
        val previous = lastPhotoDay
        lastPhotoDay = day
        if (tick && previous != null && previous != day) {
            com.winters.cleanphotos.core.util.ReviewTrace.log("dayTick", "from" to previous, "to" to day, "key" to currentKey)
            onDayChanged()
        }
    }

    private fun startEntry(key: String) {
        entryJob?.cancel()
        entryKey = key
        entryJob = scope.launch {
            entryScale.snapTo(DevelopProfiles.REVIEW_NEXT_SCALE_FROM)
            entryBrightness.snapTo(BENEATH_BRIGHTNESS)
            val t0 = android.os.SystemClock.uptimeMillis()
            com.winters.cleanphotos.core.util.ReviewTrace.log(
                "entryStart", "key" to key, "brightness" to entryBrightness.value, "scale" to entryScale.value,
            )
            val s = launch { entryScale.animateTo(1f, MotionSprings.Settle.spec()) }
            val b = launch { entryBrightness.animateTo(1f, tween(ENTRY_TWEEN_MS, easing = MotionEasings.Develop)) }
            b.join()
            com.winters.cleanphotos.core.util.ReviewTrace.log("entryBrightnessDone", "key" to key, "ms" to android.os.SystemClock.uptimeMillis() - t0)
            s.join()
            com.winters.cleanphotos.core.util.ReviewTrace.log("entryScaleDone", "key" to key, "ms" to android.os.SystemClock.uptimeMillis() - t0)
        }
    }

    fun currentEntryScale(key: String): Float = if (key == entryKey) entryScale.value else 1f
    fun currentEntryBrightness(key: String): Float = if (key == entryKey) entryBrightness.value else 1f

    private fun resetZoom() {
        zoomJob?.cancel()
        zoom = 1f
        rawZoom = 1f
        zoomOffset = Offset.Zero
    }

    private fun animateZoom(targetZoom: Float, targetOffset: Offset, spring: com.winters.cleanphotos.core.design.SpringToken) {
        zoomJob?.cancel()
        val fromZoom = zoom
        val fromOffset = zoomOffset
        zoomJob = scope.launch {
            val a = Animatable(0f)
            a.animateTo(1f, spring.spec()) {
                zoom = fromZoom + (targetZoom - fromZoom) * value
                zoomOffset = fromOffset + (targetOffset - fromOffset) * value
            }
        }
    }

    private fun clampZoomOffset(offset: Offset, z: Float): Offset {
        if (z <= 1f) return Offset.Zero
        // 按照片实际显示的大小算：放大后没超出屏幕的那一轴不能拖，超出的拖到照片边缘为止（不拖出上下环境光）
        val photo = (currentPage as? ReviewPage.Photo)?.photo
        val fit = ReviewGestureMath.fitSize(photo?.width, photo?.height, width, height)
        val maxX = maxOf(0f, (fit.width * z - width) / 2f)
        val maxY = maxOf(0f, (fit.height * z - height) / 2f)
        return Offset(offset.x.coerceIn(-maxX, maxX), offset.y.coerceIn(-maxY, maxY))
    }

    companion object {
        /** 实心 pop 1.14 过冲。 */
        const val POP_OVERSHOOT = 1.14f
        private const val PINCH_RAW_MIN = 0.1f
        /** 决定 7：下一张垫在下面的亮度（≥ 0.6）。 */
        const val BENEATH_BRIGHTNESS = 0.6f
        /**
         * 下一张出场亮度动画时长：≤ 280ms 是「屏幕上看到的」上限。动画从下一帧才开始推进，
         * 实测墙钟会多出约 1 帧，所以这里留出 1 帧（280 − 16）。
         */
        const val ENTRY_TWEEN_MS = 264
        /** 收藏上冲距离 = 松手速度 × 0.04s，限制在 1–3 个最小甩动位移（24–72dp）。 */
        const val RISE_PER_VELOCITY = 0.04f
        const val RISE_MIN = 1f
        const val RISE_MAX = 3f
        /** 下滑横移切袋时照片跟手微移比例（柔和提示横移方向，不拉飞出屏）。 */
        const val VERTICAL_DX_FOLLOW = 0.24f
    }
}
