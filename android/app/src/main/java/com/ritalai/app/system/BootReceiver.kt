package com.ritalai.app.system

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.core.app.NotificationCompat
import com.ritalai.app.MainActivity
import com.ritalai.app.R
import com.ritalai.app.RitalApplication
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val pending = goAsync()
        val handler = CoroutineExceptionHandler { _, _ -> }
        CoroutineScope(Dispatchers.IO + handler).launch {
            try {
                val app = context.applicationContext as RitalApplication
                val s = app.settingsStore.settings.first()
                if (s.showFloatingBubble && s.startBubbleOnBoot && Settings.canDrawOverlays(context)) {
                    val started = FloatingBubbleService.start(context)
                    if (!started) {
                        postRestoreNotification(context)
                    }
                }
            } catch (_: Exception) {
                // Android 15/16 may block background specialUse FGS at boot; fail gracefully.
                runCatching { postRestoreNotification(context) }
            } finally {
                pending.finish()
            }
        }
    }

    private fun postRestoreNotification(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            FloatingBubbleService.CHANNEL_ID,
            context.getString(R.string.bubble_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
            setSound(null, null)
        }
        nm.createNotificationChannel(channel)
        val openPi = PendingIntent.getActivity(
            context,
            42,
            Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notif = NotificationCompat.Builder(context, FloatingBubbleService.CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_tile_rital)
            .setContentTitle(context.getString(R.string.restore_bubble_title))
            .setContentText(context.getString(R.string.restore_bubble_text))
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .build()
        nm.notify(4103, notif)
    }
}
