package com.winters.cleanphotos.feature.randomday

import android.graphics.drawable.BitmapDrawable
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import coil.Coil
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.request.SuccessResult
import coil.size.Precision
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.ApiTier
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.DevelopMatrix
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.GestureTokens
import com.winters.cleanphotos.core.design.GlassBackdropHost
import com.winters.cleanphotos.core.design.GlassIconButton
import com.winters.cleanphotos.core.design.Haptics
import com.winters.cleanphotos.core.design.LocalAnimationsEnabled
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.core.design.MotionSprings
import com.winters.cleanphotos.core.design.OdometerText
import com.winters.cleanphotos.core.design.SystemBarIcons
import com.winters.cleanphotos.core.design.glassBackdropSource
import com.winters.cleanphotos.core.design.photoThumbKey
import com.winters.cleanphotos.core.design.plainClickable
import com.winters.cleanphotos.core.image.GridThumb
import com.winters.cleanphotos.core.locale.currentLocale
import com.winters.cleanphotos.core.navigation.AppDockEffect
import com.winters.cleanphotos.core.navigation.BackdropSnapshot
import com.winters.cleanphotos.core.navigation.DockMode
import com.winters.cleanphotos.core.navigation.predictiveBackdrop
import com.winters.cleanphotos.core.navigation.predictiveClip
import com.winters.cleanphotos.core.navigation.predictiveShrink
import com.winters.cleanphotos.core.navigation.rememberPredictiveBack
import com.winters.cleanphotos.core.util.DayDisplay
import com.winters.cleanphotos.core.util.DurationFormatter
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.rules.RandomDayRules
import com.winters.cleanphotos.feature.review.AMBIENT_BLUR
import com.winters.cleanphotos.feature.review.AMBIENT_SCALE
import com.winters.cleanphotos.feature.review.AMBIENT_SOURCE_PX
import com.winters.cleanphotos.feature.review.ambientSourceRadius
import com.winters.cleanphotos.feature.review.blurBitmap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import kotlin.math.abs

