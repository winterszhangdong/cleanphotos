package com.winters.cleanphotos.core.design

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.spring
import androidx.compose.ui.unit.dp

/**
 * 全局 Motion token，数值与 docs/ui-design.md 2.4 一致，
 * 并叠加 docs/ui-design.md 第 1 节用户最终决定。页面里禁止手写动画数字。
 */
object MotionDurations {
    /** 按压、控件淡出。 */
    const val MICRO = 100
    /** 图标切换、文案切换；跨天进度条交叉淡入（决定 1）。 */
    const val SHORT = 150
    /** 进度格、撤回条、导航文字色。 */
    const val MEDIUM = 280
    /** 共享元素、飞入导航。 */
    const val LONG = 450
    /** 松手后提示圆钮与琥珀光淡出（3800ms × 7%）。 */
    const val RELEASE_CUE_FADE = 266
    /** 收回：大图缩回格子 400ms；返回时控件先 MICRO 淡出。 */
    const val PHOTO_COLLAPSE = 400
    /** 显影。 */
    const val DEVELOP = 600
    /** 分批出现的步长。 */
    const val STAGGER = 40
    /** 分批最多步数。 */
    const val STAGGER_MAX_STEPS = 12

    // —— 具名时长（不在五档内，按原值集中定义） ——
    /** 菜单缩放 0.92→1 + 淡入。 */
    const val MENU = 180
    /** 拖动开始后返回 / 日期 / 进度条淡出窗口。 */
    const val CHROME_FADE_ON_DRAG = 80
    /** 多选选中格弹性缩放（决定 8）。 */
    const val SELECT_POP = 160
    /** 撤回条收起。 */
    const val UNDO_BAR_EXIT = 200
    /** 撤回倒计时。 */
    const val UNDO_COUNTDOWN = 4000
    /** 进度当前格呼吸周期。 */
    const val PROGRESS_BREATH = 1600
    /** 骨架呼吸周期、相邻错开。 */
    const val SKELETON_BREATH = 2400
    const val SKELETON_STAGGER = 200
    /** 首次教学每段。 */
    const val TUTORIAL_SEGMENT = 2400
    /** 空状态周期 / 上推 / 停留 / 回落。 */
    const val EMPTY_CYCLE = 3600
    const val EMPTY_PUSH = 440
    const val EMPTY_HOLD = 900
    const val EMPTY_DROP = 680
    /** 晾片摆动周期。 */
    const val CLOTHESLINE_SWING = 4000
    /** 清空溶解每格 / 步长 / 数字归零。 */
    const val DISSOLVE_ITEM = 380
    const val DISSOLVE_STAGGER = 60
    const val DISSOLVE_COUNT_TO_ZERO = 900
    /** 最后一格溶解完 160ms 后空状态升起（T = 6800：最后一格 3676 + 380 → 空状态 62% = 4216）。 */
    const val DISSOLVE_EMPTY_DELAY = 160
    /** interaction.md：收藏 / 移走离场主体位移上限。 */
    const val EXIT_MAIN_MAX = 250
    /** 翻页或离场落定后再开播，快滑中途不起播。 */
    const val PLAYBACK_START_DELAY = 250
    /** 决定 9：共享元素 0–80 按下，80–400 放大，400–520 控件淡入。 */
    const val SHARED_PRESS = 80
    const val SHARED_EXPAND_END = 400
    const val SHARED_CHROME_END = 520
    /** 80–400ms 放大段（settle 弹簧在这段内走完并收住）。 */
    const val SHARED_EXPAND = SHARED_EXPAND_END - SHARED_PRESS
    /** 400–520ms 控件淡入。 */
    const val SHARED_CHROME_FADE = SHARED_CHROME_END - SHARED_EXPAND_END

