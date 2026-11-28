package com.winters.cleanphotos.data.datasource

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.exifinterface.media.ExifInterface
import com.winters.cleanphotos.core.permission.PermissionChecker
import com.winters.cleanphotos.domain.model.MediaType
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.rules.OfflinePlaceIndex
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.abs

/** 读取本地照片 EXIF 或视频 ISO-6709 经纬度。无 ACCESS_MEDIA_LOCATION 或文件缺失时静默返回 null。 */
@Singleton
class ExifLocationDataSource @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    fun extractLatLon(photo: PhotoItem): Pair<Double, Double>? {
        if (!PermissionChecker.hasMediaLocationPermission(context)) return null
        val targetUri = originalUri(photo.uri)
        return when (photo.mediaType) {
            MediaType.Video -> readVideoLocation(targetUri, fallback = photo.uri)
            MediaType.Image -> readImageLocation(targetUri, fallback = photo.uri)
        }
    }

    private fun originalUri(uri: Uri): Uri {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return uri
        return try {
            MediaStore.setRequireOriginal(uri)
        } catch (_: UnsupportedOperationException) {
            uri
        } catch (_: IllegalArgumentException) {
            uri
        }
    }

    private fun readImageLocation(uri: Uri, fallback: Uri): Pair<Double, Double>? {
        val latLong = try {
            openExifLatLong(uri)
        } catch (_: UnsupportedOperationException) {
            if (uri == fallback) return null
            try {
                openExifLatLong(fallback)
            } catch (_: SecurityException) {
                return null
            } catch (_: IOException) {
                return null
            } catch (_: IllegalArgumentException) {
                return null
            }
        } catch (_: SecurityException) {
            return null
        } catch (_: IOException) {
            return null
        } catch (_: IllegalArgumentException) {
            return null
        } ?: return null
        if (latLong.size < 2) return null
        val lat = latLong[0]
        val lon = latLong[1]
        if (!lat.isFinite() || !lon.isFinite()) return null
        if (abs(lat) > 90.0 || abs(lon) > 180.0) return null
        if (abs(lat) < 0.0001 && abs(lon) < 0.0001) return null
        return lat to lon
    }

    private fun openExifLatLong(uri: Uri): DoubleArray? =
        context.contentResolver.openInputStream(uri)?.use { stream ->
            ExifInterface(stream).latLong
        }

    private fun readVideoLocation(uri: Uri, fallback: Uri): Pair<Double, Double>? {
        return try {
            extractVideoLocation(uri)
        } catch (e: RuntimeException) {
            if (uri != fallback && (e is UnsupportedOperationException || e is IllegalArgumentException)) {
                safeExtractVideoLocation(fallback)
            } else {
                null
            }
        }
    }

    private fun safeExtractVideoLocation(uri: Uri): Pair<Double, Double>? = try {
        extractVideoLocation(uri)
    } catch (_: RuntimeException) {
        null
    }

    private fun extractVideoLocation(uri: Uri): Pair<Double, Double>? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(context, uri)
            val raw = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_LOCATION)
            OfflinePlaceIndex.parseIso6709Location(raw)
        } finally {
            runCatching { retriever.release() }
        }
    }
}
