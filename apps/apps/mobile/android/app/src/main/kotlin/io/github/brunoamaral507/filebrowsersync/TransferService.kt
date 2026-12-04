package io.github.brunoamaral507.filebrowsersync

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

/**
 * Holds the app's network and CPU while a file is moving, with the screen off
 * or another app in front: Android cuts both otherwise. It does nothing
 * itself — the transfer is Dart's. "dataSync" may run 6 h a day (Android 15+).
 * Every method runs on the main thread.
 */
class TransferService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = pending
        try {
            if (n != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else if (n != null) {
                startForeground(ID, n)
            }
        } catch (e: IllegalStateException) {
            // Not allowed any more (the day's 6 h are used up).
            stop()
            return START_NOT_STICKY
        }
        // Asked to hide before it had started: only now may it stop.
        if (n == null || !wanted) {
            stop()
            return START_NOT_STICKY
        }
        state = State.RUNNING
        if (wakeLock == null) {
            wakeLock =
                getSystemService(PowerManager::class.java)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "fbsync:transfer")
                    .apply { acquire(6 * 60 * 60 * 1000L) }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) = stop()

    override fun onTaskRemoved(rootIntent: Intent?) = stop()

    private fun stop() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        state = State.STOPPED
        super.onDestroy()
    }

    private enum class State { STOPPED, STARTING, RUNNING }

    companion object {
        private const val ID = 1002
        private const val DONE_ID = 1003
        private const val CHANNEL = "sync_transfer"
        private var state = State.STOPPED
        private var wanted = false
        private var pending: Notification? = null

        private fun builder(context: Context, channel: String): Notification.Builder {
            val manager = context.getSystemService(NotificationManager::class.java)
            val builder =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    manager.createNotificationChannel(
                        NotificationChannel(CHANNEL, channel, NotificationManager.IMPORTANCE_LOW),
                    )
                    Notification.Builder(context, CHANNEL)
                } else {
                    @Suppress("DEPRECATION")
                    Notification.Builder(context)
                }
            val open =
                PendingIntent.getActivity(
                    context,
                    0,
                    context.packageManager.getLaunchIntentForPackage(context.packageName),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
            return builder.setContentIntent(open)
        }

        /** Ends the transfer and leaves a notice that stays until dismissed. */
        fun done(context: Context, channel: String, title: String, text: String) {
            hide(context)
            val n =
                builder(context, channel)
                    .setSmallIcon(android.R.drawable.stat_sys_upload_done)
                    .setContentTitle(title)
                    .setContentText(text)
                    .setAutoCancel(true)
                    .build()
            context.getSystemService(NotificationManager::class.java).notify(DONE_ID, n)
        }

        fun show(context: Context, channel: String, title: String, text: String, percent: Int) {
            val manager = context.getSystemService(NotificationManager::class.java)
            // A new transfer replaces the last one's notice.
            manager.cancel(DONE_ID)
            val n =
                builder(context, channel)
                    .setSmallIcon(android.R.drawable.stat_notify_sync)
                    .setContentTitle(title)
                    .setContentText(text)
                    .setOngoing(true)
                    .setOnlyAlertOnce(true)
                    .apply { if (percent >= 0) setProgress(100, percent, false) }
                    .build()
            wanted = true
            pending = n
            when (state) {
                State.RUNNING -> manager.notify(ID, n)
                State.STARTING -> {}
                State.STOPPED -> {
                    val intent = Intent(context, TransferService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(intent)
                    } else {
                        context.startService(intent)
                    }
                    state = State.STARTING
                }
            }
        }

        fun hide(context: Context) {
            wanted = false
            if (state == State.RUNNING) {
                context.stopService(Intent(context, TransferService::class.java))
            }
        }
    }
}
