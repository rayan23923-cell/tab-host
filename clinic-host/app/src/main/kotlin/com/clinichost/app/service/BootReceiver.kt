package com.clinichost.app.service

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        if (ServerSettingsStore(context.applicationContext).autoStartOnBoot) {
            ClinicHostForegroundService.start(context.applicationContext)
        }
    }
}
