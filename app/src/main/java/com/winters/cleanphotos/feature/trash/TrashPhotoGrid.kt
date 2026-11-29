package com.winters.cleanphotos.feature.trash

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalView
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.Haptics
import com.winters.cleanphotos.core.design.dockListBottomPadding
import com.winters.cleanphotos.core.design.gridScrollTapGuard
import com.winters.cleanphotos.core.design.rememberPhotoGridState
import com.winters.cleanphotos.core.design.rememberScrollSettled
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.feature.allphotos.PhotoHitRects
import com.winters.cleanphotos.feature.allphotos.photoGridGestures

/**
 * 垃圾桶照片网格：三列、间隔 2dp、左右贴边，不按日期分组。[header] 占满一行，跟着网格一起滚动。
 * 点按 / 长按 / 多选免长按拖选统一放在外层 [photoGridGestures] 里。
 */
@Composable
fun TrashPhotoGrid(
    photos: List<PhotoItem>,
    selectedPhotoIds: Set<Long>,
    isSelectionMode: Boolean,
    onPhotoClick: (PhotoItem) -> Unit,
    onToggleSelection: (PhotoItem) -> Unit,
    onLongPressPhoto: (Long) -> Boolean,
    onStartSwipeSelect: (Long) -> Boolean,
    onDragSelect: (Long, Long) -> Unit,
    onDragSelectEnd: () -> Unit,
    modifier: Modifier = Modifier,
    topEdgeInsetPx: () -> Float = { 0f },
    state: LazyGridState = rememberPhotoGridState(),
    header: @Composable () -> Unit = {},
) {
    val view = LocalView.current
    val hitRects = remember { PhotoHitRects() }
    val tapsSettled = rememberScrollSettled(state)
    val latestPhotos = rememberUpdatedState(photos)
    val latestSelectionMode = rememberUpdatedState(isSelectionMode)
    val latestPhotoClick = rememberUpdatedState(onPhotoClick)
    val latestToggle = rememberUpdatedState(onToggleSelection)
    val latestLongPress = rememberUpdatedState(onLongPressPhoto)
    val latestSwipeStart = rememberUpdatedState(onStartSwipeSelect)
    val latestDragSelect = rememberUpdatedState(onDragSelect)
    val latestDragEnd = rememberUpdatedState(onDragSelectEnd)

    LazyVerticalGrid(
        columns = GridCells.Fixed(3),
        state = state,
        contentPadding = PaddingValues(bottom = dockListBottomPadding()),
        horizontalArrangement = Arrangement.spacedBy(Dimens.GridGap),
        verticalArrangement = Arrangement.spacedBy(Dimens.GridGap),
        modifier = modifier
            .fillMaxSize()
            .gridScrollTapGuard()
            .onGloballyPositioned { coordinates ->
                val origin = coordinates.positionInRoot()
                hitRects.originX = origin.x
                hitRects.originY = origin.y
            }
            .photoGridGestures(
                state = state,
                selecting = isSelectionMode,
                onTap = { id ->
                    val photo = latestPhotos.value.firstOrNull { it.id == id } ?: return@photoGridGestures
                    if (latestSelectionMode.value) {
                        latestToggle.value(photo)
                    } else if (tapsSettled()) {
                        latestPhotoClick.value(photo)
                    }
                },
                onLongPress = { id ->
                    val started = (latestSelectionMode.value || tapsSettled()) && latestLongPress.value(id)
                    if (started) Haptics.longPress(view)
                    started
                },
                onDragStart = { id ->
                    val started = latestSwipeStart.value(id)
                    if (started) Haptics.hoverTick(view)
                    started
                },
                onDrag = { anchor, current ->
                    latestDragSelect.value(anchor, current)
                    Haptics.hoverTick(view)
                },
                onDragEnd = { latestDragEnd.value() },
                hitRects = hitRects,
                topEdgeInsetPx = topEdgeInsetPx,
            ),
    ) {
        item(key = "header", span = { GridItemSpan(maxLineSpan) }, contentType = "header") { header() }
        items(photos, key = { it.id }, contentType = { "photo" }) { photo ->
            TrashPhotoItem(
                photo = photo,
                isSelected = photo.id in selectedPhotoIds,
                isSelectionMode = isSelectionMode,
                onPhotoClick = onPhotoClick,
                onToggleSelection = onToggleSelection,
                hitRects = hitRects,
                onLongPress = onLongPressPhoto,
            )
        }
    }
}
