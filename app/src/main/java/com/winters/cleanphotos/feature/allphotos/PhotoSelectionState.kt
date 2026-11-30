package com.winters.cleanphotos.feature.allphotos

import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.text.UiText
import com.winters.cleanphotos.domain.model.BatchAction
import com.winters.cleanphotos.domain.model.BatchActionType

/** 照片页撤回胶囊。 [deadlineUptimeMillis] 是这次批量动作的到期时刻，切范围或切 tab 不重新计算。 */
data class BatchUndo(val seq: Long, val action: BatchAction, val title: UiText, val deadlineUptimeMillis: Long)

/**
 * 照片页多选状态。选中集合非空或正在免长按减选拖选期间为多选模式；手指松开后若仍为空则退出。
 */
data class PhotoSelectionState(
    val selectedIds: Set<Long> = emptySet(),
    /** 选中的全部已收藏：「收藏」按钮变成空心琥珀「取消收藏」。 */
    val allSelectedFavorite: Boolean = false,
    val selectedVideoCount: Int = 0,
    val hasNonVideoSelected: Boolean = false,
    val isProcessing: Boolean = false,
    val isDragSelecting: Boolean = false,
    val undo: BatchUndo? = null,
) {
    val isSelecting: Boolean get() = selectedIds.isNotEmpty() || isDragSelecting
    val count: Int get() = selectedIds.size
}

/** 撤回胶囊主文案（只写实际改变的张数，不写副文案）。 */
fun batchUndoTitle(action: BatchAction): UiText = when (action.type) {
    BatchActionType.Favorite -> UiText.Plural(R.plurals.batch_undo_favorite, action.count)
    BatchActionType.Unfavorite -> UiText.Plural(R.plurals.batch_undo_unfavorite, action.count)
    BatchActionType.MoveToTrash -> UiText.Plural(R.plurals.batch_undo_trash, action.count)
}