/** Style A · 35mm 暗房抽片封皮：环境光 + 眉标 + 分段滚动日期 + 倾斜胶片舞台 + 双向浏览。 */
@Composable
internal fun RandomDayCover(
    phase: RandomDayPhase.Cover,
    onBackClick: () -> Unit,
    onForward: () -> Unit,
    onBack: () -> Boolean,
    onOpenDay: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    SystemBarIcons(lightBackground = false)
    val back = rememberPredictiveBack(enabled = true, onBack = onBackClick)
    val locale = currentLocale()
    val isChinese = locale.language == "zh"
    val today = remember(phase.drawn.dayKey) { LocalDate.now() }
    val zone = remember { ZoneId.systemDefault() }
    val animationsEnabled = LocalAnimationsEnabled.current
    val configuration = LocalConfiguration.current
    val isCompact = configuration.screenHeightDp < COMPACT_HEIGHT_DP
    val density = LocalDensity.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()

    val drawn = phase.drawn

    // —— 胶片水平拖曳与切日动画状态 ——
    val dragOffsetX = remember { Animatable(0f) }
    val stripAlpha = remember { Animatable(1f) }
    var swapJob by remember { mutableStateOf<Job?>(null) }
    var stageWidthPx by remember {
        mutableFloatStateOf(with(density) { configuration.screenWidthDp.dp.toPx() }.coerceAtLeast(1f))
    }

    val latestPhase by rememberUpdatedState(phase)
    val latestForward by rememberUpdatedState(onForward)
    val latestBack by rememberUpdatedState(onBack)
    val latestAnimations by rememberUpdatedState(animationsEnabled)
    val latestView by rememberUpdatedState(view)

    fun launchSwap(direction: Int, action: () -> Boolean) {
        if (swapJob?.isActive == true) return
        val widthPx = stageWidthPx.coerceAtLeast(1f)
        val exitTargetX = direction * widthPx * GestureTokens.COVER_STRIP_SHIFT_FRACTION
        val enterStartX = -exitTargetX
        swapJob = scope.launch {
            if (!latestAnimations) {
                action()
                dragOffsetX.snapTo(0f)
                stripAlpha.snapTo(1f)
                return@launch
            }
            coroutineScope {
                launch { dragOffsetX.animateTo(exitTargetX, tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)) }
                launch { stripAlpha.animateTo(0f, tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)) }
            }
            val changed = action()
            if (!changed) {
                dragOffsetX.animateTo(0f, MotionSprings.Settle.spec())
                stripAlpha.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate))
                return@launch
            }
            dragOffsetX.snapTo(enterStartX)
            stripAlpha.snapTo(0f)
            coroutineScope {
                launch { dragOffsetX.animateTo(0f, MotionSprings.Settle.spec()) }
                launch { stripAlpha.animateTo(1f, tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate)) }
            }
        }
    }

    GlassBackdropHost {
        AppDockEffect(DockMode.Hidden)
        Box(
            modifier
                .fillMaxSize()
                .predictiveBackdrop(back) { BackdropSnapshot.image }
                .predictiveShrink(back)
                .predictiveClip(back)
                .background(DarkroomColors.Room),
        ) {
            // —— 1. 暗房环境光基底（取当前日居中一格小图模糊铺底） ——
            CoverAmbientGlow(
                photo = drawn.glowPhoto,
                animationsEnabled = animationsEnabled,
                modifier = Modifier
                    .fillMaxSize()
                    .clipToBounds()
                    .glassBackdropSource(),
            )

            // —— 2. 前景内容（顶栏 / 居中滑动舞台 / 底部动作区） ——
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                CoverTopBar(onBackClick = onBackClick)

                // 中部完整舞台（标题区 + 胶片 + 提示语）统一监听水平拖动，避开左缘 24dp 系统预测性返回区
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .clipToBounds()
                        .onSizeChanged { if (it.width > 0) stageWidthPx = it.width.toFloat() }
                        .pointerInput(Unit) {
                            val leftEdgeGuardPx = with(density) { GestureTokens.CoverLeftEdgeGuard.toPx() }
                            val touchSlopPx = with(density) { GestureTokens.CoverTouchSlop.toPx() }
                            val swipeThresholdPx = with(density) { GestureTokens.CoverSwipeThreshold.toPx() }
                            val flingVelocityPx = with(density) { GestureTokens.COVER_SWIPE_FLING_VELOCITY_DP.dp.toPx() }

                            awaitEachGesture {
                                val down = awaitFirstDown(requireUnconsumed = false)
                                if (down.position.x < leftEdgeGuardPx) return@awaitEachGesture

                                val widthPx = size.width.toFloat().coerceAtLeast(1f)
                                val resistanceLength = widthPx * GestureTokens.COVER_EDGE_RESISTANCE_FRACTION
                                val velocityTracker = VelocityTracker().apply {
                                    addPosition(down.uptimeMillis, down.position)
                                }
                                var dragging = false
                                var rawX = 0f
                                var rawY = 0f

                                while (true) {
                                    val event = awaitPointerEvent()
                                    val change = event.changes.firstOrNull { it.id == down.id }
                                    if (change == null) {
                                        if (dragging) {
                                            swapJob?.cancel()
                                            scope.launch { dragOffsetX.animateTo(0f, MotionSprings.Settle.spec()) }
                                        }
                                        break
                                    }
                                    if (!change.pressed) {
                                        val delta = change.positionChange()
                                        rawX += delta.x
                                        rawY += delta.y
                                        velocityTracker.addPosition(change.uptimeMillis, change.position)
                                        if (!dragging) break

                                        if (change.isConsumed) {
                                            swapJob?.cancel()
                                            scope.launch { dragOffsetX.animateTo(0f, MotionSprings.Settle.spec()) }
                                            break
                                        }

                                        val vx = velocityTracker.calculateVelocity().x
                                        val current = latestPhase
                                        val swipedLeft = rawX <= -swipeThresholdPx || (vx <= -flingVelocityPx && rawX < -touchSlopPx)
                                        val swipedRight = rawX >= swipeThresholdPx || (vx >= flingVelocityPx && rawX > touchSlopPx)

                                        when {
                                            swipedLeft && current.totalCandidateCount > 1 -> {
                                                Haptics.dayChange(latestView)
                                                launchSwap(direction = -1) {
                                                    latestForward()
                                                    true
                                                }
                                            }
                                            swipedRight && current.canGoBack -> {
                                                Haptics.dayChange(latestView)
                                                launchSwap(direction = 1) { latestBack() }
                                            }
                                            else -> {
                                                swapJob?.cancel()
                                                scope.launch { dragOffsetX.animateTo(0f, MotionSprings.Settle.spec()) }
                                            }
                                        }
                                        break
                                    }

                                    val delta = change.positionChange()
                                    rawX += delta.x
                                    rawY += delta.y
                                    velocityTracker.addPosition(change.uptimeMillis, change.position)

                                    if (!dragging) {
                                        if (abs(rawX) > touchSlopPx && abs(rawX) >= abs(rawY) * GestureTokens.COVER_DIRECTION_RATIO) {
                                            dragging = true
                                            swapJob?.cancel()
                                            scope.launch { stripAlpha.snapTo(1f) }
                                        } else if (abs(rawY) > touchSlopPx && abs(rawY) > abs(rawX) * 1.4f) {
                                            return@awaitEachGesture
                                        }
                                    }

                                    if (dragging) {
                                        change.consume()
                                        val current = latestPhase
                                        val needsResistance =
                                            (rawX > 0f && !current.canGoBack) ||
                                                (rawX < 0f && current.totalCandidateCount <= 1)
                                        val visualX = if (needsResistance) {
                                            GestureTokens.edgeResistance(rawX, resistanceLength)
                                        } else {
                                            rawX
                                        }
                                        scope.launch { dragOffsetX.snapTo(visualX) }
                                    }
                                }
                            }
                        },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    CoverHeaderBlock(
                        drawn = drawn,
                        today = today,
                        locale = locale,
                        isChinese = isChinese,
                        isCompact = isCompact,
                        animationsEnabled = animationsEnabled,
                    )

                    Spacer(Modifier.height(if (isCompact) 14.dp else 24.dp))

                    val stageHeight = if (isCompact) Dimens.CoverStageHeightCompact else Dimens.CoverStageHeight
                    val backlightHeight = if (isCompact) Dimens.CoverBacklightHeightCompact else Dimens.CoverBacklightHeight
                    BoxWithConstraints(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(stageHeight)
                            .clipToBounds(),
                        contentAlignment = Alignment.Center,
                    ) {
                        val screenWidthDp = maxWidth
                        val screenWidthPx = with(density) { screenWidthDp.toPx() }.coerceAtLeast(1f)
                        val stripWidth = screenWidthDp + Dimens.CoverStripOverhang
                        val cappedWidth = minOf(screenWidthDp, MAX_FRAME_BASIS_WIDTH_DP.dp) + Dimens.CoverStripOverhang
                        val frameAspect = if (isCompact) 0.68f else 0.75f
                        val frameWidth = (cappedWidth - Dimens.CoverStripSidePad * 2 - Dimens.CoverStripFrameGap * 2) / FILM_FRAME_SLOTS
                        val maxFrameHeight = if (isCompact) 92.dp else 128.dp
                        val frameHeight = minOf(frameWidth * frameAspect, maxFrameHeight)

                        CoverStageBacklight(
                            height = backlightHeight,
                            modifier = Modifier
                                .align(Alignment.Center)
                                .fillMaxWidth(0.86f),
                        )

                        FilmStripCard(
                            drawn = drawn,
                            zone = zone,
                            isCompact = isCompact,
                            frameHeight = frameHeight,
                            modifier = Modifier
                                .requiredWidth(stripWidth)
                                .graphicsLayer {
                                    val offsetX = dragOffsetX.value
                                    val progress = (offsetX / screenWidthPx).coerceIn(-1f, 1f)
                                    translationX = offsetX
                                    rotationZ = GestureTokens.COVER_STRIP_REST_TILT + progress * GestureTokens.COVER_STRIP_DRAG_TILT
                                    alpha = stripAlpha.value
                                },
                        )
                    }

                    Spacer(Modifier.height(if (isCompact) 10.dp else 16.dp))

                    val hintText = when {
                        phase.totalCandidateCount <= 1 -> null
                        phase.canGoBack -> stringResource(R.string.random_day_hint_browse)
                        else -> stringResource(R.string.random_day_hint_shuffle)
                    }
                    if (hintText != null) {
                        Text(
                            text = hintText,
                            style = DarkroomText.CoverHint,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(horizontal = Dimens.CoverBottomSide),
                        )
                    } else {
                        Spacer(Modifier.height(16.dp))
                    }
                }

                // 底部按钮区
                CoverBottomActions(
                    showSecondary = phase.totalCandidateCount > 1,
                    isCompact = isCompact,
                    onOpenDay = { onOpenDay(isChinese) },
                    onAnotherDay = {
                        Haptics.dayChange(view)
                        launchSwap(direction = -1) {
                            onForward()
                            true
                        }
                    },
                )
            }
        }
    }
}

