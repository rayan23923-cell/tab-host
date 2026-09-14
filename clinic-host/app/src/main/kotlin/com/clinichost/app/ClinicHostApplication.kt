package com.clinichost.app

import android.app.Application
import com.clinichost.app.service.BackupWorker
import com.clinichost.app.service.ServerSettingsStore

class ClinicHostApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Re-arms the periodic work request every process start (enqueueUniquePeriodicWork with
        // KEEP is a no-op if it's already scheduled) — otherwise a setting saved as "on" would
        // only actually be scheduled again if the user happened to revisit this screen and
        // re-toggle it, rather than surviving a reboot or the app process being killed and
        // restarted on its own (e.g. by BootReceiver).
        if (ServerSettingsStore(this).autoBackupEnabled) {
            BackupWorker.schedule(this)
        }
    }
}
