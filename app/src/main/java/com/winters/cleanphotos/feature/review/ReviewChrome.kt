package com.winters.cleanphotos.feature.review

import com.winters.cleanphotos.core.design.plainClickable
import com.winters.cleanphotos.core.text.asString
import com.winters.cleanphotos.core.locale.currentLocale
import com.winters.cleanphotos.R
import androidx.compose.ui.res.stringResource
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow as DropShadow
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.GlassIconButton
import com.winters.cleanphotos.core.design.GlassSpecs
import com.winters.cleanphotos.core.design.LocalAnimationsEnabled
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.core.design.OdometerText
import com.winters.cleanphotos.core.design.UndoBar
import com.winters.cleanphotos.core.design.UndoCapsuleContent
import com.winters.cleanphotos.core.design.glassBlur
import com.winters.cleanphotos.core.util.DayDisplay
import com.winters.cleanphotos.core.util.DurationFormatter
import com.winters.cleanphotos.core.util.FileSizeFormatter
import com.winters.cleanphotos.domain.model.DayCellState
import com.winters.cleanphotos.domain.model.PhotoActionType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.RandomDayContext
import com.winters.cleanphotos.domain.model.ReviewScope
import com.winters.cleanphotos.domain.model.SessionDayProgress
import kotlinx.coroutines.launch

// ---------------------------------------------------------------- 进度条

/**
 * 当天进度。一格一张 2dp 高、3dp 间隔；收藏琥珀、移走退影灰·深、看过保留相纸白 78%、
 * 当前相纸白发光（1.6s 呼吸）、未处理虚线；取消收藏空心琥珀格（决定 13）；超过 40 张改连续比例条。
 * 处理一张：该格从左向右填色 280ms（标准曲线），光点 150ms 移到下一格。跨天 150ms 交叉淡入（决定 1）。
 */
@Composable
internal fun ReviewProgressBar(progress: SessionDayProgress?, modifier: Modifier = Modifier) {
    AnimatedContent(
        targetState = progress,
        transitionSpec = {
            fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) togetherWith
                fadeOut(tween(MotionDurations.SHORT, easing = MotionEasings.Standard))
        },
        modifier = modifier,
        label = "day-progress",
        contentKey = { it?.dayKey },
    ) { p ->
        if (p != null) DayCells(p.cells, p.useContinuousBar)
        else Spacer(Modifier.fillMaxWidth().height(SEG_HEIGHT))
    }
}