@Composable
private fun CoverAmbientGlow(
    photo: PhotoItem?,
    animationsEnabled: Boolean,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    var size by remember { mutableStateOf(IntSize.Zero) }
    var glow by remember { mutableStateOf<Pair<Long, ImageBitmap?>?>(null) }
    val colorFilter = remember {
        ColorFilter.colorMatrix(
            ColorMatrix(
                DevelopMatrix.compose(
                    brightness = GestureTokens.COVER_GLOW_BRIGHTNESS,
                    contrast = 1f,
                    saturation = GestureTokens.COVER_GLOW_SATURATION,
                ),
            ),
        )
    }

    if (ApiTier.Current.hasBlur && photo != null) {
        val blurPx = with(density) { AMBIENT_BLUR.toPx() }
        val maxPx = maxOf(size.width, size.height)
        LaunchedEffect(photo.id, maxPx) {
            if (maxPx <= 0) return@LaunchedEffect
            val radius = ambientSourceRadius(blurPx, AMBIENT_SOURCE_PX, maxPx)
            val result = withContext(Dispatchers.Default) {
                val request = ImageRequest.Builder(context)
                    .data(GridThumb(photo.uri))
                    .size(AMBIENT_SOURCE_PX)
                    .precision(Precision.INEXACT)
                    .allowHardware(false)
                    .memoryCacheKey("random-cover-glow-${photo.id}")
                    .build()
                val loaded = try {
                    (Coil.imageLoader(context).execute(request) as? SuccessResult)?.drawable
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    null
                }
                val bmp = (loaded as? BitmapDrawable)?.bitmap ?: return@withContext null
                blurBitmap(bmp, radius).asImageBitmap()
            }
            glow = photo.id to result
        }
    } else if (photo == null) {
        glow = null
    }

    Box(modifier.onSizeChanged { size = it }) {
        Box(Modifier.fillMaxSize().background(DarkroomColors.Room))
        if (ApiTier.Current.hasBlur) {
            val fadeMs = if (animationsEnabled) MotionDurations.MEDIUM else 0
            AnimatedContent(
                targetState = glow,
                contentKey = { it?.first },
                transitionSpec = {
                    fadeIn(tween(fadeMs, easing = MotionEasings.Standard)) togetherWith
                        fadeOut(tween(fadeMs, easing = MotionEasings.Standard)) using null
                },
                modifier = Modifier.fillMaxSize(),
                label = "random-cover-glow",
            ) { state ->
                val bmp = state?.second
                if (bmp != null) {
                    Image(
                        bitmap = bmp,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        colorFilter = colorFilter,
                        modifier = Modifier
                            .fillMaxSize()
                            .graphicsLayer {
                                scaleX = AMBIENT_SCALE
                                scaleY = AMBIENT_SCALE
                            },
                    )
                } else {
                    Box(Modifier.fillMaxSize())
                }
            }
            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0f to DarkroomColors.Room.copy(alpha = 0.25f),
                            0.55f to DarkroomColors.Room.copy(alpha = 0.52f),
                            1f to DarkroomColors.Room.copy(alpha = 0.88f),
                        ),
                    ),
            )
        }
    }
}