    /** 日期滑块松手后还留着，方便按住再拖。 */
    const val SCRUBBER_HOLD = 900
    /** 排序：点击后 50ms 图标开始转 180°（落定弹簧），重排每格步长 14ms（落定弹簧）。 */
    const val SORT_ICON_DELAY = 50
    const val REORDER_STAGGER = 14
    /** 排序提示：点击后 8ms 出现，224ms 减速淡入上移 6dp，停留到 1296ms，224ms 淡出（T = 5600 的 43% → 47% → 66% → 70%）。 */
    const val SORT_TOAST_IN = 224
    const val SORT_TOAST_HOLD = 1064
    const val SORT_TOAST_OUT = 224
    /** 「随机一天」进入清理页时顶栏日期轻露时长（ms）。 */
    const val RANDOM_DAY_DATE_PEEK = 2000
}

object MotionEasings {
    /** 标准 0.2, 0, 0, 1。 */
    val Standard: Easing = CubicBezierEasing(0.2f, 0f, 0f, 1f)
    /** 减速进入 0.05, 0.7, 0.1, 1。 */
    val Decelerate: Easing = CubicBezierEasing(0.05f, 0.7f, 0.1f, 1f)
    /** 加速离场 0.3, 0, 0.8, 0.15。 */
    val Accelerate: Easing = CubicBezierEasing(0.3f, 0f, 0.8f, 0.15f)
    /** 显影 0.45, 0, 0.2, 1。 */
    val Develop: Easing = CubicBezierEasing(0.45f, 0f, 0.2f, 1f)
    /** --ease-out 0.2, 0.8, 0.2, 1（用于教学光点）。 */
    val DraftEaseOut: Easing = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)
    /** 数字滚动：1 − (1 − t)³（三次减速），用于清空时「可释放」归零、小结数字。 */
    val CountDecelerate: Easing = Easing { t -> 1f - (1f - t) * (1f - t) * (1f - t) }
}

object MotionScales {
    /** 菜单和中心播放键出现时的起始缩放。 */
    const val REVEAL = 0.92f
}

/** 弹簧参数，mass = 1。 */
/** 弹簧「收住」的判定：剩余幅度 0.1%。 */
private const val SETTLE_EPSILON = 0.001f

data class SpringToken(val dampingRatio: Float, val stiffness: Float) {
    fun <T> spec(visibilityThreshold: T? = null): SpringSpec<T> =
        spring(dampingRatio = dampingRatio, stiffness = stiffness, visibilityThreshold = visibilityThreshold)

    /**
     * 从 0 到 1、初速 0 的弹簧在 ms 时刻的值（mass = 1，解析解）。用于一条时间轴派生多段弹簧，
     * 与 spec() 跑出来的曲线一致，不必为每段各开一个 Animatable。
     */
    /**
     * 把这条弹簧从起步到收住（包络衰减到 [SETTLE_EPSILON]）的整段曲线压进一个定长时间窗，当 Easing 用：
     * 形状（含轻微过冲）与弹簧一致，但保证在给定时长内准确结束。用于必须在固定窗口里收住的弹簧（决定 9：80–400ms）。
     */
    fun asEasing(): Easing {
        val span = settleMs()
        val end = valueAt(span)
        return Easing { f -> if (f >= 1f) 1f else valueAt(f * span) / end }
    }

    /** 包络 e^(-ζωt) 衰减到 [SETTLE_EPSILON] 的时刻（ms）。 */
    fun settleMs(): Float {
        val decay = minOf(dampingRatio, 1f) * kotlin.math.sqrt(stiffness)
        return (kotlin.math.ln(1f / SETTLE_EPSILON) / decay) * 1000f
    }

    fun valueAt(ms: Float): Float {
        if (ms <= 0f) return 0f
        val t = ms / 1000f
        val w = kotlin.math.sqrt(stiffness)
        val z = dampingRatio
        return if (z < 1f) {
            val wd = w * kotlin.math.sqrt(1f - z * z)
            1f - kotlin.math.exp(-z * w * t) * (kotlin.math.cos(wd * t) + z * w / wd * kotlin.math.sin(wd * t))
        } else {
            1f - kotlin.math.exp(-w * t) * (1f + w * t)
        }
    }
}