@Composable
private fun DayCells(cells: List<DayCellState>, continuous: Boolean) {
    val fills = remember { mutableStateMapOf<Int, Animatable<Float, AnimationVector1D>>() }
    val previous = remember { arrayOfNulls<List<DayCellState>>(1) }
    val currentIndex = cells.indexOf(DayCellState.Current)
    // 周期 T = 5200ms 计：光点转移是透明度交叉——旧格 15%→18% 线性淡出（156ms），新格 16%→20% 淡入（晚 52ms，208ms），不滑动
    var glowFrom by remember { mutableIntStateOf(-1) }
    var glowTo by remember { mutableIntStateOf(currentIndex) }
    val glowCross = remember { Animatable(GLOW_CROSS_MS) }
    LaunchedEffect(cells) {
        val old = previous[0]
        previous[0] = cells
        if (old != null && old.size == cells.size) {
            cells.forEachIndexed { i, s ->
                val was = old[i]
                if (s.isFilled() && !was.isFilled()) {
                    val a = Animatable(0f)
                    fills[i] = a
                    launch { launchFill(a) }
                }
            }
        }
    }
    LaunchedEffect(currentIndex) {
        if (currentIndex != glowTo) {
            glowFrom = glowTo
            glowTo = currentIndex
            glowCross.snapTo(0f)
            glowCross.animateTo(GLOW_CROSS_MS, tween(GLOW_CROSS_MS.toInt(), easing = LinearEasing))
        }
    }
    val animations = LocalAnimationsEnabled.current
    val breath = if (animations) {
        rememberInfiniteTransition(label = "seg-breath").animateFloat(
            initialValue = 1f, targetValue = BREATH_LOW,
            animationSpec = infiniteRepeatable(tween(MotionDurations.PROGRESS_BREATH / 2, easing = androidx.compose.animation.core.EaseInOut), RepeatMode.Reverse),
            label = "seg-breath-v",
        )
    } else null
    Canvas(Modifier.fillMaxWidth().height(SEG_HEIGHT)) {
        val gap = SEG_GAP.toPx()
        val h = size.height
        val radius = CornerRadius(h / 2f)
        if (continuous) {
            drawContinuous(cells, radius)
            return@Canvas
        }
        val n = cells.size.coerceAtLeast(1)
        val w = (size.width - gap * (n - 1)) / n
        cells.forEachIndexed { i, s ->
            val x = i * (w + gap)
            drawCell(s, Offset(x, 0f), Size(w, h), radius, fills[i]?.value ?: 1f)
        }
        val breathAlpha = breath?.value ?: 1f
        fun glow(index: Int, a: Float) {
            if (index < 0 || index >= n || a <= 0f) return
            val x = index * (w + gap)
            drawRoundRect(DarkroomColors.SegCurrentGlow, Offset(x - 2f, -2f), Size(w + 4f, h + 4f), CornerRadius(h), alpha = 0.35f * a)
            drawRoundRect(DarkroomColors.Paper, Offset(x, 0f), Size(w, h), radius, alpha = a)
        }
        val c = glowCross.value
        glow(glowFrom, breathAlpha * (1f - c / GLOW_OUT_MS).coerceIn(0f, 1f))
        glow(glowTo, breathAlpha * ((c - GLOW_IN_DELAY_MS) / GLOW_IN_MS).coerceIn(0f, 1f))
    }
}

private suspend fun launchFill(a: Animatable<Float, AnimationVector1D>) {
    a.animateTo(1f, tween(MotionDurations.MEDIUM, easing = MotionEasings.Standard))
}

private fun DayCellState.isFilled() = this != DayCellState.Current && this != DayCellState.Pending

private fun DrawScope.drawCell(s: DayCellState, at: Offset, size: Size, radius: CornerRadius, fill: Float) {
    when (s) {
        DayCellState.Pending, DayCellState.Current -> drawDashed(at, size)
        else -> {
            if (fill < 1f) drawDashed(at, size)
            val filled = Size(size.width * fill, size.height)
            when (s) {
                DayCellState.Favorited -> drawRoundRect(DarkroomColors.Amber, at, filled, radius)
                DayCellState.Trashed -> drawRoundRect(DarkroomColors.SegTrashed, at, filled, radius)
                DayCellState.Filed -> drawRoundRect(DarkroomColors.SegFiled, at, filled, radius)
                DayCellState.Kept -> drawRoundRect(DarkroomColors.SegKept, at, filled, radius)
                // 2dp 高的格子画不出「空心」：取消收藏用琥珀短虚线，和未处理的相纸白虚线区分
                DayCellState.Unfavorited -> {
                    if (fill < 1f) drawRect(DarkroomColors.Room, at, filled)
                    drawDashed(at, filled, DarkroomColors.Amber, SEG_UNFAVORITE_DASH.toPx(), SEG_UNFAVORITE_GAP.toPx())
                }
                else -> Unit
            }
        }
    }
}

/** 未处理：3px 实 / 2px 空的虚线（.segs i 的 repeating-linear-gradient）。 */
private fun DrawScope.drawDashed(at: Offset, size: Size) =
    drawDashed(at, size, DarkroomColors.SegPending, SEG_DASH.toPx(), SEG_DASH_GAP.toPx())

private fun DrawScope.drawDashed(at: Offset, size: Size, color: Color, dash: Float, gap: Float) {
    var x = 0f
    while (x < size.width) {
        drawRect(color, Offset(at.x + x, at.y), Size(minOf(dash, size.width - x), size.height))
        x += dash + gap
    }
}

