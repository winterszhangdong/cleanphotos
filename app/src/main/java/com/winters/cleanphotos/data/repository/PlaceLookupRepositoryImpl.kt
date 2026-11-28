package com.winters.cleanphotos.data.repository

import com.winters.cleanphotos.core.coroutines.IoDispatcher
import com.winters.cleanphotos.data.datasource.ExifLocationDataSource
import com.winters.cleanphotos.data.datasource.OfflinePlaceDataSource
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.model.SmartFilterRules
import com.winters.cleanphotos.domain.repository.PlaceLookupRepository
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.coroutineContext

@Singleton
class PlaceLookupRepositoryImpl @Inject constructor(
    private val offlinePlaceDataSource: OfflinePlaceDataSource,
    private val exifLocationDataSource: ExifLocationDataSource,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher,
) : PlaceLookupRepository {

    override suspend fun resolveDayPlace(photos: List<PhotoItem>): PlaceName? {
        if (photos.isEmpty()) return null
        return withContext(ioDispatcher) {
            val index = offlinePlaceDataSource.getIndex() ?: return@withContext null
            val preferred = photos.filter { !SmartFilterRules.isScreenshot(it) && !SmartFilterRules.isChatApp(it) }
            val pool = if (preferred.isNotEmpty()) preferred else photos
            val sampled = uniformSample(pool, MAX_EXIF_SAMPLES)
            val coords = ArrayList<Pair<Double, Double>>(sampled.size)
            for (photo in sampled) {
                coroutineContext.ensureActive()
                val latLon = exifLocationDataSource.extractLatLon(photo) ?: continue
                coords.add(latLon)
            }
            if (coords.isEmpty()) return@withContext null
            coroutineContext.ensureActive()
            index.dominantPlace(coords)
        }
    }

    private fun <T> uniformSample(items: List<T>, limit: Int): List<T> {
        if (items.size <= limit) return items
        val last = items.size - 1
        return List(limit) { k -> items[(k * last) / (limit - 1)] }
    }

    private companion object {
        const val MAX_EXIF_SAMPLES = 40
    }
}