object MotionSprings {
    /** 利落 1.0 / 1500：左右切换落位、按下回弹。 */
    val Snappy = SpringToken(1.0f, 1500f)
    /** 落定 0.75 / 400：拖动回弹、下一张、导航条、重排、共享元素收尾。 */
    val Settle = SpringToken(0.75f, 400f)
    /** 弹跳 0.5 / 400：勾选 pop、缩放越界回弹。 */
    val Bouncy = SpringToken(0.5f, 400f)
    /** 舒缓 0.85 / 200：小结、对话框。 */
    val Gentle = SpringToken(0.85f, 200f)
}

/** 显影通道参数：从 start 到 1，在 [startMs, endMs] 窗口内按显影曲线变化。 */
data class DevelopChannel(val start: Float, val startMs: Int, val endMs: Int)

data class DevelopProfile(
    val durationMs: Int,
    val brightness: DevelopChannel,
    val contrast: DevelopChannel,
    val saturation: DevelopChannel,
    val scaleFrom: Float,
    val easing: Easing,
    /** API 33+ 颗粒起始透明度；0 表示该档不加颗粒。 */
    val grainFrom: Float,
)

object DevelopProfiles {
    /** 单张显影：亮度 0.06（0–500）、反差 0.55（80–600）、饱和 0（200–600），scale 1.035，颗粒 0.55。 */
    val Single = DevelopProfile(
        durationMs = MotionDurations.DEVELOP,
        brightness = DevelopChannel(0.06f, 0, 500),
        contrast = DevelopChannel(0.55f, 80, 600),
        saturation = DevelopChannel(0f, 200, 600),
        scaleFrom = 1.035f,
        easing = MotionEasings.Develop,
        grainFrom = 0.55f,
    )

    /** 加载后显影：亮度 0、反差 0.6、饱和 0，320ms 减速曲线，同一行 40ms 错开。 */
    val Loading = DevelopProfile(
        durationMs = 320,
        brightness = DevelopChannel(0f, 0, 320),
        contrast = DevelopChannel(0.6f, 0, 320),
        saturation = DevelopChannel(0f, 0, 320),
        scaleFrom = 1f,
        easing = MotionEasings.Decelerate,
        grainFrom = 0f,
    )
    const val LOADING_ROW_STAGGER = MotionDurations.STAGGER

    /** 网格首屏：单格 520ms，步长 55ms（行 + 列），最多 12 步，显影曲线。起点沿用原规格的 0.08 / 0.6 / 0。 */
    val GridFirstScreen = DevelopProfile(
        durationMs = 520,
        brightness = DevelopChannel(0.08f, 0, 520),
        contrast = DevelopChannel(0.6f, 0, 520),
        saturation = DevelopChannel(0f, 0, 520),
        scaleFrom = 1f,
        easing = MotionEasings.Develop,
        grainFrom = 0f,
    )
    const val GRID_STAGGER = 55
    const val GRID_MAX_STEPS = MotionDurations.STAGGER_MAX_STEPS

    /** 决定 7：清理页操作后下一张出场，起始亮度 ≥ 0.6、时长 ≤ 280ms，配合 0.94→1 的落定弹簧。 */
    val ReviewNext = DevelopProfile(
        durationMs = MotionDurations.MEDIUM,
        brightness = DevelopChannel(0.6f, 0, MotionDurations.MEDIUM),
        contrast = DevelopChannel(0.85f, 0, MotionDurations.MEDIUM),
        saturation = DevelopChannel(0.6f, 0, MotionDurations.MEDIUM),
        scaleFrom = 1f,
        easing = MotionEasings.Develop,
        grainFrom = 0f,
    )
    const val REVIEW_NEXT_SCALE_FROM = 0.94f
}