private fun DrawScope.drawContinuous(cells: List<DayCellState>, radius: CornerRadius) {
    drawDashed(Offset.Zero, size)
    val per = size.width / cells.size.coerceAtLeast(1)
    cells.forEachIndexed { i, s ->
        val at = Offset(i * per, 0f)
        val cell = Size(per + 0.5f, size.height)
        if (s == DayCellState.Unfavorited) {
            drawRect(DarkroomColors.Room, at, cell)
            drawDashed(at, cell, DarkroomColors.Amber, SEG_UNFAVORITE_DASH.toPx(), SEG_UNFAVORITE_GAP.toPx())
            return@forEachIndexed
        }
        val color = when (s) {
            DayCellState.Favorited -> DarkroomColors.Amber
            DayCellState.Trashed -> DarkroomColors.SegTrashed
            DayCellState.Filed -> DarkroomColors.SegFiled
            DayCellState.Kept -> DarkroomColors.SegKept
            else -> null
        }
        if (color != null) drawRect(color, at, cell)
    }
    val c = cells.indexOf(DayCellState.Current)
    if (c >= 0) drawRoundRect(DarkroomColors.Paper, Offset(c * per - 1f, 0f), Size(per.coerceAtLeast(3f), size.height), radius)
}

// ---------------------------------------------------------------- 顶栏

/** .rv-top：40dp 玻璃返回 + 日期（里程表）+ mono 星期·时间。右上角放重播 / 换一天胶囊。 */
@Composable
internal fun ReviewTopBar(
    photo: PhotoItem?,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    showBack: Boolean = true,
    showDate: Boolean = true,
    dateAlpha: Float = 1f,
    randomDay: RandomDayContext? = null,
    end: (@Composable () -> Unit)? = null,
) {
    Box(modifier.fillMaxWidth().height(Dimens.GlassButton)) {
        if (showBack) {
            GlassIconButton(onClick = onBack, modifier = Modifier.align(Alignment.CenterStart)) {
                Icon(DarkroomIcons.Back, contentDescription = stringResource(R.string.cd_back), tint = DarkroomColors.Paper, modifier = Modifier.size(20.dp))
            }
        }
        if (showDate && photo != null) {
            val locale = currentLocale()
            val unknownDate = stringResource(R.string.date_unknown)
            Column(
                Modifier
                    .align(Alignment.Center)
                    .graphicsLayer { alpha = dateAlpha },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                val shadow = TextStyle(shadow = Shadow(Color.Black.copy(alpha = 0.4f), Offset(0f, 2.6f), 21f))
                OdometerText(
                    value = DayDisplay.reviewDayOrdinal(photo),
                    style = DarkroomText.RvDate.merge(shadow),
                    format = { epochDay ->
                        if (randomDay != null) {
                            DayDisplay.cleanDateWithYearOfEpochDay(epochDay, locale) ?: unknownDate
                        } else {
                            DayDisplay.cleanDateOfEpochDay(epochDay, locale) ?: unknownDate
                        }
                    },
                )
                Text(
                    DayDisplay.reviewMeta(photo, locale, relativeAge = randomDay?.relativeAge),
                    style = DarkroomText.RvDateMeta.merge(shadow),
                    maxLines = 1,
                    softWrap = false,
                )
            }
        }
        if (end != null) {
            Box(Modifier.align(Alignment.CenterEnd)) { end() }
        }
    }
}

/** 40dp 玻璃胶囊「🎲 换一天」（随机一天清理页详情模式右上角）。 */
@Composable
internal fun ReviewShufflePill(onClick: () -> Unit, modifier: Modifier = Modifier) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val shape = RoundedCornerShape(50)
    Row(
        modifier
            .height(Dimens.GlassButton)
            .clip(shape)
            .glassBlur(GlassSpecs.Button)
            .then(if (pressed) Modifier.background(DarkroomColors.Tray2) else Modifier)
            .border(Dimens.Hairline, DarkroomColors.GlassRim, shape)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = Dimens.PlaybackPillPadH),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Dimens.PlaybackPillGap),
    ) {
        Icon(
            imageVector = DarkroomIcons.Dice,
            contentDescription = null,
            tint = DarkroomColors.Paper,
            modifier = Modifier.size(Dimens.ReviewShuffleDice),
        )
        Text(
            text = stringResource(R.string.random_day_another),
            style = DarkroomText.Button13.copy(color = DarkroomColors.Paper, fontSize = Dimens.PlaybackPillText),
            maxLines = 1,
            softWrap = false,
        )
    }
}

