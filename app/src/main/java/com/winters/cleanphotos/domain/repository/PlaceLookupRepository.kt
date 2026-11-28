package com.winters.cleanphotos.domain.repository

import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaceName

interface PlaceLookupRepository {
    /** 纯离线解析某天媒体列表的主导城市/县区；无定位权限、无坐标或未命中返回 null。 */
    suspend fun resolveDayPlace(photos: List<PhotoItem>): PlaceName?
}