/** 清理页手势阈值（interaction.md「滑动手感硬性要求」）。 */
object GestureTokens {
    /** 垂直触发阈值 120dp；横屏按短边算。 */
    val VerticalThreshold = 120.dp
    /** 缩放 / 压暗 / 去色的封顶距离。 */
    val EffectCapDistance = 170.dp
    /** 甩动触发：垂直速度阈值与最小位移（用户要求快速一甩也触发；数值为本次定义，见报告）。 */
    const val VERTICAL_FLING_VELOCITY_DP = 1000f
    val MinFlingDistance = 24.dp
    /** 下滑收入底片袋：托盘浮现阈值（24dp），未到此深度前不累计横向选袋意图。 */
    const val DOCK_ACTIVATION_DP = 24f
    /** 解锁选袋后的取消回推高度（8dp）：低于托盘浮现阈值，避免横扫拇指轻微上弧误收托盘；推回此处以内收起托盘并取消提交。 */
    const val DOCK_CANCEL_DP = 8f
    /** 下滑直滑保护锥斜率：每往下拉 1dp 允许 0.35dp（约 19.3°）的拇指自然弧线漂移，不计入切袋意图。 */
    const val DOCK_STRAIGHT_CONE_SLOPE = 0.35f
    /** 在直滑保护锥内继续下拉时，既有少量横向意图朝 0 衰减的比例，防止偶发抖动累积成误切。 */
    const val DOCK_INTENT_DECAY = 0.5f
    /** 突破默认袋锁定所需的净横向意图位移（恒定值，靠屏幕边缘起手也不压缩）。 */
    const val DOCK_UNLOCK_DP = 36f
    /** 解锁进入选袋态后，手边有余量时每格的横移步长。 */
    const val DOCK_STEP_DP = 46f
    /** 解锁后靠屏幕边缘时步长压缩的下限，避免贴边连跳多格。 */
    const val DOCK_MIN_STEP_DP = 24f
    /** 解锁后每格边界的回滞比例（占单格步长，避免在格界来回抖动）。 */
    const val DOCK_HYSTERESIS_FRACTION = 0.18f
    /** 解锁后计算靠边剩余步长时保留的屏幕左右安全边距。 */
    const val DOCK_EDGE_MARGIN_DP = 20f
    /** 水平翻页：屏宽 12%，48–96dp；甩动 600dp/s。 */
    const val HORIZONTAL_THRESHOLD_FRACTION = 0.12f
    val HorizontalThresholdMin = 48.dp
    val HorizontalThresholdMax = 96.dp
    const val HORIZONTAL_FLING_VELOCITY_DP = 600f
    /** 方向判定主轴比例。 */
    const val DIRECTION_RATIO = 1.2f
    /** 网格多选免长按横划启动：水平位移比例（|dx| ≥ |dy| × 1.5）与最小起手位移。 */
    const val DRAG_SELECT_HORIZONTAL_RATIO = 1.5f
    val DragSelectSlop = 10.dp
    /** 会话首尾阻尼：L = 屏宽 × 0.3，系数 0.55。 */
    const val EDGE_RESISTANCE_LENGTH_FRACTION = 0.3f
    const val EDGE_RESISTANCE_FACTOR = 0.55f
    /** 决定 3：拖动缩放到 0.9，下滑饱和到 0.35、亮度到 0.55。清理页用，相似对比页不借用。 */
    const val DRAG_MIN_SCALE = 0.9f
    const val DRAG_MIN_SATURATION = 0.35f
    const val DRAG_MIN_BRIGHTNESS = 0.55f
    /** 相似对比页按住下滑时，大图亮度收到这里。饱和度保持 1。 */
    const val SIMILAR_DRAG_MIN_BRIGHTNESS = 0.82f
    /** 左右翻页进入页亮度起点。 */
    const val PAGE_ENTER_BRIGHTNESS = 0.7f
    /** 缩放范围。 */
    const val ZOOM_MIN = 0.8f
    const val ZOOM_REST_MIN = 1f
    const val ZOOM_MAX = 3f
    const val DOUBLE_TAP_SCALE = 2f