/**
 * .rv-meta：文件名 · 大小。点照片后才出现，不带方向提示。
 * [includeDuration] 为 false 时不再追加时长：进度行右端已经是总时长。
 */
@Composable
internal fun ReviewMeta(
    photo: PhotoItem,
    modifier: Modifier = Modifier,
    includeDuration: Boolean = true,
) {
    val name = photo.displayName?.substringBeforeLast('.') ?: "—"
    val locale = currentLocale()
    val size = photo.size?.let { " · " + FileSizeFormatter.format(it, locale) }.orEmpty()
    val duration = if (includeDuration) {
        photo.durationMs?.let { " · " + DurationFormatter.format(it) }.orEmpty()
    } else {
        ""
    }
    Text(name + size + duration, style = DarkroomText.RvFile, maxLines = 1, modifier = modifier.fillMaxWidth())
}

/** 40dp 玻璃胶囊「压缩 / P% / 队列」（清理页顶栏右上角）。 */
@Composable
internal fun ReviewCompressPill(
    runningHere: Boolean,
    queuedHere: Boolean,
    progressPercent: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val shape = RoundedCornerShape(50)
    val label = when {
        runningHere -> stringResource(R.string.compress_progress, progressPercent)
        queuedHere -> stringResource(R.string.compress_pill_queue)
        else -> stringResource(R.string.compress_action)
    }
    Row(
        modifier
            .height(Dimens.GlassButton)
            .clip(shape)
            .glassBlur(GlassSpecs.Button)
            .then(if (pressed) Modifier.background(DarkroomColors.Tray2) else Modifier)
            .border(Dimens.Hairline, DarkroomColors.GlassRim, shape)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = Dimens.PlaybackPillPadH),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Dimens.PlaybackPillGap),
    ) {
        Icon(
            imageVector = DarkroomIcons.Compress,
            contentDescription = null,
            tint = DarkroomColors.Paper,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = label,
            style = DarkroomText.Button13.copy(color = DarkroomColors.Paper, fontSize = Dimens.PlaybackPillText),
            maxLines = 1,
            softWrap = false,
        )
    }
}

// ---------------------------------------------------------------- 过阈值提示

/**
 * 上滑移入垃圾桶的提示（纯中性退影灰 / 相纸白，无红色，不配文字）。
 * 过阈值前是进度环 + 垃圾桶图标，过阈值后在同一个圆心弹出相纸白圆徽章。
 * 下滑改为底片袋托盘 [ReviewFilingDockTray]，不再走这里。
 */
@Composable
internal fun ReviewTrashCue(state: ReviewStageState, modifier: Modifier = Modifier, released: Boolean = false) {
    val past = state.pastThreshold || released
    val icon = DarkroomIcons.Trash
    // 外层固定为徽章尺寸，进度环和徽章共用圆心，过阈值时原地弹出而不是跳位置。
    Box(modifier, contentAlignment = Alignment.TopCenter) {
        Box(Modifier.size(TRASH_BADGE), contentAlignment = Alignment.Center) {
            if (!past) {
                val ringColor = PAPER_WARM.copy(alpha = 0.34f)
                val iconColor = PAPER_WARM.copy(alpha = 0.56f)
                Box(
                    Modifier.size(TRASH_RING).drawBehind {
                        val w = 1.5.dp.toPx()
                        drawCircle(ringColor.copy(alpha = ringColor.alpha * 0.45f), radius = size.minDimension / 2f - w / 2f, style = Stroke(w))
                        val p = ReviewGestureMath.cueProgress(state.dy, state.thresholds)
                        drawArc(
                            ringColor, -90f, 360f * p, false,
                            topLeft = Offset(w / 2f, w / 2f), size = Size(size.width - w, size.height - w),
                            style = Stroke(w, cap = StrokeCap.Round),
                        )
                    },
                    contentAlignment = Alignment.Center,
                ) { Icon(icon, null, tint = iconColor, modifier = Modifier.size(16.dp)) }
            } else {
                Box(
                    Modifier
                        .graphicsLayer { val k = if (released) 1f else state.popScale.value; scaleX = k; scaleY = k }
                        .fillMaxSize()
                        .drawBehind {
                            drawCircle(
                                DarkroomColors.Paper.copy(alpha = 0.08f),
                                radius = size.minDimension / 2f + 6.dp.toPx(),
                            )
                        }
                        .clip(CircleShape)
                        .background(DarkroomColors.Paper),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(icon, null, tint = DarkroomColors.Room, modifier = Modifier.size(24.dp))
                }
            }
        }
    }
}

