package com.winters.cleanphotos.domain.usecase

import com.winters.cleanphotos.domain.model.PhotoAction
import com.winters.cleanphotos.domain.model.PhotoActionType
import com.winters.cleanphotos.domain.model.PhotoOperationResult
import com.winters.cleanphotos.domain.repository.ReviewRepository
import javax.inject.Inject

/**
 * 撤回照片操作。
 *
 * 撤回逻辑：
 * - Favorite（收藏）→ 取消收藏（removeFavorite）
 * - Unfavorite（取消收藏）→ 恢复收藏（favorite）
 * - FileToAlbum（归入相册）→ 移除待写入条目并恢复收藏快照
 * - MoveToTrash（移入垃圾桶）→ 从垃圾桶恢复
 */
class UndoPhotoActionUseCase @Inject constructor(
    private val favoritePhotoUseCase: FavoritePhotoUseCase,
    private val removeFavoritePhotoUseCase: RemoveFavoritePhotoUseCase,
    private val restorePhotoFromTrashUseCase: RestorePhotoFromTrashUseCase,
    private val reviewRepository: ReviewRepository,
) {
    suspend operator fun invoke(action: PhotoAction): PhotoOperationResult {
        return when (action.actionType) {
            PhotoActionType.Favorite -> removeFavoritePhotoUseCase(action.photo)
            PhotoActionType.Unfavorite -> favoritePhotoUseCase(action.photo)
            PhotoActionType.FileToAlbum -> reviewRepository.undoPendingFiling(action.photo)
            PhotoActionType.MoveToTrash -> restorePhotoFromTrashUseCase(action.photo)
        }
    }
}
