package com.winters.cleanphotos.feature.allphotos

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomIcons
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.photoThumbKey
import com.winters.cleanphotos.core.design.plainClickable
import com.winters.cleanphotos.core.image.GridThumb
import com.winters.cleanphotos.core.locale.currentLocale
import com.winters.cleanphotos.core.util.DayDisplay
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.RandomDayInviteBanner
import com.winters.cleanphotos.domain.rules.RandomDayRules
import java.time.LocalDate

internal const val RANDOM_DAY_INVITE_KEY = "random-day-invite-banner"

/**
 * 照片页「全部 · 日期分组」顶部的一次性迷你灯箱引导卡（178dp 切片 = 上 10dp + 162dp 卡片 + 下 6dp）。
 */
@Composable
internal fun RandomDayInviteCard(
    banner: RandomDayInviteBanner,
    onOpen: () -> Unit,
    onDismiss: () -> Unit,
    interactive: Boolean = true,
    modifier: Modifier = Modifier,
) {
    val locale = currentLocale()
    val isChinese = locale.language == "zh"
    val candidate = banner.candidate
    val today = remember(candidate.dayKey) { LocalDate.now() }
    val fullDate = remember(candidate.date, locale) { DayDisplay.coverFullDate(candidate.date, locale) }
    val openCd = stringResource(R.string.cd_random_day_invite_open, fullDate)
    val dismissCd = stringResource(R.string.cd_random_day_invite_dismiss)

    val tag = stringResource(R.string.random_day_tag)
    val age = RandomDayRules.relativeAge(candidate.date, today, isChinese)
    val placeLabel = banner.place?.localized(isChinese)
    val eyebrow = buildString {
        append(tag)
        append(" · ")
        append(age)
        if (!placeLabel.isNullOrBlank()) {
            append(" · ")
            append(placeLabel)
        }
    }

    val cardShape = RoundedCornerShape(Dimens.InviteCardCorner)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(Dimens.InviteSliceHeight)
            .padding(
                start = Dimens.ScreenSide,
                end = Dimens.ScreenSide,
                top = Dimens.InviteTopMargin,
                bottom = Dimens.InviteBottomMargin,
            ),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(Dimens.InviteCardHeight)
                .clip(cardShape)
                .background(DarkroomColors.Tray)
                .border(Dimens.Hairline, DarkroomColors.Rim, cardShape)
                .then(
                    if (interactive) {
                        Modifier
                            .semantics {
                                role = Role.Button
                                contentDescription = openCd
                            }
                            .plainClickable(onClick = onOpen)
                    } else {
                        Modifier
                    },
                ),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = Dimens.InviteCardPadH, vertical = 12.dp),
                verticalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    // 顶行（右侧留出关闭键空间，避免长地名挤压关闭按钮）
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(end = Dimens.InviteDismissSize - 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(
                            imageVector = DarkroomIcons.Dice,
                            contentDescription = null,
                            tint = DarkroomColors.Paper.copy(alpha = 0.62f),
                            modifier = Modifier.size(Dimens.InviteDiceSize),
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = eyebrow,
                            style = DarkroomText.InviteEyebrow,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }

                    Spacer(Modifier.height(6.dp))

                    // 标题行：完整日期 + 向右箭头
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = fullDate,
                            style = DarkroomText.InviteDate,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Spacer(Modifier.width(6.dp))
                        Icon(
                            imageVector = DarkroomIcons.Arrow,
                            contentDescription = null,
                            tint = DarkroomColors.Paper,
                            modifier = Modifier.size(Dimens.InviteArrowSize),
                        )
                    }

                    Spacer(Modifier.height(2.dp))

                    Text(
                        text = pluralStringResource(
                            R.plurals.random_day_invite_subtitle,
                            candidate.totalCount,
                            candidate.totalCount,
                        ),
                        style = DarkroomText.InviteSubtitle,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }

                MiniInviteFilmStrip(coverItems = banner.coverItems)
            }

            // 右上 44×44 关闭按钮。多选时仍占位，只是不响应，避免卡片高度一变整面墙上跳。
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .size(Dimens.InviteDismissSize)
                    .then(
                        if (interactive) {
                            Modifier
                                .clearAndSetSemantics {
                                    role = Role.Button
                                    contentDescription = dismissCd
                                }
                                .plainClickable(onClick = onDismiss)
                        } else {
                            Modifier
                        },
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = DarkroomIcons.Close,
                    contentDescription = null,
                    tint = DarkroomColors.Dim,
                    modifier = Modifier.size(Dimens.InviteCloseSize),
                )
            }
        }
    }
}

@Composable
private fun MiniInviteFilmStrip(
    coverItems: List<PhotoItem?>,
    modifier: Modifier = Modifier,
) {
    val filmShape = RoundedCornerShape(Dimens.InviteFilmCorner)
    val holeColor = DarkroomColors.Paper.copy(alpha = 0.14f)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .height(Dimens.InviteFilmHeight)
            .clip(filmShape)
            .background(DarkroomColors.Film)
            .border(Dimens.Hairline, DarkroomColors.Rim, filmShape)
            .padding(vertical = 3.5.dp),
        verticalArrangement = Arrangement.SpaceBetween,
    ) {
        MiniSprocketRow(holeColor = holeColor)

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = Dimens.InviteSlotPadH),
            horizontalArrangement = Arrangement.spacedBy(Dimens.InviteSlotGap),
        ) {
            for (i in 0 until MINI_STRIP_SLOTS) {
                MiniFilmSlot(
                    photo = coverItems.getOrNull(i),
                    modifier = Modifier
                        .weight(1f)
                        .height(Dimens.InviteSlotHeight),
                )
            }
        }

        MiniSprocketRow(holeColor = holeColor)
    }
}

@Composable
private fun MiniSprocketRow(holeColor: androidx.compose.ui.graphics.Color) {
    val shape = RoundedCornerShape(Dimens.InviteSprocketCorner)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = Dimens.InviteSprocketMarginH),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        repeat(MINI_SPROCKET_COUNT) {
            Box(
                modifier = Modifier
                    .size(Dimens.InviteSprocketWidth, Dimens.InviteSprocketHeight)
                    .clip(shape)
                    .background(holeColor),
            )
        }
    }
}

@Composable
private fun MiniFilmSlot(
    photo: PhotoItem?,
    modifier: Modifier = Modifier,
) {
    val slotShape = RoundedCornerShape(Dimens.InviteSlotCorner)
    val context = LocalContext.current
    Box(
        modifier = modifier
            .clip(slotShape)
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
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .border(Dimens.Hairline, DarkroomColors.Rim, slotShape),
            )
        }
    }
}

private const val MINI_STRIP_SLOTS = 3
private const val MINI_SPROCKET_COUNT = 12