    /** 「随机一天」封皮胶片舞台手势与动效参数。 */
    val CoverTouchSlop = 10.dp
    val CoverSwipeThreshold = 56.dp
    const val COVER_SWIPE_FLING_VELOCITY_DP = 500f
    const val COVER_DIRECTION_RATIO = 0.7f
    const val COVER_EDGE_RESISTANCE_FRACTION = 0.18f
    val CoverLeftEdgeGuard = 24.dp
    const val COVER_STRIP_REST_TILT = -1.6f
    const val COVER_STRIP_DRAG_TILT = 2.2f
    const val COVER_STRIP_SHIFT_FRACTION = 0.52f
    const val COVER_GLOW_SATURATION = 1.25f
    const val COVER_GLOW_BRIGHTNESS = 0.36f
    const val COVER_BACKLIGHT_ALPHA = 0.08f
    const val REVIEW_DATE_PEEK_ALPHA = 0.72f

    /** 缩小到 1× 以下继续给阻尼，渐近到 ZOOM_MIN（0.8）；1× 处斜率为 1，不跳。 */
    fun pinchResistance(raw: Float): Float {
        if (raw >= ZOOM_REST_MIN) return raw
        val room = ZOOM_REST_MIN - ZOOM_MIN
        val x = (ZOOM_REST_MIN - raw) / room
        return ZOOM_REST_MIN - room * (1f - 1f / (x + 1f))
    }

    /** 阻尼：offset = L·(1 − 1/(d·0.55/L + 1))。 */
    fun edgeResistance(distance: Float, length: Float): Float {
        require(length > 0f)
        val sign = if (distance < 0f) -1f else 1f
        val d = kotlin.math.abs(distance)
        return sign * length * (1f - 1f / (d * EDGE_RESISTANCE_FACTOR / length + 1f))
    }
}

/**
 * 印样表装袋（docs/ui-design.md 3.20）。时长和曲线仍走上面的五档与弹簧，这里只放装袋专用的具名值。
 */
object FilingMotion {
    /** 油性笔一笔画圈（减速进入）；擦掉反向走 SHORT。 */
    const val PEN_STROKE = 220
    /** 拖着照片叠停在袋子上这么久，袋子自己打开。 */
    const val ENVELOPE_DWELL = 400
    /** 收叠：从胶片里起飞到叠好（落定弹簧在这段内收住，每张错开 STAGGER）。 */
    const val GATHER = 360
    /** 叠好后停一下再入袋。 */
    const val STACK_HOLD = 80
    /** 授权通过到封口合上、计数开始滚：GATHER + STACK_HOLD + MEDIUM（入袋）+ SHORT（合盖）+ 收尾。 */
    const val TOTAL = 1100
    /** 拿起：圈中的照片从各自格子浮起（放大一点、影子变深）收到手指下成一叠，减速进入。 */
    const val PICK_UP = 240
    /** 在袋子外松手（或授权被拒）：照片叠散开，每张落回自己的格子，标准曲线。 */
    const val PUT_BACK = MotionDurations.MEDIUM
    /** 拿起 / 落回途中每张错开的步长和最多步数（多于这些张的同时走）。 */
    const val LIFT_STAGGER = 20
    const val LIFT_STAGGER_STEPS = 4
    /** 拿起途中浮起的最大放大量（sin 曲线，起止都是 0）和额外影子。 */
    const val LIFT_POP = 0.08f
    val LiftShadow = 10.dp
    /** 落回最后这一段，格子里的原图和飞回的小相片交叉淡入。 */
    const val LAND_HANDOFF = 0.2f
    /** 封口合上后停一下再翻开，露角换成装完之后这个相册按拍摄时间最新的一张。 */
    const val FLAP_REOPEN_DELAY = 300

