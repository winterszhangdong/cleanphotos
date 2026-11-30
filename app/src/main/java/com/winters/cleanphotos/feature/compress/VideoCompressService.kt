package com.winters.cleanphotos.feature.compress

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.winters.cleanphotos.R
import com.winters.cleanphotos.core.design.ApiTier
import dagger.hilt.android.AndroidEntryPoint
import javax.inject.Inject

/** 压缩进行时保住进程。通知上有进度和取消。离开清理页不停止这次任务。 */
@AndroidEntryPoint
class VideoCompressService : Service(), CompressForegroundHost {
    @Inject lateinit var controller: ForegroundVideoCompressController

    private var shownKey: Triple<Int, Int, Int>? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            controller.stopRemaining()
            return START_NOT_STICKY
        }
        promote(index = 1, total = 1, percent = 0)
        controller.attach(this)
        return START_NOT_STICKY
    }

    override fun showProgress(index: Int, total: Int, percent: Int) {
        val key = Triple(index, total, percent)
        if (key == shownKey) return
        shownKey = key
        // 13 及以上没允许通知时，这次更新不会进通知栏。不能无检查地 notify，Lint 会让构建失败。
        // 进程仍由 startForeground 保住，页内百分比照常走。
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, buildNotification(index, total, percent))
    }

    override fun shutdown() {
        shownKey = null
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun promote(index: Int, total: Int, percent: Int) {
        ensureChannel()
        val notification = buildNotification(index, total, percent)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Core 1.16 的 ServiceCompat 会过滤掉 mediaProcessing，Android 14+ 拒绝类型为空的服务。
            startForeground(NOTIFICATION_ID, notification, ApiTier.Current.compressForegroundServiceType)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, getString(R.string.compress_channel), NotificationManager.IMPORTANCE_LOW),
        )
    }

    private fun buildNotification(index: Int, total: Int, percent: Int): Notification {
        val cancel = PendingIntent.getService(
            this,
            0,
            Intent(this, VideoCompressService::class.java).setAction(ACTION_CANCEL),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val contentText = if (total > 1) {
            getString(R.string.compress_notif_batch_progress, index, total, percent)
        } else {
            getString(R.string.compress_progress, percent)
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(getString(R.string.compress_notif_title))
            .setContentText(contentText)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, percent, false)
            .addAction(R.drawable.ic_launcher_foreground, getString(R.string.compress_notif_stop), cancel)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "video_compress"
        private const val NOTIFICATION_ID = 41
        const val ACTION_CANCEL = "com.winters.cleanphotos.action.CANCEL_COMPRESS"
    }
}
