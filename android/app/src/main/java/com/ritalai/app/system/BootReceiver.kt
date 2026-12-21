package com.ritalai.app.system

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import com.ritalai.app.RitalApplication
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val app = context.applicationContext as RitalApplication
                val s = app.settingsStore.settings.first()
                if (s.showFloatingBubble && s.startBubbleOnBoot && Settings.canDrawOverlays(context)) {
                    FloatingBubbleService.start(context)
                }
            } finally {
                pending.finish()
            }
        }
    }
}
