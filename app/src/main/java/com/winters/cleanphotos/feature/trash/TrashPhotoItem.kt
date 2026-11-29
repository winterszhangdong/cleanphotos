package com.winters.cleanphotos.feature.trash

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.core.graphics.drawable.toDrawable
import coil.imageLoader
import coil.memory.MemoryCache
import coil.request.ImageRequest
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.ApiTier
import com.winters.cleanphotos.core.design.DarkroomColors
import com.winters.cleanphotos.core.design.DarkroomText
import com.winters.cleanphotos.core.design.Dimens
import com.winters.cleanphotos.core.design.PhotoTile
import com.winters.cleanphotos.core.design.SelectionCheck
import com.winters.cleanphotos.core.design.animateSelectPick
import com.winters.cleanphotos.core.design.photoThumbKey
import com.winters.cleanphotos.core.design.saturateBrightness
import com.winters.cleanphotos.core.design.selectedShrink
import com.winters.cleanphotos.core.image.GridThumb
import com.winters.cleanphotos.core.locale.currentLocale
import com.winters.cleanphotos.core.util.FileSizeFormatter
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.isRawFileName
import com.winters.cleanphotos.domain.model.photoMarkLine
import com.winters.cleanphotos.feature.allphotos.PhotoHitRects

/** 垃圾桶缩略图降饱和压暗：saturate(0.7) brightness(0.86)。 */
private const val TRASH_SATURATION = 0.7f
private const val TRASH_BRIGHTNESS = 0.86f

/**
 * 垃圾桶三列格子。右下角等宽大小；多选选中时照片缩到 0.86、圆角 6、恢复原色，右上相纸白勾（决定 8，160ms）。
 */
@Composable
fun TrashPhotoItem(
    photo: PhotoItem,
    isSelected: Boolean,
    isSelectionMode: Boolean,
    onPhotoClick: (PhotoItem) -> Unit,
    onToggleSelection: (PhotoItem) -> Unit,
    modifier: Modifier = Modifier,
    /** 清空溶解进度（0..1，已过曲线）；null 表示不在溶解。 */
    dissolveProgress: (() -> Float)? = null,
    tier: ApiTier = ApiTier.Current,
    hitRects: PhotoHitRects? = null,
    onLongPress: ((Long) -> Boolean)? = null,
) {
    if (hitRects != null) {
        DisposableEffect(photo.id) {
            onDispose { hitRects.remove(photo.id) }
        }
    }
    val pickState = animateSelectPick(isSelected, label = "trash-pick")
    val pick = pickState.value
    val saturation = TRASH_SATURATION + (1f - TRASH_SATURATION) * pick
    val brightness = TRASH_BRIGHTNESS + (1f - TRASH_BRIGHTNESS) * pick
    val showSize = photo.size != null && !isSelected && photo.durationMs == null
    val context = LocalContext.current
    val resources = LocalResources.current
    val model = remember(context, resources, photo.id, photo.uri) {
        val thumbKey = photoThumbKey(photo.id)
        val cachedThumb = context.imageLoader.memoryCache?.get(MemoryCache.Key(thumbKey))?.bitmap
        ImageRequest.Builder(context)
            .data(GridThumb(photo.uri))
            // 三列格子更宽。首页小图先上屏，清晰图按垃圾桶的尺寸单独缓存。
            .memoryCacheKey("trash-$thumbKey")
            .placeholderMemoryCacheKey(thumbKey)
            .error(cachedThumb?.toDrawable(resources))
            .allowRgb565(true)
            .crossfade(false)
            .build()
    }
    PhotoTile(
        model = model,
        contentDescription = photo.displayName,
        isVideo = photo.mediaType == MediaType.Video,
        durationMs = photo.durationMs,
        sizeLabel = photoMarkLine(
            rawLabel = stringResource(R.string.mark_raw).takeIf { isRawFileName(photo.displayName) },
            motionLabel = null,
        ),
        overlayBadge = showSize,
        modifier = modifier
            .then(if (dissolveProgress != null) Modifier.dissolveLayer(dissolveProgress, tier) else Modifier)
            .then(if (isSelectionMode) Modifier.background(DarkroomColors.Room) else Modifier)
            .then(if (hitRects != null) Modifier.onGloballyPositioned { hitRects.put(photo.id, it.boundsInRoot()) } else Modifier)
            .then(
                if (hitRects != null && dissolveProgress == null) {
                    Modifier.semantics {
                        onClick { if (isSelectionMode) onToggleSelection(photo) else onPhotoClick(photo); true }
                        if (onLongPress != null) onLongClick { onLongPress(photo.id) }
                        if (isSelectionMode) selected = isSelected
                    }
                } else Modifier
            ),
        colorFilter = saturateBrightness(saturation, brightness),
        imageModifier = Modifier.selectedShrink { pickState.value },
        onClick = if (dissolveProgress != null || hitRects != null) null else ({ if (isSelectionMode) onToggleSelection(photo) else onPhotoClick(photo) }),
    ) {
        // 视频右下角是时长；再叠文件大小会盖住它。showSize 已经排除了没大小的格子。
        if (showSize) {
            Text(
                FileSizeFormatter.format(checkNotNull(photo.size), currentLocale()),
                style = DarkroomText.TileSize,
                modifier = Modifier.align(Alignment.BottomEnd).padding(end = Dimens.TileLabelInset, bottom = Dimens.TileLabelInset),
            )
        }
        SelectionCheck(isSelected)
    }
}
