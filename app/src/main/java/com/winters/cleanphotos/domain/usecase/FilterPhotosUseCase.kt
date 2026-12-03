package com.winters.cleanphotos.domain.usecase

import com.winters.cleanphotos.domain.model.PhotoFilterMode
import com.winters.cleanphotos.domain.model.PhotoFilterRules
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.UnfiledFilterRules
import com.winters.cleanphotos.domain.repository.SeenStateRepository
import kotlinx.coroutines.flow.first
import java.time.LocalDate
import javax.inject.Inject

/**
 * 先按范围筛，再按需叠加「只看没看过」和「只看未归档」。
 * 「看过」状态只经由 [SeenStateRepository] 读取。
 * 已经在流里拿到 seenIds 的调用方用纯函数版本，保证同一帧数据一致。
 */
class FilterPhotosUseCase @Inject constructor(
    private val seenStateRepository: SeenStateRepository,
) {
    suspend operator fun invoke(
        photos: List<PhotoItem>,
        filterMode: PhotoFilterMode,
        unseenOnly: Boolean = false,
        unfiledOnly: Boolean = false,
        pendingFilingIds: Set<Long> = emptySet(),
    ): List<PhotoItem> {
        val today = LocalDate.now()
        return invoke(photos, filterMode, seenStateRepository.observeSeenIds().first(), unseenOnly, today, unfiledOnly, pendingFilingIds)
    }

    operator fun invoke(
        photos: List<PhotoItem>,
        filterMode: PhotoFilterMode,
        seenIds: Set<Long>,
        unseenOnly: Boolean = false,
        today: LocalDate,
        unfiledOnly: Boolean = false,
        pendingFilingIds: Set<Long> = emptySet(),
    ): List<PhotoItem> {
        // AllPhotos 每张都命中。filter 会把整表再复制一遍；照片页留在返回栈里时，清理页每次滑动都重算这里。
        val ranged = if (filterMode == PhotoFilterMode.AllPhotos) {
            photos
        } else {
            photos.filter { PhotoFilterRules.matches(it, filterMode, today) }
        }
        return applyToggles(ranged, seenIds, unseenOnly, pendingFilingIds, unfiledOnly)
    }

    fun applyToggles(
        photos: List<PhotoItem>,
        seenIds: Set<Long>,
        unseenOnly: Boolean,
        pendingFilingIds: Set<Long>,
        unfiledOnly: Boolean,
    ): List<PhotoItem> {
        if (!unseenOnly && !unfiledOnly) return photos
        return photos.filter {
            (!unseenOnly || it.id !in seenIds) && (!unfiledOnly || UnfiledFilterRules.matches(it, pendingFilingIds))
        }
    }
}
