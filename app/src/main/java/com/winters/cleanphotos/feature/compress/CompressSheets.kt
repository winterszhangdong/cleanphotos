package com.winters.cleanphotos.feature.compress

import android.Manifest
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.MotionDurations
import com.winters.cleanphotos.core.design.MotionEasings
import com.winters.cleanphotos.core.design.blockTouchesBelow
import com.winters.cleanphotos.core.design.plainClickable
import com.winters.cleanphotos.core.locale.currentLocale
import com.winters.cleanphotos.core.permission.PermissionChecker
import com.winters.cleanphotos.core.text.UiText
import com.winters.cleanphotos.core.text.asString
import com.winters.cleanphotos.core.util.FileSizeFormatter
import com.winters.cleanphotos.domain.model.CompressFailure
import com.winters.cleanphotos.domain.model.CompressVideoPlan
import com.winters.cleanphotos.domain.model.PhotoItem
import java.util.Locale
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

fun compressFailureText(reason: CompressFailure): UiText = UiText.Res(
    when (reason) {
        CompressFailure.Undecodable -> R.string.compress_error_decode
        CompressFailure.HdrNotPreserved -> R.string.compress_error_hdr
        CompressFailure.NotEnoughSpace -> R.string.compress_error_space
        CompressFailure.DurationMismatch -> R.string.compress_error_duration
        CompressFailure.AlreadySmall -> R.string.compress_error_small
        CompressFailure.NotWorthwhile -> R.string.compress_error_not_worthwhile
        CompressFailure.Cancelled,
        CompressFailure.Failed,
        -> R.string.compress_error_failed
    },
)