@Composable
private fun CoverTopBar(onBackClick: () -> Unit) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = Dimens.CoverTopBarPadTop, start = Dimens.ScreenSide, end = Dimens.ScreenSide)
            .height(Dimens.GlassButton),
    ) {
        GlassIconButton(
            onClick = onBackClick,
            modifier = Modifier.align(Alignment.CenterStart),
        ) {
            Icon(
                imageVector = DarkroomIcons.Back,
                contentDescription = stringResource(R.string.cd_back),
                tint = DarkroomColors.Paper,
                modifier = Modifier.size(Dimens.PlaybackSoundIcon),
            )
        }
        Text(
            text = stringResource(R.string.random_day_tag),
            style = DarkroomText.CoverTag,
            modifier = Modifier.align(Alignment.Center),
        )
    }
}

@Composable
private fun CoverHeaderBlock(
    drawn: DrawnDay,
    today: LocalDate,
    locale: Locale,
    isChinese: Boolean,
    isCompact: Boolean,
    animationsEnabled: Boolean,
) {
    val candidate = drawn.candidate
    val age = RandomDayRules.relativeAge(candidate.date, today, isChinese)
    val weekday = DayDisplay.weekdayOf(candidate.date, locale)
    val placeLabel = drawn.place?.localized(isChinese)
    val eyebrow = buildString {
        append(age)
        append(" · ")
        append(weekday)
        if (!placeLabel.isNullOrBlank()) {
            append(" · ")
            append(placeLabel)
        }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = Dimens.CoverBottomSide),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val eyebrowFadeMs = if (animationsEnabled) MotionDurations.SHORT else 0
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(Dimens.CoverEyebrowMinHeight),
            contentAlignment = Alignment.Center,
        ) {
            AnimatedContent(
                targetState = eyebrow,
                transitionSpec = {
                    fadeIn(tween(eyebrowFadeMs, easing = MotionEasings.Standard)) togetherWith
                        fadeOut(tween(eyebrowFadeMs, easing = MotionEasings.Standard)) using null
                },
                modifier = Modifier.fillMaxWidth(),
                contentAlignment = Alignment.Center,
                label = "cover-eyebrow",
            ) { text ->
                Text(
                    text = text,
                    style = DarkroomText.CoverEyebrow,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }

        Spacer(Modifier.height(if (isCompact) 6.dp else 10.dp))

        SegmentedCoverDate(
            date = candidate.date,
            isChinese = isChinese,
            locale = locale,
            rolls = animationsEnabled,
        )

        Spacer(Modifier.height(if (isCompact) 4.dp else 8.dp))

        Text(
            text = coverMediaBreakdown(
                totalCount = candidate.totalCount,
                videoCount = candidate.videoCount,
                screenshotCount = candidate.screenshotCount,
            ),
            style = DarkroomText.CoverMeta,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun SegmentedCoverDate(
    date: LocalDate,
    isChinese: Boolean,
    locale: Locale,
    rolls: Boolean,
) {
    val fullDate = DayDisplay.coverFullDate(date, locale)
    val epochDay = remember(date) { date.toEpochDay() }

    Row(
        modifier = Modifier.semantics(mergeDescendants = true) {
            contentDescription = fullDate
        },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (isChinese) {
            OdometerText(
                value = epochDay,
                style = DarkroomText.CoverDate,
                rolls = rolls,
                format = { d -> LocalDate.ofEpochDay(d).year.toString() },
            )
            Text("年 ", style = DarkroomText.CoverDate)
            OdometerText(
                value = epochDay,
                style = DarkroomText.CoverDate,
                rolls = rolls,
                format = { d -> LocalDate.ofEpochDay(d).monthValue.toString() },
            )
            Text("月 ", style = DarkroomText.CoverDate)
            OdometerText(
                value = epochDay,
                style = DarkroomText.CoverDate,
                rolls = rolls,
                format = { d -> LocalDate.ofEpochDay(d).dayOfMonth.toString() },
            )
            Text("日", style = DarkroomText.CoverDate)
        } else {
            OdometerText(
                value = epochDay,
                style = DarkroomText.CoverDate,
                rolls = rolls,
                format = { d -> DayDisplay.coverMonthSegment(LocalDate.ofEpochDay(d), locale) },
            )
            Text(" ", style = DarkroomText.CoverDate)
            OdometerText(
                value = epochDay,
                style = DarkroomText.CoverDate,
                rolls = rolls,
                format = { d -> LocalDate.ofEpochDay(d).dayOfMonth.toString() },
            )
            Text(", ", style = DarkroomText.CoverDate)
            OdometerText(
                value = epochDay,
                style = DarkroomText.CoverDate,
                rolls = rolls,
                format = { d -> LocalDate.ofEpochDay(d).year.toString() },
            )
        }
    }
}

@Composable
private fun coverMediaBreakdown(
    totalCount: Int,
    videoCount: Int,
    screenshotCount: Int,
): String {
    val totalPart = pluralStringResource(R.plurals.random_day_items, totalCount, totalCount)
    return when {
        videoCount > 0 && screenshotCount > 0 -> stringResource(
            R.string.random_day_meta_videos_screenshots,
            totalPart,
            pluralStringResource(R.plurals.random_day_videos, videoCount, videoCount),
            pluralStringResource(R.plurals.random_day_screenshots, screenshotCount, screenshotCount),
        )
        videoCount > 0 -> stringResource(
            R.string.random_day_meta_single,
            totalPart,
            pluralStringResource(R.plurals.random_day_videos, videoCount, videoCount),
        )
        screenshotCount > 0 -> stringResource(
            R.string.random_day_meta_single,
            totalPart,
            pluralStringResource(R.plurals.random_day_screenshots, screenshotCount, screenshotCount),
        )
        else -> pluralStringResource(R.plurals.random_day_photos, totalCount, totalCount)
    }
}

@Composable
private fun CoverStageBacklight(height: Dp, modifier: Modifier = Modifier) {
    if (ApiTier.Current.hasBlur) {
        Box(
            modifier = modifier
                .height(height)
                .blur(Dimens.CoverBacklightBlur, BlurredEdgeTreatment.Unbounded)
                .background(
                    color = DarkroomColors.Paper.copy(alpha = GestureTokens.COVER_BACKLIGHT_ALPHA),
                    shape = RoundedCornerShape(50),
                ),
        )
    } else {
        Box(
            modifier = modifier
                .height(height)
                .background(
                    brush = Brush.radialGradient(
                        0f to DarkroomColors.Paper.copy(alpha = GestureTokens.COVER_BACKLIGHT_ALPHA),
                        1f to Color.Transparent,
                    ),
                    shape = RoundedCornerShape(50),
                ),
        )
    }
}

@Composable
private fun FilmStripCard(
    drawn: DrawnDay,
    zone: ZoneId,
    isCompact: Boolean,
    frameHeight: Dp,
    modifier: Modifier = Modifier,
) {
    val vPad = if (isCompact) 5.dp else Dimens.CoverSprocketPadV
    val edgeText = remember(drawn.candidate.date) {
        "CP 400 · ${DayDisplay.filmEdgeDate(drawn.candidate.date)}"
    }
    val expText = remember(drawn.candidate.totalCount) {
        val count = drawn.candidate.totalCount.coerceAtLeast(1)
        String.format(Locale.US, "▸01 — ▸%02d EXP", count)
    }

    Column(
        modifier = modifier
            .dropShadow(
                shape = RectangleShape,
                shadow = Shadow(
                    radius = 24.dp,
                    color = Color.Black.copy(alpha = 0.68f),
                    offset = DpOffset(0.dp, 12.dp),
                ),
            )
            .background(DarkroomColors.Film)
            .border(Dimens.Hairline, DarkroomColors.Rim)
            .padding(vertical = vPad),
    ) {
        SprocketRow(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = Dimens.CoverSprocketPadH),
        )

        Spacer(Modifier.height(if (isCompact) 3.dp else 5.dp))

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = Dimens.CoverStripSidePad),
        ) {
            Text(
                text = edgeText,
                style = DarkroomText.CoverFilmEdge,
                maxLines = 1,
                modifier = Modifier.align(Alignment.CenterStart),
            )
            Text(
                text = expText,
                style = DarkroomText.CoverFilmEdge,
                maxLines = 1,
                modifier = Modifier.align(Alignment.CenterEnd),
            )
        }

        Spacer(Modifier.height(if (isCompact) 3.dp else 5.dp))

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = Dimens.CoverStripSidePad),
            horizontalArrangement = Arrangement.spacedBy(Dimens.CoverStripFrameGap),
        ) {
            for (slot in 0 until FILM_FRAME_SLOTS) {
                val photo = drawn.coverPhotos.getOrNull(slot)
                FilmFrame(
                    photo = photo,
                    zone = zone,
                    modifier = Modifier
                        .weight(1f)
                        .height(frameHeight),
                )
            }
        }

        Spacer(Modifier.height(if (isCompact) 4.dp else 6.dp))

        SprocketRow(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = Dimens.CoverSprocketPadH),
        )
    }
}