    /** 照片叠：缩放、后仰 16°、三张的扇形角度。 */
    const val STACK_SCALE = 0.66f
    const val STACK_TILT = 16f
    val STACK_ROTATIONS = floatArrayOf(-8f, 4f, 12f)
    /** 入袋时缩到袋口宽度。 */
    const val MOUTH_SCALE = 0.32f
    /** 3D 透视距离（cameraDistance，按 dp 乘密度）。 */
    const val CAMERA_DISTANCE = 12f

    /** 袋子朝手指倾斜。 */
    const val LEAN_TILT_X = 12f
    const val LEAN_TILT_Y_MAX = 8f
    val LeanLift = 8.dp
    const val LEAN_SCALE = 1.04f
    /** 其它袋子压暗。 */
    const val DIM_OTHERS = 0.42f
    /** 合盖时袋子被压下去。 */
    val FlapBump = 3.dp

    /** 悬停打开：最近 3 张扇形 ±14°；长按偷看：最近 5 张 ±18°、袋子上浮 10dp 放大 1.06。 */
    const val HOVER_FAN_DEG = 14f
    const val PEEK_FAN_DEG = 18f
    val PeekLift = 10.dp
    const val PEEK_SCALE = 1.06f

    /** 进入印样表：胶片从左滑入 28dp，带 -1.2° 转到摆角；每条之间 ±0.5° 的手摆偏差。 */
    val StripEnterShift = 28.dp
    const val STRIP_ENTER_TILT = -1.2f
    val STRIP_SKEW = floatArrayOf(0f, 0.5f, -0.4f, 0.3f)

    /** 拖动时照片叠浮在指尖：中心在手指正上方这么多（用户 2026-10-27 真机试过后改回 1.6 的位置）。 */
    val StackLift = 36.dp

    /**
     * 名签：下沿 = min(照片叠上沿 − TagStackGap, 袋子上沿 − TagFanClear)；照片叠上沿 = 手指 − StackLift − 叠的半高（含张数角标）。
     * 高 36、宽 64–160、离屏幕边 ≥ 8；从标签 0.88 倍弹出。
     */
    val TagStackGap = 8.dp
    /** 袋子上沿往上至少这么多：让开袋口扇形滑出的照片，也让开托盘标题行的「加系统收藏」开关（48 时贴着开关，真机录屏 2026-10-27）。 */
    val TagFanClear = 60.dp
    val TagHeight = 36.dp
    val TagMinWidth = 64.dp
    val TagMaxWidth = 160.dp
    val TagMargin = 8.dp
    val TagTongueWidth = 10.dp
    val TagTongueHeight = 6.dp
    const val TAG_FROM_SCALE = 0.88f

    /** 贴边自动滚动：托盘左右 40dp（只在袋子一行上下外扩 24dp 内算）；速度见 EdgeScroll。 */
    val EdgeZone = 40.dp
    val EdgeBand = 24.dp

    /** 相册面板：高 = 屏幕 × 0.72（≤ 600dp），压暗 64%；装完翻开后 300ms 降下。 */
    const val SHEET_HEIGHT = 0.72f
    val SheetMaxHeight = 600.dp
    const val SHEET_SCRIM = 0.64f
    const val SHEET_CLOSE_DELAY = 300
    /** 面板顶部不高过状态栏下这么多（键盘弹起时）。 */
    val SheetTopClear = 56.dp
    /** 下拉面板超过这么多就关掉。 */
    val SheetDismissDrag = 96.dp
    /** 飞进面板一行：落到最上面那张相片上之后淡出、和新封面交叉的时长。 */
    const val SHEET_LAND_FADE = 120

    /** 一天冲洗完：最后一条胶片卷起（rotationY + scaleX，LONG，加速离场）。 */
    const val ROLL_ANGLE = -70f
    const val ROLL_SCALE_X = 0.16f
}
