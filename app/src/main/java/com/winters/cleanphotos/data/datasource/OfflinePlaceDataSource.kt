package com.winters.cleanphotos.data.datasource

import android.content.Context
import android.util.Log
import com.winters.cleanphotos.domain.rules.OfflinePlaceIndex
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton

/** 懒加载 `assets/places_v1.bin`，纯离线城市/县区索引数据源。 */
@Singleton
class OfflinePlaceDataSource @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val lock = Any()
    @Volatile
    private var loaded = false
    private var cachedIndex: OfflinePlaceIndex? = null

    fun getIndex(): OfflinePlaceIndex? {
        if (loaded) return cachedIndex
        val built = try {
            context.assets.open(ASSET_NAME).use { input ->
                OfflinePlaceIndex.fromBytes(input.readBytes())
            }
        } catch (e: IOException) {
            Log.w(TAG, "读取离线地名表失败", e)
            null
        }
        synchronized(lock) {
            if (!loaded) {
                cachedIndex = built
                loaded = true
            }
            return cachedIndex
        }
    }

    private companion object {
        const val TAG = "OfflinePlaceDS"
        const val ASSET_NAME = "places_v1.bin"
    }
}
