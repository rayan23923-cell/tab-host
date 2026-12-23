package com.clinichost.app.service

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.util.Log
import java.io.File

/**
 * Whether this device is the clinic's server, as opposed to a device that only has the server
 * edition of the clinic app installed.
 *
 * The bundled server's auto-start is on by default, so every phone with the server edition used to
 * start an empty server of its own at each boot. Clinic apps then found those empty servers and
 * connected to them whenever the real server was away for a moment. So the bundled copy starts by
 * itself (after a boot or an update) only where the server has really been used. Starting it by
 * hand always works, and counts as using it from then on.
 */
object ServerUse {
    /** Also read by the clinic app (MainActivity's "serverInUse"). */
    const val MARKER = "server-in-use"
    private const val TAG = "ServerUse"

    fun markUsed(context: Context) {
        runCatching { File(context.filesDir, MARKER).createNewFile() }
    }

    fun isUsed(context: Context): Boolean {
        if (!ServerMove.isBundled(context)) return true
        if (ServerMove.movedAway(context)) return false
        if (File(context.filesDir, MARKER).exists()) return true
        // Installed before the marker existed: someone has signed in to this server, or it has patients.
        val db = File(context.filesDir, "clinicsystem.db")
        val used = db.exists() && hasClinicData(db)
        if (used) markUsed(context)
        return used
    }

    /** When the database can't be read, answers true: the clinic's server must never stay off by mistake. */
    private fun hasClinicData(file: File): Boolean = runCatching {
        SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
            db.rawQuery("SELECT EXISTS(SELECT 1 FROM refresh_tokens) OR EXISTS(SELECT 1 FROM patients)", null)
                .use { it.moveToFirst() && it.getInt(0) != 0 }
        }
    }.onFailure { Log.w(TAG, "Could not look into the server's database", it) }.getOrDefault(true)
}
