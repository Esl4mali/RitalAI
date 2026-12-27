package com.ritalai.app.system

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import com.ritalai.app.RitalApplication
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.cancellation.CancellationException

/** Brings the bubble back after a restart (when the user asked for it) and after an app update. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val afterUpdate = intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        if (!afterUpdate && intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val pending = goAsync()
        val handler = CoroutineExceptionHandler { _, _ -> }
        CoroutineScope(Dispatchers.IO + handler).launch {
            try {
                withTimeout(8_000L) {
                    val app = context.applicationContext as RitalApplication
                    val s = app.settingsStore.settings.first()
                    val wanted = s.showFloatingBubble && (afterUpdate || s.startBubbleOnBoot)
                    if (wanted && Settings.canDrawOverlays(context)) {
                        if (!FloatingBubbleService.start(context)) {
                            FloatingBubbleService.postRestoreNotification(context)
                        }
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                // Android 15/16 may block background specialUse FGS at boot; fail gracefully.
                runCatching { FloatingBubbleService.postRestoreNotification(context) }
            } finally {
                pending.finish()
            }
        }
    }
}