@Composable
fun CompressConfirmSheet(
    visible: Boolean,
    photos: List<PhotoItem>,
    inspected: List<CompressVideoPlan.Request>?,
    onConfirm: (CompressVideoPlan.Preset) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    BackHandler(enabled = visible, onBack = onDismiss)

    val context = LocalContext.current
    val locale = currentLocale()
    var selectedPreset by remember(visible, photos) { mutableStateOf(CompressVideoPlan.Preset.Clear) }
    var heldPhotos by remember { mutableStateOf(photos) }
    var heldInspected by remember { mutableStateOf(inspected) }
    if (visible) {
        heldPhotos = photos
        heldInspected = inspected
    }

    val notificationLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { _ ->
        onConfirm(selectedPreset)
    }

    Box(modifier = modifier.fillMaxSize()) {
        AnimatedVisibility(
            visible = visible,
            enter = fadeIn(tween(MotionDurations.MICRO, easing = MotionEasings.Standard)),
            exit = fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Standard)),
        ) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(DarkroomColors.DialogScrim)
                    .plainClickable(role = Role.Button, onClick = onDismiss),
            )
        }

        AnimatedVisibility(
            visible = visible,
            modifier = Modifier.align(Alignment.BottomCenter),
            enter = slideInVertically(tween(MotionDurations.MEDIUM, easing = MotionEasings.Decelerate)) { it },
            exit = slideOutVertically(tween(MotionDurations.SHORT, easing = MotionEasings.Accelerate)) { it },
        ) {
            val activePhotos = heldPhotos
            val activeInspected = heldInspected
            val summary = remember(activeInspected) {
                activeInspected?.let { CompressVideoPlan.previewSummary(it) }
            }
            val estimate = summary?.estimates?.get(selectedPreset)
            val sheetShape = RoundedCornerShape(
                topStart = Dimens.DialogCorner,
                topEnd = Dimens.DialogCorner,
            )

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .shadow(24.dp, sheetShape, ambientColor = DarkroomColors.DialogShadow, spotColor = DarkroomColors.DialogShadow)
                    .clip(sheetShape)
                    .background(DarkroomColors.Tray)
                    .border(Dimens.Hairline, DarkroomColors.Rim2, sheetShape)
                    .blockTouchesBelow()
                    .navigationBarsPadding()
                    .padding(start = 18.dp, end = 18.dp, top = 10.dp, bottom = 24.dp),
            ) {
                // Drag handle
                Box(
                    Modifier
                        .align(Alignment.CenterHorizontally)
                        .size(width = 32.dp, height = 4.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(DarkroomColors.Paper.copy(alpha = 0.22f)),
                )
                Spacer(Modifier.height(14.dp))

                // Top header
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        val eyebrow = buildConfirmEyebrow(activePhotos, activeInspected, locale)
                        if (eyebrow.isNotEmpty()) {
                            Text(
                                text = eyebrow,
                                style = DarkroomText.Mono.copy(fontSize = 11.sp, color = DarkroomColors.Dim),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Spacer(Modifier.height(4.dp))
                        }
                        Text(
                            text = if (activePhotos.size <= 1) {
                                stringResource(R.string.compress_confirm_single_title)
                            } else {
                                stringResource(R.string.compress_confirm_batch_title, activePhotos.size)
                            },
                            style = DarkroomText.DialogTitle.copy(
                                fontSize = 18.sp,
                                lineHeight = 24.sp,
                                color = DarkroomColors.Paper,
                            ),
                        )
                    }
                    Spacer(Modifier.width(8.dp))
                    SheetCloseButton(onClick = onDismiss)
                }

                Spacer(Modifier.height(14.dp))

                // Estimate card
                ConfirmEstimateCard(
                    inspected = activeInspected,
                    estimate = estimate,
                    locale = locale,
                )

                Spacer(Modifier.height(12.dp))

                // Two presets
                val clearEstimate = summary?.estimates?.get(CompressVideoPlan.Preset.Clear)
                val compactEstimate = summary?.estimates?.get(CompressVideoPlan.Preset.Compact)
                val clearSubtitle = stringResource(
                    if (clearEstimate?.keepsHdr == true) R.string.compress_preset_clear_subtitle_keep_hdr
                    else R.string.compress_preset_clear_subtitle,
                )

                PresetOptionCard(
                    title = stringResource(R.string.compress_preset_clear_title),
                    badge = stringResource(R.string.compress_preset_clear_tag),
                    subtitle = clearSubtitle,
                    estimatedBytes = clearEstimate?.takeIf { it.knownSizeCount > 0 && it.runnableCount > 0 }?.totalEstimatedOutputBytes,
                    selected = selectedPreset == CompressVideoPlan.Preset.Clear,
                    locale = locale,
                    onClick = { selectedPreset = CompressVideoPlan.Preset.Clear },
                )
                Spacer(Modifier.height(8.dp))
                PresetOptionCard(
                    title = stringResource(R.string.compress_preset_compact_title),
                    badge = null,
                    subtitle = stringResource(R.string.compress_preset_compact_subtitle),
                    estimatedBytes = compactEstimate?.takeIf { it.knownSizeCount > 0 && it.runnableCount > 0 }?.totalEstimatedOutputBytes,
                    selected = selectedPreset == CompressVideoPlan.Preset.Compact,
                    locale = locale,
                    onClick = { selectedPreset = CompressVideoPlan.Preset.Compact },
                )

                val hdrNote = when {
                    estimate?.triesDolbyVision == true -> R.string.compress_confirm_dolby_vision
                    estimate?.convertsDolbyVisionToHlg == true -> R.string.compress_confirm_dolby_to_hlg
                    else -> null
                }
                if (hdrNote != null) {
                    Spacer(Modifier.height(10.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(DarkroomColors.Paper.copy(alpha = 0.06f))
                            .border(Dimens.Hairline, DarkroomColors.Rim, RoundedCornerShape(11.dp))
                            .padding(horizontal = 12.dp, vertical = 9.dp),
                    ) {
                        Text(
                            text = stringResource(hdrNote),
                            style = DarkroomText.DialogBody.copy(
                                fontSize = 12.sp,
                                lineHeight = 16.sp,
                                color = DarkroomColors.Paper.copy(alpha = 0.86f),
                            ),
                        )
                    }
                }

                if (estimate != null && estimate.runnableCount > 0 && estimate.blockedHdrCount > 0) {
                    Spacer(Modifier.height(8.dp))
                    Text(
                        text = stringResource(R.string.compress_confirm_hdr_skipped, estimate.blockedHdrCount),
                        style = DarkroomText.Mono.copy(fontSize = 11.sp, color = DarkroomColors.Dim),
                    )
                }

                if (estimate != null && estimate.runnableCount > 0 && estimate.skippedCount > 0) {
                    Spacer(Modifier.height(8.dp))
                    Text(
                        text = stringResource(R.string.compress_confirm_skip_note, estimate.skippedCount),
                        style = DarkroomText.Mono.copy(fontSize = 11.sp, color = DarkroomColors.Dim),
                    )
                }

                Spacer(Modifier.height(10.dp))
                Text(
                    text = stringResource(R.string.compress_confirm_body),
                    style = DarkroomText.DialogBody.copy(
                        fontSize = 11.sp,
                        lineHeight = 16.sp,
                        color = DarkroomColors.Dim,
                    ),
                )

                Spacer(Modifier.height(16.dp))
                val canStart = estimate != null && estimate.runnableCount > 0
                val ctaShape = RoundedCornerShape(24.dp)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .clip(ctaShape)
                        .background(if (canStart) DarkroomColors.Paper else DarkroomColors.FadeDeep)
                        .clickable(enabled = canStart, role = Role.Button) {
                            if (PermissionChecker.shouldAskCompressNotification(context)) {
                                notificationLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            } else {
                                onConfirm(selectedPreset)
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = stringResource(R.string.compress_confirm_start),
                        style = DarkroomText.Button14.copy(
                            color = if (canStart) DarkroomColors.Room else DarkroomColors.Dim,
                        ),
                    )
                }
            }
        }
    }
}

