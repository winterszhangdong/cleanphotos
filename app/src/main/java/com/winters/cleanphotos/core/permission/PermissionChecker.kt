package com.winters.cleanphotos.core.permission

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat

object PermissionChecker {
    /** 完整访问，或 Android 14+ 的「只选部分照片」都算可用。仍只看图片权限，不要求视频。 */
    fun hasPhotoPermission(context: Context): Boolean =
        isPhotoPermissionGranted(Build.VERSION.SDK_INT) { granted(context, it) }

    /**
     * 完整访问：查询结果就是整个图库，才能据此判断哪些条目已被外部删除。
     * Android 13+ 必须图片和视频都已授权，否则查询不含视频，失效清理会误删视频的收藏 / 看过 / 垃圾桶记录。
     */
    fun hasFullPhotoAccess(context: Context): Boolean =
        isFullPhotoAccess(Build.VERSION.SDK_INT) { granted(context, it) }

    /** 能否查询视频表。Android 14 的部分访问也能读到用户选中的视频。 */
    fun canReadVideos(context: Context): Boolean =
        isVideoReadable(Build.VERSION.SDK_INT) { granted(context, it) }

    /** 能否读取未脱敏的媒体 EXIF / 位置信息（Android 10+ 需 ACCESS_MEDIA_LOCATION；拒绝时静默省略地名）。 */
    fun hasMediaLocationPermission(context: Context): Boolean =
        isMediaLocationGranted(Build.VERSION.SDK_INT) { granted(context, it) }

    fun getRequiredPermission(): String = requiredPermission(Build.VERSION.SDK_INT)

    /** 系统授权弹窗请求的权限组；Android 13+ 带上视频，14+ 再带部分访问，10+ 带上媒体定位。 */
    fun requestPermissions(): Array<String> = permissionsToRequest(Build.VERSION.SDK_INT)

    /**
     * Android 8–10 永久删除别的 App 拍的照片需要的运行时权限；11+ 走 createDeleteRequest，返回 null。
     * Android 10 配合清单里的 requestLegacyExternalStorage，否则要逐张处理 RecoverableSecurityException。
     */
    val legacyWritePermission: String?
        get() = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) Manifest.permission.WRITE_EXTERNAL_STORAGE else null

    fun hasLegacyWritePermission(context: Context): Boolean =
        legacyWritePermission?.let { granted(context, it) } ?: true

    /**
     * 压缩确认之后要不要弹出系统通知询问。
     * 12 及以下没有这项权限。已经允许，或系统记得已经拒绝过，都不再问。
     * 还没问过才问。划掉对话框不算拒绝，下次确认还会问。
     */
    fun shouldAskCompressNotification(context: Context): Boolean {
        val activity = context.findActivity()
        val deniedBefore = activity != null &&
            ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.POST_NOTIFICATIONS)
        return shouldAskCompressNotification(
            sdkInt = Build.VERSION.SDK_INT,
            granted = granted(context, Manifest.permission.POST_NOTIFICATIONS),
            deniedBefore = deniedBefore,
        )
    }

    /** 「只选部分照片」只在 Android 14+ 出现。 */
    val supportsPartialAccess: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE

    private fun granted(context: Context, permission: String) =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED
}

internal fun isPhotoPermissionGranted(sdkInt: Int, isGranted: (String) -> Boolean): Boolean {
    if (isGranted(requiredPermission(sdkInt))) return true
    return sdkInt >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
        isGranted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
}

internal fun isFullPhotoAccess(sdkInt: Int, isGranted: (String) -> Boolean): Boolean {
    if (sdkInt >= Build.VERSION_CODES.TIRAMISU) {
        return isGranted(Manifest.permission.READ_MEDIA_IMAGES) &&
            isGranted(Manifest.permission.READ_MEDIA_VIDEO)
    }
    return isGranted(Manifest.permission.READ_EXTERNAL_STORAGE)
}

internal fun isVideoReadable(sdkInt: Int, isGranted: (String) -> Boolean): Boolean {
    if (sdkInt >= Build.VERSION_CODES.TIRAMISU) {
        if (isGranted(Manifest.permission.READ_MEDIA_VIDEO)) return true
        return sdkInt >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            isGranted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
    }
    return isGranted(Manifest.permission.READ_EXTERNAL_STORAGE)
}

internal fun shouldAskCompressNotification(sdkInt: Int, granted: Boolean, deniedBefore: Boolean): Boolean {
    if (sdkInt < Build.VERSION_CODES.TIRAMISU) return false
    if (granted || deniedBefore) return false
    return true
}

internal fun isMediaLocationGranted(sdkInt: Int, isGranted: (String) -> Boolean): Boolean =
    if (sdkInt >= Build.VERSION_CODES.Q) isGranted(Manifest.permission.ACCESS_MEDIA_LOCATION) else true

internal fun permissionsToRequest(sdkInt: Int): Array<String> =
    when {
        sdkInt >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> arrayOf(
            Manifest.permission.READ_MEDIA_IMAGES,
            Manifest.permission.READ_MEDIA_VIDEO,
            Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
            Manifest.permission.ACCESS_MEDIA_LOCATION,
        )
        sdkInt >= Build.VERSION_CODES.TIRAMISU -> arrayOf(
            Manifest.permission.READ_MEDIA_IMAGES,
            Manifest.permission.READ_MEDIA_VIDEO,
            Manifest.permission.ACCESS_MEDIA_LOCATION,
        )
        sdkInt >= Build.VERSION_CODES.Q -> arrayOf(
            Manifest.permission.READ_EXTERNAL_STORAGE,
            Manifest.permission.ACCESS_MEDIA_LOCATION,
        )
        else -> arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
    }

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private fun requiredPermission(sdkInt: Int): String =
    if (sdkInt >= Build.VERSION_CODES.TIRAMISU) {
        Manifest.permission.READ_MEDIA_IMAGES
    } else {
        Manifest.permission.READ_EXTERNAL_STORAGE
    }