@Composable
private fun SprocketRow(modifier: Modifier = Modifier) {
    val holeColor = DarkroomColors.Paper.copy(alpha = 0.14f)
    Row(
        modifier = modifier,
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        repeat(SPROCKET_COUNT) {
            Box(
                modifier = Modifier
                    .size(Dimens.CoverSprocketWidth, Dimens.CoverSprocketHeight)
                    .clip(RoundedCornerShape(Dimens.CoverSprocketCorner))
                    .background(holeColor),
            )
        }
    }
}

@Composable
private fun FilmFrame(
    photo: PhotoItem?,
    zone: ZoneId,
    modifier: Modifier = Modifier,
) {
    val frameShape = RoundedCornerShape(Dimens.CoverFrameCorner)
    val context = LocalContext.current
    Box(
        modifier = modifier
            .clip(frameShape)
            .background(DarkroomColors.Tray.copy(alpha = 0.55f)),
    ) {
        if (photo != null) {
            AsyncImage(
                model = ImageRequest.Builder(context)
                    .data(GridThumb(photo.uri))
                    .memoryCacheKey(photoThumbKey(photo.id))
                    .placeholderMemoryCacheKey(photoThumbKey(photo.id))
                    .allowRgb565(true)
                    .crossfade(false)
                    .build(),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )

            val time = remember(photo.id, photo.dateTaken) { DayDisplay.photoTimeHHmm(photo, zone) }
            if (time != null) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(
                            Brush.verticalGradient(
                                0f to Color.Transparent,
                                0.55f to Color.Transparent,
                                1f to Color.Black.copy(alpha = 0.55f),
                            ),
                        ),
                )
                Text(
                    text = time,
                    style = DarkroomText.CoverFrameTime,
                    maxLines = 1,
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(start = 6.dp, bottom = 4.dp),
                )
            }

            val durationMs = photo.durationMs
            if (photo.mediaType == MediaType.Video && durationMs != null && durationMs > 0L) {
                Text(
                    text = DurationFormatter.format(durationMs),
                    style = DarkroomText.CoverFrameDuration,
                    maxLines = 1,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(top = 4.dp, end = 4.dp)
                        .clip(RoundedCornerShape(Dimens.CoverDurationCorner))
                        .background(DarkroomColors.Room.copy(alpha = 0.72f))
                        .padding(horizontal = 4.dp, vertical = 1.dp),
                )
            }
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .border(Dimens.Hairline, DarkroomColors.Rim, frameShape),
            )
        }
    }
}