// ---------------------------------------------------------------- 撤回

/** 清理页撤回胶囊：位于顶部进度条下方，停留 2.5 秒，与底部底片袋零遮挡冲突。 */
@Composable
internal fun ReviewUndoBar(
    undo: UndoInfo?,
    visible: Boolean,
    onUndo: () -> Unit,
    onExpired: (Long) -> Unit,
    modifier: Modifier = Modifier,
) {
    UndoBar(
        content = undo?.let {
            val isFav = it.type == PhotoActionType.Favorite || it.type == PhotoActionType.Unfavorite
            val isFiled = it.type == PhotoActionType.FileToAlbum
            UndoCapsuleContent(
                seq = it.seq,
                thumbKey = it.photo.id,
                thumbModel = it.photo.uri,
                favorite = isFav,
                title = it.title.asString(),
                subtitle = it.subtitle.asString(),
                keepColor = isFiled || it.keepPage,
                deadlineUptimeMillis = it.deadlineUptimeMillis,
                durationMillis = REVIEW_UNDO_DURATION_MS.toInt(),
                accentColor = if (isFiled) DarkroomColors.KraftHigh else null,
            )
        },
        visible = visible,
        onUndo = onUndo,
        onExpired = onExpired,
        fromTop = true,
        modifier = modifier,
    )
}

/**
 * 会话最后一张处理完、最后一天又不出小结时的落脚页（iOS `emptyDone`）：标题 18 + 相纸白「回到照片」。
 * 只在撤回条还没到期时出现，到期自动回入口页。
 */
@Composable
internal fun ReviewSessionDone(onBackToPhotos: () -> Unit, modifier: Modifier = Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(stringResource(R.string.review_done_title), style = DarkroomText.EmptyTitle)
        Spacer(Modifier.height(16.dp))
        Box(
            Modifier
                .height(Dimens.MinTouch)
                .clip(RoundedCornerShape(Dimens.MinTouch / 2))
                .background(DarkroomColors.Paper)
                .plainClickable(onClick = onBackToPhotos)
                .padding(horizontal = Dimens.GhostPaddingH),
            contentAlignment = Alignment.Center,
        ) { Text(stringResource(R.string.back_to_photos), style = DarkroomText.ButtonPrimary) }
    }
}

private const val BREATH_LOW = 0.55f
private val SEG_HEIGHT = 2.dp
private val SEG_GAP = 3.dp
private val SEG_DASH = 3.dp
private val SEG_DASH_GAP = 2.dp
/** 取消收藏：琥珀 2dp 段 / 2dp 隙。 */
private val SEG_UNFAVORITE_DASH = 2.dp
private val SEG_UNFAVORITE_GAP = 2.dp
/** .up .ring 图标色 #2A1A04。 */
private val AMBER_INK = Color(0xFF2A1A04)
/** .down.pre 的 rgba(238,238,226)。 */
private val PAPER_WARM = Color(0xFFEEEEE2)
private val TRASH_RING = 32.dp
private val TRASH_BADGE = 56.dp

private const val GLOW_OUT_MS = 156f
private const val GLOW_IN_DELAY_MS = 52f
private const val GLOW_IN_MS = 208f
private const val GLOW_CROSS_MS = GLOW_IN_DELAY_MS + GLOW_IN_MS
