package com.winters.cleanphotos.feature.review

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.GlassSpecs
import com.winters.cleanphotos.core.design.LocalAnimationsEnabled
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.core.design.MotionSprings
import com.winters.cleanphotos.core.design.glassBlur
import com.winters.cleanphotos.core.design.plainClickable
import com.winters.cleanphotos.domain.model.AlbumRules
import com.winters.cleanphotos.domain.model.PhotoAlbum
import com.winters.cleanphotos.domain.model.ReviewDropTarget
import com.winters.cleanphotos.domain.model.ReviewScope
import kotlin.math.roundToInt

/**
 * 清理页底缘极简目标胶囊（静止态显示，详情展开按方案 B 淡出隐藏）。
 * 不写「下滑」说明字，靠玻璃底板 + 细描边 + 右侧 ⌄ 箭头传达可点击。
 */
@Composable
internal fun ReviewTargetPill(
    target: ReviewDropTarget,
    visible: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val animations = LocalAnimationsEnabled.current
    AnimatedVisibility(
        visible = visible,
        enter = if (animations) fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) else EnterTransition.None,
        exit = if (animations) fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Standard)) else ExitTransition.None,
        modifier = modifier,
    ) {
        val interaction = remember { MutableInteractionSource() }
        val pressed by interaction.collectIsPressedAsState()
        val shape = RoundedCornerShape(50)
        val label = targetLabel(target)
        // 外层 48dp 热区，内层 36dp 精致胶囊
        Box(
            Modifier
                .heightIn(min = Dimens.MinTouch)
                .clickable(interactionSource = interaction, indication = null, onClick = onClick)
                .padding(vertical = 6.dp),
            contentAlignment = Alignment.Center,
        ) {
            Row(
                Modifier
                    .height(36.dp)
                    .widthIn(max = 220.dp)
                    .dropShadow(shape, Shadow(radius = 20.dp, color = Color.Black.copy(alpha = 0.42f), offset = DpOffset(0.dp, 6.dp)))
                    .clip(shape)
                    .glassBlur(GlassSpecs.Button)
                    .then(if (pressed) Modifier.background(DarkroomColors.Tray2) else Modifier)
                    .border(Dimens.Hairline, DarkroomColors.GlassRim, shape)
                    .padding(start = 13.dp, end = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                TargetLeadingIcon(target)
                Text(
                    text = label,
                    style = DarkroomText.Button13.copy(color = DarkroomColors.Paper, fontWeight = FontWeight.Medium),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Icon(
                    imageVector = DarkroomIcons.Chevron,
                    contentDescription = null,
                    tint = DarkroomColors.Dim,
                    modifier = Modifier
                        .size(12.dp)
                        .graphicsLayer { rotationZ = 90f },
                )
            }
        }
    }
}

/**
 * 下滑过 24dp 浮现的紧凑暗房底片袋条：0 号位收藏/取消收藏 + 最多 3 只牛皮纸袋 + 末尾「更多」。
 * 不配提示文字：按住左右横移时当前命中格上浮、放大；过阈值再多抬一点、描边提亮（配合触感），
 * 落点只靠格子本身（袋上的标签纸、收藏 / 更多的图标）表达。
 * 托盘和每一格的位置都取自 [ReviewDockGeometry]，飞入落点（[ReviewDockFlights]）用的是同一份，这里不另排版。
 */
@Composable
internal fun ReviewFilingDockTray(
    targets: List<ReviewDropTarget>,
    activeIndex: Int,
    pastThreshold: Boolean,
    visible: Boolean,
    geometry: ReviewDockGeometry,
    modifier: Modifier = Modifier,
) {
    val animations = LocalAnimationsEnabled.current
    val density = LocalDensity.current
    val safeIndex = activeIndex.coerceIn(0, (targets.size - 1).coerceAtLeast(0))
    // 退场动画期间冻结最后一次的格子、命中格与过阈值态：归入相册后「刚用过」会把袋子挪到前面，
    // 不冻结的话托盘淡出那一下格子会跳位、高亮落到别的袋子上。
    var heldPast by remember { mutableStateOf(pastThreshold) }
    var heldIndex by remember { mutableStateOf(safeIndex) }
    var heldTargets by remember { mutableStateOf(targets) }
    if (visible) {
        heldPast = pastThreshold
        heldIndex = safeIndex
        heldTargets = targets
    }
    val tray = geometry.trayFrame
    val slide = tray.height.roundToInt() / 2
    AnimatedVisibility(
        visible = visible && targets.isNotEmpty(),
        enter = if (animations) {
            fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Standard)) +
                slideInVertically(MotionSprings.Settle.spec()) { slide }
        } else {
            EnterTransition.None
        },
        exit = if (animations) {
            fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)) +
                slideOutVertically(tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)) { slide }
        } else {
            ExitTransition.None
        },
        modifier = modifier.fillMaxSize(),
    ) {
        val displayTargets = if (visible) targets else heldTargets
        val displayPast = if (visible) pastThreshold else heldPast
        val displayIndex = if (visible) safeIndex else heldIndex.coerceIn(0, (displayTargets.size - 1).coerceAtLeast(0))
        val shape = RoundedCornerShape(ReviewDockGeometry.CORNER.dp)
        Box(Modifier.fillMaxSize()) {
            // 底板只画背景和描边，不 clip：命中格上浮放大后会越过行的顶边，clip 会切掉袋口探出的相片。
            Box(
                Modifier
                    .offset { IntOffset(tray.left.roundToInt(), tray.top.roundToInt()) }
                    .size(with(density) { DpSize(tray.width.toDp(), tray.height.toDp()) })
                    .dropShadow(shape, Shadow(radius = 32.dp, color = Color.Black.copy(alpha = 0.55f), offset = DpOffset(0.dp, 12.dp)))
                    .background(Brush.verticalGradient(listOf(DarkroomColors.Tray.copy(alpha = 0.94f), DOCK_TRAY_LOW)), shape)
                    .border(Dimens.Hairline, DarkroomColors.Rim2, shape),
            )
            displayTargets.forEachIndexed { index, target ->
                val frame = geometry.slotFrame(index)
                DockSlot(
                    target = target,
                    selected = index == displayIndex,
                    past = displayPast,
                    modifier = Modifier
                        .offset { IntOffset(frame.left.roundToInt(), frame.top.roundToInt()) }
                        .size(with(density) { DpSize(frame.width.toDp(), frame.height.toDp()) }),
                )
            }
        }
    }
}

