package com.hangyeolseed.farmfinder_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class SearchKeepAliveService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        val title = intent?.getStringExtra(EXTRA_TITLE)?.ifBlank { DEFAULT_TITLE } ?: DEFAULT_TITLE
        val body = intent?.getStringExtra(EXTRA_BODY)?.ifBlank { DEFAULT_BODY } ?: DEFAULT_BODY
        ensureChannel(this)
        val notification = buildNotification(this, title, body)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isRunning = true
            acquireWakeLock()
        } catch (_: Exception) {
            isRunning = false
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        releaseWakeLock()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        super.onDestroy()
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            wakeLock = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "FarmFinder:SearchKeepAlive"
            ).apply {
                setReferenceCounted(false)
                // Cap at 15 minutes as a safety guard against accidental lock retention.
                acquire(15 * 60 * 1000L)
            }
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {}
        wakeLock = null
    }

    companion object {
        const val CHANNEL_ID = "farmfinder_search_channel"
        const val NOTIFICATION_ID = 4102
        const val ACTION_START = "com.hangyeolseed.farmfinder.SEARCH_START"
        const val ACTION_STOP = "com.hangyeolseed.farmfinder.SEARCH_STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val DEFAULT_TITLE = "FarmFinder 검색 진행 중"
        const val DEFAULT_BODY = "다른 앱을 사용해도 농가 검색이 계속 진행됩니다."

        @Volatile
        var isRunning: Boolean = false

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (nm.getNotificationChannel(CHANNEL_ID) != null) return
            val ch = NotificationChannel(
                CHANNEL_ID,
                "FarmFinder 검색 진행",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "다른 앱으로 전환해도 FarmFinder 검색이 끊기지 않도록 유지합니다."
                setShowBadge(false)
            }
            nm.createNotificationChannel(ch)
        }

        fun buildNotification(context: Context, title: String, body: String): Notification {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            val pendingIntent = if (launchIntent != null) {
                PendingIntent.getActivity(context, 0, launchIntent, piFlags)
            } else {
                null
            }
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            builder
                .setContentTitle(title)
                .setContentText(body)
                .setSmallIcon(context.applicationInfo.icon)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
            if (pendingIntent != null) {
                builder.setContentIntent(pendingIntent)
            }
            return builder.build()
        }

        fun updateNotification(context: Context, title: String, body: String) {
            if (!isRunning) return
            try {
                ensureChannel(context)
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                nm.notify(
                    NOTIFICATION_ID,
                    buildNotification(
                        context,
                        title.ifBlank { DEFAULT_TITLE },
                        body.ifBlank { DEFAULT_BODY }
                    )
                )
            } catch (_: Exception) {}
        }
    }
}
