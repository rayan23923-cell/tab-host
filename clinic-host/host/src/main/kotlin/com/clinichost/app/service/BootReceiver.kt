package com.clinichost.app.service

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        // Not on a device that merely has the server edition installed (see ServerUse).
        if (!ServerUse.isUsed(context.applicationContext)) return
        if (ServerSettingsStore(context.applicationContext).autoStartOnBoot) {
            ClinicHostForegroundService.start(context.applicationContext)
        }
    }
}