@Composable
private fun CoverBottomActions(
    showSecondary: Boolean,
    isCompact: Boolean,
    onOpenDay: () -> Unit,
    onAnotherDay: () -> Unit,
) {
    val primaryHeight = if (isCompact) Dimens.CoverPrimaryButtonCompact else Dimens.PrimaryButtonHeight
    val secondaryHeight = if (isCompact) Dimens.CoverSecondaryButtonCompact else Dimens.CoverSecondaryButtonHeight
    val secondaryTint = DarkroomColors.Paper.copy(alpha = 0.68f)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = Dimens.CoverBottomSide)
            .padding(bottom = if (isCompact) 16.dp else 28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(primaryHeight)
                .clip(RoundedCornerShape(50))
                .background(DarkroomColors.Paper)
                .plainClickable(onClick = onOpenDay),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(text = stringResource(R.string.random_day_open), style = DarkroomText.ButtonPrimary)
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = DarkroomIcons.Arrow,
                contentDescription = null,
                tint = DarkroomColors.Room,
                modifier = Modifier.size(18.dp),
            )
        }

        if (showSecondary) {
            Spacer(Modifier.height(if (isCompact) 4.dp else 8.dp))
            Row(
                modifier = Modifier
                    .height(secondaryHeight)
                    .clip(RoundedCornerShape(50))
                    .plainClickable(onClick = onAnotherDay)
                    .padding(horizontal = 20.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(
                    imageVector = DarkroomIcons.Dice,
                    contentDescription = null,
                    tint = secondaryTint,
                    modifier = Modifier.size(14.dp),
                )
                Text(
                    text = stringResource(R.string.random_day_another),
                    style = DarkroomText.CoverSecondaryAction,
                )
            }
        }
    }
}

private const val COMPACT_HEIGHT_DP = 680
private const val MAX_FRAME_BASIS_WIDTH_DP = 440
private const val FILM_FRAME_SLOTS = 3
private const val SPROCKET_COUNT = 12