@Composable
private fun buildConfirmEyebrow(
    photos: List<PhotoItem>,
    inspected: List<CompressVideoPlan.Request>?,
    locale: Locale,
): String {
    if (photos.isEmpty()) return ""
    if (photos.size > 1) {
        val totalBytes = photos.sumOf { it.size ?: 0L }
        return stringResource(
            R.string.compress_confirm_batch_meta,
            photos.size,
            FileSizeFormatter.format(totalBytes, locale),
        )
    }
    val photo = photos.first()
    val name = photo.displayName ?: "—"
    val req = inspected?.firstOrNull() ?: return name
    val rotated = ((req.rotationDegrees % 180) + 180) % 180 == 90
    val displayWidth = if (rotated) req.height else req.width
    val displayHeight = if (rotated) req.width else req.height
    val fps = req.fps.roundToInt()
    val parts = buildList {
        add(name)
        if (displayWidth > 0 && displayHeight > 0) {
            add("${displayWidth}×${displayHeight}")
        }
        if (fps > 0) {
            add("${fps}fps")
        }
        if (req.hdrFormat != CompressVideoPlan.HdrFormat.Sdr) {
            add("HDR")
        }
    }
    return parts.joinToString(" · ")
}

@Composable
private fun ConfirmEstimateCard(
    inspected: List<CompressVideoPlan.Request>?,
    estimate: CompressVideoPlan.PresetEstimate?,
    locale: Locale,
) {
    val cardShape = RoundedCornerShape(14.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(cardShape)
            .background(DarkroomColors.Tray2)
            .border(Dimens.Hairline, DarkroomColors.Rim, cardShape)
            .padding(14.dp),
    ) {
        if (inspected == null || estimate == null) {
            Text(
                text = stringResource(R.string.compress_confirm_probing),
                style = DarkroomText.DialogBody.copy(color = DarkroomColors.Dim),
            )
            return
        }

        if (estimate.runnableCount == 0) {
            val blockedText = if (estimate.blockedHdrCount > 0) {
                stringResource(R.string.compress_error_hdr)
            } else {
                stringResource(R.string.compress_confirm_all_skipped)
            }
            Text(
                text = blockedText,
                style = DarkroomText.DialogBody.copy(color = DarkroomColors.Dim),
            )
            return
        }

        if (estimate.knownSizeCount == 0 || estimate.totalOriginalBytes <= 0L) {
            Text(
                text = stringResource(R.string.compress_estimate_unknown),
                style = DarkroomText.DialogBody.copy(color = DarkroomColors.Dim),
            )
            return
        }

        val origText = FileSizeFormatter.format(estimate.totalOriginalBytes, locale)
        val outText = FileSizeFormatter.format(estimate.totalEstimatedOutputBytes, locale)
        val freeText = FileSizeFormatter.format(estimate.estimatedSavedBytes, locale)
        val ratio = (estimate.totalEstimatedOutputBytes.toDouble() / estimate.totalOriginalBytes.toDouble())
            .coerceIn(0.01, 1.0)
        val keptPercent = (ratio * 100.0).roundToInt().coerceIn(1, 100)
        val savedPercent = (100 - keptPercent).coerceIn(0, 99)

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.weight(1f),
            ) {
                Text(
                    text = origText,
                    style = DarkroomText.Mono.copy(
                        fontSize = 13.sp,
                        color = DarkroomColors.Dim,
                        textDecoration = TextDecoration.LineThrough,
                    ),
                )
                Text(
                    text = " → ",
                    style = DarkroomText.Mono.copy(fontSize = 13.sp, color = DarkroomColors.Dim),
                )
                Text(
                    text = outText,
                    style = DarkroomText.Num.copy(
                        fontSize = 21.sp,
                        lineHeight = 24.sp,
                        color = DarkroomColors.Paper,
                    ),
                )
            }
            Spacer(Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(DarkroomColors.Paper.copy(alpha = 0.09f))
                    .border(Dimens.Hairline, DarkroomColors.Rim, RoundedCornerShape(999.dp))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            ) {
                Text(
                    text = stringResource(R.string.compress_estimate_free, freeText),
                    style = DarkroomText.Mono.copy(fontSize = 11.sp, color = DarkroomColors.Paper),
                )
            }
        }

        Spacer(Modifier.height(10.dp))
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(6.dp)
                .clip(RoundedCornerShape(3.dp))
                .background(DarkroomColors.Paper.copy(alpha = 0.09f)),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth(ratio.toFloat().coerceIn(0.02f, 1f))
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(3.dp))
                    .background(DarkroomColors.Paper),
            )
        }
        Spacer(Modifier.height(8.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = stringResource(R.string.compress_estimate_ratio, keptPercent),
                style = DarkroomText.Mono.copy(fontSize = 11.sp, color = DarkroomColors.Dim),
            )
            Text(
                text = stringResource(R.string.compress_estimate_percent_diff, savedPercent),
                style = DarkroomText.Mono.copy(fontSize = 11.sp, color = DarkroomColors.Paper),
            )
        }
    }
}

