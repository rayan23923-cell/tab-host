package com.clinichost.app

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import com.clinichost.app.service.BackupWorker
import com.clinichost.app.service.ServerSettingsStore

/**
 * Runs this module's once-per-process startup work. It used to live in a custom
 * `Application` subclass, but this module is now a library that is also bundled inside
 * clinic-app (whose `Application` is Flutter's), and an app can only have one `Application`
 * class. A no-op ContentProvider declared in this library's manifest gets the same
 * "runs on every process start, before any activity/service/receiver" guarantee in whichever
 * app it ends up in — the standard pattern for libraries (androidx.startup works the same way).
 */
class ClinicHostInitProvider : ContentProvider() {
    override fun onCreate(): Boolean {
        val context = context ?: return false
        // Re-arms the periodic work request every process start (enqueueUniquePeriodicWork with
        // KEEP is a no-op if it's already scheduled) — otherwise a setting saved as "on" would
        // only actually be scheduled again if the user happened to revisit this screen and
        // re-toggle it, rather than surviving a reboot or the app process being killed and
        // restarted on its own (e.g. by BootReceiver).
        // The bundled copy of the server, once moved to the standalone app, does nothing anymore.
        if (com.clinichost.app.service.ServerMove.movedAway(context)) return true
        // Leaves the marker the clinic app reads, for a server used before the marker existed.
        com.clinichost.app.service.ServerUse.isUsed(context)
        if (ServerSettingsStore(context).autoBackupEnabled) {
            BackupWorker.schedule(context)
        }
        // Standalone server app only: its own update checks (no-op inside clinic-app).
        com.clinichost.app.update.UpdateWorker.schedule(context)
        return true
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