/** 托盘底部渐变的下端；命中「收藏」格时格子的暖底（上 / 下）。 */
private val DOCK_TRAY_LOW = Color(0xF5141210)
private val DOCK_FAVORITE_HIGH = Color(0xFF2B2318)
private val DOCK_FAVORITE_LOW = Color(0xFF1E1912)
private const val DOCK_IDLE_ALPHA = 0.72f
/** 探出相片顶边离格子顶边的距离；未选中更低（露得少），选中探出更多。都留在格子内，不能用负位移探出格子。 */
private val PRINT_TOP_IDLE = 6.dp
private val PRINT_TOP_SELECTED = 2.dp

@Composable
private fun DockSlot(
    target: ReviewDropTarget,
    selected: Boolean,
    past: Boolean,
    modifier: Modifier = Modifier,
) {
    val animations = LocalAnimationsEnabled.current
    val lift by animateDpAsState(
        targetValue = when {
            !selected -> 0.dp
            past -> ReviewDockGeometry.LIFT_PAST.dp
            else -> ReviewDockGeometry.LIFT_HOVER.dp
        },
        animationSpec = if (animations) MotionSprings.Snappy.spec() else tween(0),
        label = "dock-lift",
    )
    val scale by animateFloatAsState(
        targetValue = when {
            !selected -> 1f
            past -> ReviewDockGeometry.SCALE_PAST
            else -> ReviewDockGeometry.SCALE_HOVER
        },
        animationSpec = if (animations) MotionSprings.Snappy.spec() else tween(0),
        label = "dock-scale",
    )
    val slotAlpha by animateFloatAsState(
        targetValue = if (selected) 1f else DOCK_IDLE_ALPHA,
        animationSpec = if (animations) tween(MotionDurations.MICRO) else tween(0),
        label = "dock-alpha",
    )
    val label = targetLabel(target)
    val hot = selected && past

    Box(modifier) {
        // alpha < 1 时这一层会画进与格子同大的离屏缓冲，超出格子的内容会被切掉：子内容都要留在格子内。
        Box(
            Modifier
                .fillMaxSize()
                .graphicsLayer {
                    translationY = -lift.toPx()
                    scaleX = scale
                    scaleY = scale
                    alpha = slotAlpha
                },
        ) {
            when (target) {
                ReviewDropTarget.Favorite, ReviewDropTarget.Unfavorite -> {
                    // 「收藏」是琥珀；「取消收藏」不是收藏动作，用中性相纸白，不借琥珀。
                    val isFav = target is ReviewDropTarget.Favorite
                    val shape = RoundedCornerShape(6.dp)
                    val borderColor = when {
                        !isFav && selected -> DarkroomColors.Paper.copy(alpha = if (past) 0.9f else 0.72f)
                        !isFav -> DarkroomColors.Rim2
                        hot -> DarkroomColors.Amber
                        selected -> DarkroomColors.Amber.copy(alpha = 0.72f)
                        else -> DarkroomColors.Amber.copy(alpha = 0.42f)
                    }
                    val fill = if (isFav) {
                        Brush.verticalGradient(listOf(DOCK_FAVORITE_HIGH, DOCK_FAVORITE_LOW))
                    } else {
                        Brush.verticalGradient(listOf(DarkroomColors.Tray2, DarkroomColors.Tray))
                    }
                    Column(
                        Modifier
                            .fillMaxSize()
                            .then(
                                if (hot && isFav) {
                                    Modifier.dropShadow(shape, Shadow(radius = 14.dp, color = DarkroomColors.Amber.copy(alpha = 0.35f)))
                                } else {
                                    Modifier
                                },
                            )
                            .clip(shape)
                            .background(fill)
                            .border(if (selected) 1.5.dp else 1.dp, borderColor, shape)
                            .padding(horizontal = 4.dp, vertical = 6.dp),
                        verticalArrangement = Arrangement.Center,
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Icon(
                            imageVector = if (isFav) DarkroomIcons.StarSolid else DarkroomIcons.Star,
                            contentDescription = null,
                            tint = if (isFav) DarkroomColors.Amber else DarkroomColors.Paper,
                            modifier = Modifier.size(18.dp),
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            text = label,
                            color = DarkroomColors.Paper,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.Center,
                        )
                    }
                }
                is ReviewDropTarget.Album -> {
                    MiniKraftEnvelope(album = target.album, selected = selected, past = past)
                }
                ReviewDropTarget.More -> {
                    val shape = RoundedCornerShape(6.dp)
                    Box(
                        Modifier
                            .fillMaxSize()
                            .clip(shape)
                            .background(DarkroomColors.Tray2),
                        contentAlignment = Alignment.Center,
                    ) {
                        Canvas(Modifier.fillMaxSize()) {
                            val strokeW = (if (selected) 1.5.dp else 1.dp).toPx()
                            drawRoundRect(
                                color = when {
                                    hot -> DarkroomColors.Paper
                                    selected -> DarkroomColors.Paper.copy(alpha = 0.6f)
                                    else -> DarkroomColors.Rim2
                                },
                                cornerRadius = CornerRadius(6.dp.toPx()),
                                style = Stroke(
                                    width = strokeW,
                                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 6f)),
                                ),
                            )
                        }
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text("···", color = DarkroomColors.Paper, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            Text(
                                stringResource(R.string.dock_more),
                                color = DarkroomColors.Dim,
                                fontSize = 10.sp,
                                maxLines = 1,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun MiniKraftEnvelope(album: PhotoAlbum, selected: Boolean, past: Boolean) {
    val context = LocalContext.current
    val cover = album.recent.firstOrNull()
    val shape = RoundedCornerShape(5.dp)
    val animations = LocalAnimationsEnabled.current
    val printTop by animateDpAsState(
        targetValue = if (selected) PRINT_TOP_SELECTED else PRINT_TOP_IDLE,
        animationSpec = if (animations) MotionSprings.Snappy.spec() else tween(0),
        label = "dock-print",
    )
    Box(Modifier.fillMaxSize()) {
        // 袋内露角白边小相片：用正向位移落在格子内，袋正面盖住下半截。
        if (cover != null) {
            val req = remember(cover.id) {
                ImageRequest.Builder(context).data(cover.uri).size(120).crossfade(false).build()
            }
            Box(
                Modifier
                    .align(Alignment.TopCenter)
                    .size(34.dp, 24.dp)
                    .graphicsLayer {
                        translationY = printTop.toPx()
                        rotationZ = if (selected) 4f else -4f
                    }
                    .clip(RoundedCornerShape(2.dp))
                    .background(Color(0xFFE6E0D6))
                    .padding(1.5.dp),
            ) {
                AsyncImage(
                    model = req,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
        // 牛皮纸袋正面 + 标签纸
        Box(
            Modifier
                .fillMaxWidth()
                .height(ReviewDockGeometry.ENVELOPE_FRONT.dp)
                .align(Alignment.BottomCenter)
                .clip(shape)
                .background(Brush.verticalGradient(listOf(DarkroomColors.KraftHigh, DarkroomColors.Kraft)))
                .border(
                    width = if (selected) 1.5.dp else 0.8.dp,
                    color = when {
                        selected && past -> DarkroomColors.Paper
                        selected -> DarkroomColors.Paper.copy(alpha = 0.55f)
                        else -> DarkroomColors.Rim2
                    },
                    shape = shape,
                )
                .padding(horizontal = 4.dp, vertical = 5.dp),
            contentAlignment = Alignment.BottomCenter,
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(2.5.dp))
                    .background(DarkroomColors.Label)
                    .padding(horizontal = 3.dp, vertical = 3.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = album.name,
                    style = DarkroomText.DockLabel,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = album.count.toString(),
                    style = DarkroomText.EnvelopeCount.copy(color = DarkroomColors.LabelInk.copy(alpha = 0.7f), fontSize = 8.sp),
                    maxLines = 1,
                )
            }
        }
    }
}

/**
 * 点击底缘胶囊（选默认袋）或下滑松手在「更多」上（直接归档当前张）弹出的暗房相册选择面板。
 */
@Composable
internal fun ReviewTargetPickerSheet(
    visible: Boolean,
    fileCurrentMode: Boolean,
    scope: ReviewScope,
    defaultTarget: ReviewDropTarget,
    albums: List<PhotoAlbum>,
    onSelectTarget: (ReviewDropTarget) -> Unit,
    onCreateAlbum: (String) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var creating by remember(visible) { mutableStateOf(false) }
    var newName by remember(visible) { mutableStateOf("") }
    val animations = LocalAnimationsEnabled.current
    AnimatedVisibility(
        visible = visible,
        enter = if (animations) fadeIn(tween(MotionDurations.SHORT)) else EnterTransition.None,
        exit = if (animations) fadeOut(tween(MotionDurations.MICRO)) else ExitTransition.None,
        modifier = modifier.fillMaxSize(),
    ) {
        Box(Modifier.fillMaxSize()) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(DarkroomColors.Room.copy(alpha = 0.64f))
                    .plainClickable(onClick = onDismiss),
            )
            val sheetShape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp)
            Column(
                Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .heightIn(max = 520.dp)
                    .clip(sheetShape)
                    .background(DarkroomColors.Tray)
                    .border(Dimens.Hairline, DarkroomColors.Rim2, sheetShape)
                    .navigationBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
            ) {
                Box(
                    Modifier
                        .align(Alignment.CenterHorizontally)
                        .size(32.dp, 4.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(DarkroomColors.Rim2),
                )
                Spacer(Modifier.height(12.dp))
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = stringResource(if (fileCurrentMode) R.string.dock_picker_file_title else R.string.dock_picker_title),
                        style = DarkroomText.TrayTitle,
                    )
                    Box(
                        Modifier
                            .height(34.dp)
                            .clip(RoundedCornerShape(17.dp))
                            .background(DarkroomColors.Tray2)
                            .border(Dimens.Hairline, DarkroomColors.Rim2, RoundedCornerShape(17.dp))
                            .plainClickable { creating = !creating }
                            .padding(horizontal = 12.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = stringResource(if (creating) R.string.cancel else R.string.dock_new_album),
                            style = DarkroomText.Button13.copy(color = DarkroomColors.Paper),
                        )
                    }
                }
                if (creating) {
                    Spacer(Modifier.height(12.dp))
                    val valid = AlbumRules.isValidName(newName)
                    val existing = AlbumRules.existingFor(newName, albums)
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(DarkroomColors.Tray2)
                            .border(Dimens.Hairline, DarkroomColors.Rim2, RoundedCornerShape(14.dp))
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        BasicTextField(
                            value = newName,
                            onValueChange = { newName = AlbumRules.sanitizeInput(it) },
                            singleLine = true,
                            textStyle = DarkroomText.MenuItem.copy(color = DarkroomColors.Paper),
                            cursorBrush = SolidColor(DarkroomColors.Paper),
                            modifier = Modifier.weight(1f),
                            decorationBox = { inner ->
                                if (newName.isEmpty()) {
                                    Text(stringResource(R.string.new_album_placeholder), style = DarkroomText.MenuItem.copy(color = DarkroomColors.Dim))
                                }
                                inner()
                            },
                        )
                        Box(
                            Modifier
                                .height(32.dp)
                                .clip(RoundedCornerShape(16.dp))
                                .background(if (valid) DarkroomColors.Paper else DarkroomColors.Tray)
                                .then(if (valid) Modifier.plainClickable { onCreateAlbum(newName.trim()) } else Modifier)
                                .padding(horizontal = 14.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = stringResource(R.string.new_album_go),
                                style = DarkroomText.Button13.copy(color = if (valid) DarkroomColors.Room else DarkroomColors.Faint),
                            )
                        }
                    }
                    if (existing != null) {
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = stringResource(R.string.new_album_path_merge, existing.relativePath),
                            style = DarkroomText.Caption.copy(color = DarkroomColors.Dim),
                        )
                    }
                }
                Spacer(Modifier.height(10.dp))
                val firstTarget = if (scope == ReviewScope.Favorites) ReviewDropTarget.Unfavorite else ReviewDropTarget.Favorite
                LazyColumn(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    if (!fileCurrentMode) {
                        item(key = "first-target") {
                            PickerRow(
                                target = firstTarget,
                                selected = defaultTarget == firstTarget,
                                countText = null,
                                onClick = { onSelectTarget(firstTarget) },
                            )
                        }
                    }
                    items(albums, key = { it.relativePath }) { album ->
                        val itemTarget = ReviewDropTarget.Album(album)
                        val isSelected = (defaultTarget as? ReviewDropTarget.Album)?.album?.relativePath == album.relativePath
                        PickerRow(
                            target = itemTarget,
                            selected = isSelected,
                            countText = pluralStringResource(R.plurals.favorites_section_count, album.count, album.count),
                            onClick = { onSelectTarget(itemTarget) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PickerRow(
    target: ReviewDropTarget,
    selected: Boolean,
    countText: String?,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(shape)
            .background(if (selected) DarkroomColors.Paper.copy(alpha = 0.08f) else Color.Transparent)
            .then(if (selected) Modifier.border(Dimens.Hairline, DarkroomColors.Rim2, shape) else Modifier)
            .plainClickable(onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        TargetLeadingIcon(target)
        Text(
            text = targetLabel(target),
            style = DarkroomText.MenuItem.copy(color = DarkroomColors.Paper),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (countText != null) {
            Text(countText, style = DarkroomText.CountSub)
        }
        if (selected) {
            // 琥珀只给「收藏」；「取消收藏」中性相纸白；相册是牛皮纸色。
            val checkColor = when (target) {
                ReviewDropTarget.Favorite -> DarkroomColors.Amber
                is ReviewDropTarget.Album -> DarkroomColors.KraftHigh
                ReviewDropTarget.Unfavorite, ReviewDropTarget.More -> DarkroomColors.Paper
            }
            Icon(DarkroomIcons.Check, contentDescription = null, tint = checkColor, modifier = Modifier.size(16.dp))
        }
    }
}

@Composable
private fun TargetLeadingIcon(target: ReviewDropTarget) {
    when (target) {
        ReviewDropTarget.Favorite -> Icon(
            DarkroomIcons.StarSolid,
            contentDescription = null,
            tint = DarkroomColors.Amber,
            modifier = Modifier.size(14.dp),
        )
        ReviewDropTarget.Unfavorite -> Icon(
            DarkroomIcons.Star,
            contentDescription = null,
            tint = DarkroomColors.Paper,
            modifier = Modifier.size(14.dp),
        )
        is ReviewDropTarget.Album -> Box(
            Modifier
                .size(12.dp, 14.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(Brush.verticalGradient(listOf(DarkroomColors.KraftHigh, DarkroomColors.Kraft)))
                .border(0.6.dp, DarkroomColors.Rim2, RoundedCornerShape(2.dp)),
        ) {
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 2.dp, start = 2.dp, end = 2.dp)
                    .fillMaxWidth()
                    .height(3.dp)
                    .clip(RoundedCornerShape(1.dp))
                    .background(DarkroomColors.Label),
            )
        }
        ReviewDropTarget.More -> Icon(
            DarkroomIcons.Plus,
            contentDescription = null,
            tint = DarkroomColors.Paper,
            modifier = Modifier.size(14.dp),
        )
    }
}

@Composable
private fun targetLabel(target: ReviewDropTarget): String = when (target) {
    ReviewDropTarget.Favorite -> stringResource(R.string.action_favorite)
    ReviewDropTarget.Unfavorite -> stringResource(R.string.action_unfavorite)
    is ReviewDropTarget.Album -> target.album.name
    ReviewDropTarget.More -> stringResource(R.string.dock_more)
}