@Composable
private fun PresetOptionCard(
    title: String,
    badge: String?,
    subtitle: String,
    estimatedBytes: Long?,
    selected: Boolean,
    locale: Locale,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(13.dp)
    val bg = if (selected) DarkroomColors.Paper.copy(alpha = 0.09f) else DarkroomColors.Room.copy(alpha = 0.25f)
    val stroke = if (selected) DarkroomColors.Paper.copy(alpha = 0.34f) else DarkroomColors.Rim
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clip(shape)
            .background(bg)
            .border(Dimens.Hairline, stroke, shape)
            .clickable(role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .background(if (selected) DarkroomColors.Paper else DarkroomColors.Tray2)
                .border(Dimens.Hairline, if (selected) DarkroomColors.Paper else DarkroomColors.Rim2, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                Icon(
                    imageVector = DarkroomIcons.CheckBold,
                    contentDescription = null,
                    tint = DarkroomColors.Room,
                    modifier = Modifier.size(12.dp),
                )
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = title,
                    style = DarkroomText.SheetRowName.copy(fontWeight = FontWeight.SemiBold),
                )
                if (badge != null) {
                    Spacer(Modifier.width(6.dp))
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(DarkroomColors.Paper.copy(alpha = 0.10f))
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    ) {
                        Text(
                            text = badge,
                            style = DarkroomText.Mono.copy(fontSize = 10.sp, color = DarkroomColors.Paper),
                        )
                    }
                }
            }
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitle,
                style = DarkroomText.Label12.copy(color = DarkroomColors.Dim),
            )
        }
        if (estimatedBytes != null && estimatedBytes > 0L) {
            Spacer(Modifier.width(10.dp))
            Text(
                text = FileSizeFormatter.format(estimatedBytes, locale),
                style = DarkroomText.Mono.copy(
                    fontSize = 13.sp,
                    color = if (selected) DarkroomColors.Paper else DarkroomColors.Dim,
                ),
            )
        }
    }
}

@Composable
private fun SheetCloseButton(onClick: () -> Unit) {
    val closeCd = stringResource(R.string.cd_compress_close)
    Box(
        modifier = Modifier
            .size(Dimens.MinTouch)
            .semantics { contentDescription = closeCd }
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(CircleShape)
                .background(DarkroomColors.Tray2)
                .border(Dimens.Hairline, DarkroomColors.Rim, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = DarkroomIcons.Close,
                contentDescription = null,
                tint = DarkroomColors.Dim,
                modifier = Modifier.size(16.dp),
            )
        }
    }
}

@Composable
fun CompressQueuePill(
    state: VideoCompressQueueState,
    onOpenDrawer: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val visible = state.isRunning && !state.drawerOpen
    AnimatedVisibility(
        visible = visible,
        modifier = modifier
            .fillMaxWidth()
            .statusBarsPadding()
            .padding(top = 46.dp, start = 14.dp, end = 14.dp),
        enter = fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate)) +
            slideInVertically(tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate)) { -it / 2 },
        exit = fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)),
    ) {
        val shape = RoundedCornerShape(18.dp)
        val percent = state.currentPercent.coerceIn(0, 100)
        val label = if (state.totalCount > 1) {
            stringResource(R.string.compress_pill_running, state.currentIndex, state.totalCount, percent)
        } else {
            stringResource(R.string.compress_pill_single, percent)
        }
        val subtitle = state.currentEntry?.photo?.displayName ?: "—"

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .shadow(16.dp, shape, ambientColor = DarkroomColors.DialogShadow, spotColor = DarkroomColors.DialogShadow)
                .clip(shape)
                .background(DarkroomColors.Tray.copy(alpha = 0.90f))
                .border(Dimens.Hairline, DarkroomColors.Rim2, shape)
                .clickable(role = Role.Button, onClick = onOpenDrawer),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Canvas(modifier = Modifier.size(22.dp)) {
                    val strokeWidth = 2.dp.toPx()
                    drawArc(
                        color = DarkroomColors.Paper.copy(alpha = 0.16f),
                        startAngle = 0f,
                        sweepAngle = 360f,
                        useCenter = false,
                        style = Stroke(width = strokeWidth),
                    )
                    drawArc(
                        color = DarkroomColors.Paper,
                        startAngle = -90f,
                        sweepAngle = 360f * (percent / 100f),
                        useCenter = false,
                        style = Stroke(width = strokeWidth, cap = StrokeCap.Round),
                    )
                }
                Spacer(Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = label,
                        style = DarkroomText.SheetRowName.copy(fontSize = 13.5.sp, lineHeight = 18.sp),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (subtitle.isNotEmpty()) {
                        Text(
                            text = subtitle,
                            style = DarkroomText.SheetRowMeta,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                Spacer(Modifier.width(10.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(DarkroomColors.Tray2)
                        .border(Dimens.Hairline, DarkroomColors.Rim, RoundedCornerShape(999.dp))
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                ) {
                    Text(
                        text = stringResource(R.string.compress_pill_queue),
                        style = DarkroomText.Button13.copy(fontSize = 12.sp, color = DarkroomColors.Paper),
                    )
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(2.dp)
                    .background(DarkroomColors.Paper.copy(alpha = 0.08f)),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth((percent / 100f).coerceIn(0f, 1f))
                        .fillMaxHeight()
                        .background(DarkroomColors.Paper),
                )
            }
        }
    }
}

@Composable
fun CompressQueueDrawer(
    visible: Boolean,
    state: VideoCompressQueueState,
    onDismiss: () -> Unit,
    onCancelCurrent: () -> Unit,
    onRemovePending: (Long) -> Unit,
    onStopRemaining: () -> Unit,
    modifier: Modifier = Modifier,
) {
    BackHandler(enabled = visible, onBack = onDismiss)

    val context = LocalContext.current
    val locale = currentLocale()

    Box(modifier = modifier.fillMaxSize()) {
        AnimatedVisibility(
            visible = visible,
            enter = fadeIn(tween(MotionDurations.MICRO, easing = MotionEasings.Standard)),
            exit = fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Standard)),
        ) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(DarkroomColors.DialogScrim)
                    .plainClickable(role = Role.Button, onClick = onDismiss),
            )
        }

        AnimatedVisibility(
            visible = visible,
            modifier = Modifier.align(Alignment.BottomCenter),
            enter = slideInVertically(tween(MotionDurations.MEDIUM, easing = MotionEasings.Decelerate)) { it },
            exit = slideOutVertically(tween(MotionDurations.SHORT, easing = MotionEasings.Accelerate)) { it },
        ) {
            val sheetShape = RoundedCornerShape(topStart = Dimens.DialogCorner, topEnd = Dimens.DialogCorner)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .shadow(24.dp, sheetShape, ambientColor = DarkroomColors.DialogShadow, spotColor = DarkroomColors.DialogShadow)
                    .clip(sheetShape)
                    .background(DarkroomColors.Tray)
                    .border(Dimens.Hairline, DarkroomColors.Rim2, sheetShape)
                    .blockTouchesBelow()
                    .navigationBarsPadding()
                    .padding(start = 18.dp, end = 18.dp, top = 10.dp, bottom = 24.dp),
            ) {
                Box(
                    Modifier
                        .align(Alignment.CenterHorizontally)
                        .size(width = 32.dp, height = 4.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(DarkroomColors.Paper.copy(alpha = 0.22f)),
                )
                Spacer(Modifier.height(10.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = stringResource(R.string.compress_drawer_title),
                        style = DarkroomText.DialogTitle.copy(fontSize = 18.sp, lineHeight = 24.sp, color = DarkroomColors.Paper),
                    )
                    SheetCloseButton(onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 420.dp)
                        .verticalScroll(rememberScrollState()),
                ) {
                    val running = state.currentEntry
                    if (running != null) {
                        Spacer(Modifier.height(10.dp))
                        Text(
                            text = stringResource(R.string.compress_drawer_current),
                            style = DarkroomText.MenuHeader,
                        )
                        Spacer(Modifier.height(6.dp))
                        val pct = (running.status as? CompressQueueStatus.Running)?.percent ?: 0
                        QueueItemCard {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = running.photo.displayName ?: "—",
                                        style = DarkroomText.SheetRowName,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Spacer(Modifier.height(2.dp))
                                    Text(
                                        text = stringResource(R.string.compress_progress, pct),
                                        style = DarkroomText.SheetRowMeta,
                                    )
                                }
                                Spacer(Modifier.width(10.dp))
                                Box(
                                    modifier = Modifier
                                        .heightIn(min = 36.dp)
                                        .clip(RoundedCornerShape(999.dp))
                                        .background(DarkroomColors.Tray)
                                        .border(Dimens.Hairline, DarkroomColors.Rim, RoundedCornerShape(999.dp))
                                        .clickable(role = Role.Button, onClick = onCancelCurrent)
                                        .padding(horizontal = 12.dp, vertical = 8.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = stringResource(R.string.compress_drawer_cancel_current),
                                        style = DarkroomText.Button13.copy(fontSize = 12.sp, color = DarkroomColors.Paper),
                                    )
                                }
                            }
                            Spacer(Modifier.height(8.dp))
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(3.dp)
                                    .clip(RoundedCornerShape(1.5.dp))
                                    .background(DarkroomColors.Paper.copy(alpha = 0.09f)),
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth((pct / 100f).coerceIn(0f, 1f))
                                        .fillMaxHeight()
                                        .clip(RoundedCornerShape(1.5.dp))
                                        .background(DarkroomColors.Paper),
                                )
                            }
                        }
                    }

                    val pending = state.pendingEntries
                    if (pending.isNotEmpty()) {
                        Spacer(Modifier.height(14.dp))
                        Text(
                            text = stringResource(R.string.compress_drawer_pending, pending.size),
                            style = DarkroomText.MenuHeader,
                        )
                        Spacer(Modifier.height(6.dp))
                        pending.forEachIndexed { idx, entry ->
                            if (idx > 0) Spacer(Modifier.height(6.dp))
                            QueueItemCard {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = entry.photo.displayName ?: "—",
                                            style = DarkroomText.SheetRowName,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        entry.photo.size?.let { size ->
                                            Spacer(Modifier.height(2.dp))
                                            Text(
                                                text = FileSizeFormatter.format(size, locale),
                                                style = DarkroomText.SheetRowMeta,
                                            )
                                        }
                                    }
                                    Spacer(Modifier.width(10.dp))
                                    Box(
                                        modifier = Modifier
                                            .heightIn(min = 36.dp)
                                            .clip(RoundedCornerShape(999.dp))
                                            .clickable(role = Role.Button) { onRemovePending(entry.photo.id) }
                                            .padding(horizontal = 12.dp, vertical = 8.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            text = stringResource(R.string.compress_drawer_remove),
                                            style = DarkroomText.Button13.copy(fontSize = 12.sp, color = DarkroomColors.Dim),
                                        )
                                    }
                                }
                            }
                        }
                    }

                    val completed = state.completedEntries
                    if (completed.isNotEmpty()) {
                        Spacer(Modifier.height(14.dp))
                        Text(
                            text = stringResource(R.string.compress_drawer_completed, completed.size),
                            style = DarkroomText.MenuHeader,
                        )
                        Spacer(Modifier.height(6.dp))
                        completed.forEachIndexed { idx, entry ->
                            if (idx > 0) Spacer(Modifier.height(6.dp))
                            val sub = when (val st = entry.status) {
                                is CompressQueueStatus.Succeeded -> {
                                    val savedPct = if (st.originalBytes > 0L) {
                                        (((st.originalBytes - st.outputBytes).coerceAtLeast(0L) * 100.0) / st.originalBytes)
                                            .roundToInt()
                                            .coerceIn(0, 99)
                                    } else {
                                        0
                                    }
                                    stringResource(
                                        R.string.compress_drawer_item_saved,
                                        FileSizeFormatter.format(st.originalBytes, locale),
                                        FileSizeFormatter.format(st.outputBytes, locale),
                                        savedPct,
                                    )
                                }
                                is CompressQueueStatus.Failed -> compressFailureText(st.reason).asString()
                                CompressQueueStatus.Cancelled -> stringResource(R.string.cancel)
                                else -> ""
                            }
                            QueueItemCard {
                                Column(modifier = Modifier.fillMaxWidth()) {
                                    Text(
                                        text = entry.photo.displayName ?: "—",
                                        style = DarkroomText.SheetRowName,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    if (sub.isNotEmpty()) {
                                        Spacer(Modifier.height(2.dp))
                                        Text(
                                            text = sub,
                                            style = DarkroomText.SheetRowMeta,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                if (state.isRunning) {
                    Spacer(Modifier.height(14.dp))
                    val stopShape = RoundedCornerShape(24.dp)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(48.dp)
                            .clip(stopShape)
                            .background(DarkroomColors.Tray2)
                            .border(Dimens.Hairline, DarkroomColors.Rim2, stopShape)
                            .clickable(role = Role.Button, onClick = onStopRemaining),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = stringResource(R.string.compress_drawer_stop_remaining),
                            style = DarkroomText.Button14.copy(color = DarkroomColors.Paper),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun QueueItemCard(content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DarkroomColors.Tray2)
            .border(Dimens.Hairline, DarkroomColors.Rim, shape)
            .padding(horizontal = 12.dp, vertical = 10.dp),
    ) {
        content()
    }
}

@Composable
fun CompressCompletionCapsule(
    banner: CompressCompletionBanner?,
    onGoToTrash: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val activeGeneration = banner?.generation
    LaunchedEffect(activeGeneration) {
        if (activeGeneration != null) {
            delay(6000L)
            onDismiss()
        }
    }

    val context = LocalContext.current
    val locale = currentLocale()
    var lastBanner by remember { mutableStateOf(banner) }
    if (banner != null) lastBanner = banner

    AnimatedVisibility(
        visible = banner != null,
        modifier = modifier.padding(horizontal = Dimens.CapsuleInset),
        enter = fadeIn(tween(MotionDurations.MEDIUM, easing = MotionEasings.Decelerate)) +
            slideInVertically(tween(MotionDurations.MEDIUM, easing = MotionEasings.Decelerate)) { it / 2 },
        exit = fadeOut(tween(MotionDurations.UNDO_BAR_EXIT, easing = MotionEasings.Accelerate)),
    ) {
        val current = lastBanner ?: return@AnimatedVisibility
        val shape = RoundedCornerShape(28.dp)
        val savedText = FileSizeFormatter.format(current.savedBytes, locale)
        val title = if (current.skippedCount > 0) {
            stringResource(
                R.string.compress_done_batch_skipped_title,
                current.succeededCount,
                current.skippedCount,
                savedText,
            )
        } else {
            stringResource(
                R.string.compress_done_batch_title,
                current.succeededCount,
                savedText,
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = Dimens.CapsuleHeight)
                .shadow(Dimens.CapsuleShadowBlur, shape, ambientColor = DarkroomColors.DialogShadow, spotColor = DarkroomColors.DialogShadow)
                .clip(shape)
                .background(DarkroomColors.UndoGlass)
                .border(Dimens.Hairline, DarkroomColors.GlassRim, shape)
                .padding(start = 18.dp, end = 10.dp, top = 8.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = DarkroomText.UndoTitle.copy(color = DarkroomColors.Paper),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = stringResource(R.string.compress_done_batch_subtitle),
                    style = DarkroomText.UndoSub,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Spacer(Modifier.width(12.dp))
            Box(
                modifier = Modifier
                    .height(36.dp)
                    .clip(RoundedCornerShape(18.dp))
                    .background(DarkroomColors.Paper)
                    .clickable(role = Role.Button, onClick = onGoToTrash)
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(R.string.compress_done_go_trash),
                    style = DarkroomText.UndoAct,
                )
            }
        }
    }
}

@Composable
fun CompressErrorToast(
    error: CompressErrorEvent?,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    LaunchedEffect(error?.generation) {
        if (error != null) {
            delay(2500L)
            onDismiss()
        }
    }

    var lastError by remember { mutableStateOf(error) }
    if (error != null) lastError = error

    AnimatedVisibility(
        visible = error != null,
        modifier = modifier,
        enter = fadeIn(tween(MotionDurations.SHORT, easing = MotionEasings.Decelerate)),
        exit = fadeOut(tween(MotionDurations.MICRO, easing = MotionEasings.Accelerate)),
    ) {
        val current = lastError ?: return@AnimatedVisibility
        val shape = RoundedCornerShape(Dimens.ToastHeight / 2)
        Box(
            modifier = Modifier
                .padding(horizontal = 24.dp)
                .heightIn(min = Dimens.ToastHeight)
                .clip(shape)
                .background(DarkroomColors.ToastFill)
                .border(Dimens.Hairline, DarkroomColors.ToastRim, shape)
                .padding(horizontal = Dimens.ToastPaddingH, vertical = 9.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = compressFailureText(current.reason).asString(),
                style = DarkroomText.Toast.copy(lineHeight = 18.sp),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
