package com.clinichost.app.service

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.util.Log
import com.clinichost.app.update.ServerUpdater
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * Moving the clinic server out of the clinic app and into its own app.
 *
 * The server used to ship inside the clinic app's "clinic + server" edition (package
 * com.example.mikrotik_manager). It is now its own app, "Clinic Host" (com.clinichost.app), with
 * its own versions and updates, so a clinic app update never restarts the server and a server
 * update never needs a new clinic app.
 *
 * Android keeps each app's files private, so the move goes through [ServerMoveProvider], which
 * only the standalone server app, signed with the same clinic key, may call:
 *
 * 1. The clinic app (its bundled "Clinic Host" screen) installs the standalone app and opens it.
 * 2. The standalone app asks the clinic app to stop its server (`prepare`, which also hands over
 *    every setting: port, admin login, HTTPS, hotspot, tunnel, and the JWT secret, so nobody is
 *    logged out), copies the database, uploads and certificates (`data.zip`), restores them, and
 *    starts the server on the same port.
 * 3. It tells the clinic app the move is done (`finish`). The clinic app keeps its old copy of the
 *    data untouched, but never starts its bundled server again ([movedAway]), and its next update
 *    installs the clinic-only edition.
 *
 * If anything fails before `finish`, the standalone app calls `abort` and the clinic app's server
 * starts again as before.
 */
object ServerMove {
    const val STANDALONE_PACKAGE = ServerUpdater.STANDALONE_PACKAGE
    const val CLINIC_APP_PACKAGE = "com.example.mikrotik_manager"
    const val EXTRA_MOVE = "com.clinichost.app.extra.MOVE_FROM_CLINIC_APP"

    private const val TAG = "ServerMove"
    private const val MOVED_MARKER = "server-moved-to-standalone"
    private const val DB_NAME = "clinicsystem.db"

    /** The server's own files under filesDir; everything else there belongs to the clinic app. */
    private val DB_FILES = listOf(DB_NAME, "$DB_NAME-wal", "$DB_NAME-shm")
    private val DIRS = listOf("uploads", "tls")

    /** This copy of the server is the one bundled inside the clinic app. */
    fun isBundled(context: Context) = context.packageName != STANDALONE_PACKAGE

    /** The bundled server was moved to the standalone app and must not start here again. */
    fun movedAway(context: Context) = isBundled(context) && File(context.filesDir, MOVED_MARKER).exists()

    fun hasServerData(context: Context) = File(context.filesDir, DB_NAME).exists()

    fun isInstalled(context: Context, pkg: String): Boolean = runCatching {
        context.packageManager.getPackageInfo(pkg, 0)
        true
    }.getOrDefault(false)

    /** Opens the standalone server app and asks it to take the server over. */
    fun openStandalone(context: Context, move: Boolean): Boolean {
        val intent = context.packageManager.getLaunchIntentForPackage(STANDALONE_PACKAGE) ?: return false
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (move) intent.putExtra(EXTRA_MOVE, true)
        return runCatching { context.startActivity(intent) }.isSuccess
    }

    private fun authority(pkg: String) = "$pkg.servermove"
    private fun callUri(pkg: String) = Uri.parse("content://${authority(pkg)}")
    private fun dataUri(pkg: String) = Uri.parse("content://${authority(pkg)}/data.zip")

    // ---- Clinic app side (the bundled server) ----

    internal fun markMoved(context: Context) {
        File(context.filesDir, MOVED_MARKER).writeText(System.currentTimeMillis().toString())
    }

    internal fun isRunning() = ClinicHostForegroundService.statusFlow.value.let { it is ServerStatus.Running || it is ServerStatus.Starting }

    /** Zips the server's own files. The server must be stopped. */
    internal fun zipServerData(context: Context, target: File) {
        target.parentFile?.mkdirs()
        ZipOutputStream(FileOutputStream(target)).use { zip ->
            for (name in DB_FILES) {
                val f = File(context.filesDir, name)
                if (f.isFile) addFile(zip, f, name)
            }
            for (name in DIRS) {
                val d = File(context.filesDir, name)
                if (d.isDirectory) addDir(zip, d, name)
            }
        }
    }

    private fun addFile(zip: ZipOutputStream, file: File, entry: String) {
        zip.putNextEntry(ZipEntry(entry))
        FileInputStream(file).use { it.copyTo(zip) }
        zip.closeEntry()
    }

    private fun addDir(zip: ZipOutputStream, dir: File, prefix: String) {
        for (child in dir.listFiles() ?: return) {
            if (child.isDirectory) addDir(zip, child, "$prefix/${child.name}") else addFile(zip, child, "$prefix/${child.name}")
        }
    }

    /**
     * Installs the standalone server app from its own release feed. Android asks the user to
     * confirm a new app; [MoveInstallReceiver] shows that question and opens the app afterwards.
     */
    suspend fun installStandalone(context: Context): Result<Unit> = runCatching {
        val app = context.applicationContext
        val info = withContext(Dispatchers.IO) { ServerUpdater.readFeed() }
        val apk = ServerUpdater.download(app, info)
        withContext(Dispatchers.IO) {
            val installer = app.packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
                setAppPackageName(STANDALONE_PACKAGE)
                setSize(apk.length())
            }
            val id = installer.createSession(params)
            installer.openSession(id).use { session ->
                apk.inputStream().use { input ->
                    session.openWrite("base.apk", 0, apk.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
                val pi = PendingIntent.getBroadcast(app, id, Intent(app, MoveInstallReceiver::class.java).setPackage(app.packageName), flags)
                session.commit(pi.intentSender)
            }
        }
    }

    // ---- Standalone app side ----

    data class Source(val hasData: Boolean, val moved: Boolean, val running: Boolean, val appVersion: String)

    /** What the clinic app on this device holds, or null when it has no server to give. Blocking. */
    fun source(context: Context): Source? {
        if (isBundled(context) || !isInstalled(context, CLINIC_APP_PACKAGE)) return null
        val b = runCatching { context.contentResolver.call(callUri(CLINIC_APP_PACKAGE), "status", null, null) }
            .onFailure { Log.i(TAG, "No server in the clinic app: ${it.message}") }
            .getOrNull() ?: return null
        return Source(
            hasData = b.getBoolean("hasData"),
            moved = b.getBoolean("moved"),
            running = b.getBoolean("running"),
            appVersion = b.getString("appVersion") ?: "",
        )
    }

    /** Whether this server app is at least as new as the server inside [clinicAppVersion]. */
    fun isNewEnough(serverVersion: String, clinicAppVersion: String): Boolean {
        fun parts(v: String) = v.split('.').take(3).map { it.takeWhile(Char::isDigit).toIntOrNull() ?: 0 }.let { it + List(3 - it.size) { 0 } }
        val s = parts(serverVersion)
        val a = parts(clinicAppVersion)
        for (i in 0 until 3) if (s[i] != a[i]) return s[i] > a[i]
        return true
    }

    /**
     * Takes the clinic app's server over: settings, database, uploads and certificates. Any data
     * already in this app is backed up first. [onStep] gets a short Arabic line for each step.
     */
    suspend fun importFromClinicApp(context: Context, onStep: (String) -> Unit): Result<Unit> = withContext(Dispatchers.IO) {
        val app = context.applicationContext
        runCatching {
            val src = source(app) ?: error("لا يوجد سيرفر داخل تطبيق العيادة على هذا الجهاز.")
            require(src.hasData && !src.moved) { "سيرفر تطبيق العيادة نُقل من قبل أو لا يحوي بيانات." }
            require(isNewEnough(ServerUpdater.currentVersionName(app), src.appVersion)) {
                "تطبيق السيرفر هذا أقدم من السيرفر داخل تطبيق العيادة (${src.appVersion}). حدّثه أولاً ثم أعد النقل."
            }

            if (isRunning()) {
                onStep("إيقاف السيرفر في هذا التطبيق…")
                ClinicHostForegroundService.stop(app)
                withTimeoutOrNull(30_000) { ClinicHostForegroundService.statusFlow.first { it is ServerStatus.Stopped } }
                    ?: error("لم يتوقف السيرفر في هذا التطبيق.")
            }
            val ownBackup = if (hasServerData(app)) {
                onStep("حفظ نسخة احتياطية من بيانات هذا التطبيق…")
                BackupManager.backup(app).getOrElse { error("تعذّرت النسخة الاحتياطية: ${it.message}") }
            } else null

            onStep("إيقاف السيرفر في تطبيق العيادة…")
            val prepared = app.contentResolver.call(callUri(CLINIC_APP_PACKAGE), "prepare", null, null)
                ?: error("لم يستجب تطبيق العيادة.")
            val settings = prepared.getBundle("settings") ?: Bundle()
            var restored = false
            try {
                onStep("نقل البيانات والصور…")
                val zip = File(app.cacheDir, "server-move.zip")
                app.contentResolver.openInputStream(dataUri(CLINIC_APP_PACKAGE))?.use { input ->
                    FileOutputStream(zip).use { input.copyTo(it) }
                } ?: error("تعذّر قراءة بيانات تطبيق العيادة.")
                try {
                    require(zipHas(zip, DB_NAME)) { "لم تصل قاعدة البيانات." }
                    for (name in DB_FILES) File(app.filesDir, name).delete()
                    for (name in DIRS) File(app.filesDir, name).deleteRecursively()
                    restored = true
                    BackupManager.restore(app, zip).getOrThrow()
                } finally {
                    zip.delete()
                }
                onStep("نقل الإعدادات…")
                ServerSettingsStore(app).importAll(settings)
                app.contentResolver.call(callUri(CLINIC_APP_PACKAGE), "finish", null, null)
            } catch (e: Exception) {
                Log.e(TAG, "Move failed", e)
                if (restored && ownBackup != null) runCatching { BackupManager.restore(app, ownBackup).getOrThrow() }
                runCatching { app.contentResolver.call(callUri(CLINIC_APP_PACKAGE), "abort", null, null) }
                throw e
            }
            onStep("تشغيل السيرفر…")
            withContext(Dispatchers.Main) { ClinicHostForegroundService.start(app) }
            Unit
        }
    }

    private fun zipHas(zip: File, name: String): Boolean = ZipInputStream(FileInputStream(zip)).use { z ->
        var e = z.nextEntry
        while (e != null) {
            if (e.name == name) return true
            e = z.nextEntry
        }
        false
    }
}

/**
 * Lets the standalone server app take the bundled server over (see [ServerMove]). Only that app,
 * signed with this app's own key, may call it; in the standalone app itself it answers nothing.
 */
class ServerMoveProvider : ContentProvider() {
    override fun onCreate() = true

    private fun allowed(): Boolean {
        val ctx = context ?: return false
        if (!ServerMove.isBundled(ctx)) return false
        val caller = callingPackage ?: return false
        return caller == ServerMove.STANDALONE_PACKAGE &&
            ctx.packageManager.checkSignatures(caller, ctx.packageName) == PackageManager.SIGNATURE_MATCH
    }

    private fun zipFile(ctx: Context) = File(ctx.cacheDir, "servermove/data.zip")
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("clinic_host_server_move", Context.MODE_PRIVATE)

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        if (!allowed()) throw SecurityException("Not allowed")
        val ctx = context!!.applicationContext
        return when (method) {
            "status" -> Bundle().apply {
                putBoolean("hasData", ServerMove.hasServerData(ctx))
                putBoolean("moved", ServerMove.movedAway(ctx))
                putBoolean("running", ServerMove.isRunning())
                putString("appVersion", ServerUpdater.currentVersionName(ctx))
            }
            "prepare" -> {
                check(!ServerMove.movedAway(ctx)) { "Already moved" }
                val wasRunning = ServerMove.isRunning()
                if (wasRunning) {
                    ClinicHostForegroundService.stop(ctx)
                    val stopped = runBlocking {
                        withTimeoutOrNull(30_000) { ClinicHostForegroundService.statusFlow.first { it is ServerStatus.Stopped } }
                    }
                    checkNotNull(stopped) { "The server did not stop" }
                    // Let SQLite finish closing its files.
                    runBlocking { delay(1_000) }
                }
                prefs(ctx).edit().putBoolean("was_running", wasRunning).commit()
                Bundle().apply {
                    putBoolean("wasRunning", wasRunning)
                    putBundle("settings", ServerSettingsStore(ctx).exportAll())
                }
            }
            "finish" -> {
                ServerMove.markMoved(ctx)
                zipFile(ctx).delete()
                prefs(ctx).edit().clear().commit()
                Bundle()
            }
            "abort" -> {
                zipFile(ctx).delete()
                val restart = prefs(ctx).getBoolean("was_running", false)
                prefs(ctx).edit().clear().commit()
                // Android may refuse a start from the background; the clinic app then starts it
                // again the next time someone opens its server screen or the device restarts.
                val restarted = restart && runCatching { ClinicHostForegroundService.start(ctx) }.isSuccess
                Bundle().apply { putBoolean("restarted", restarted) }
            }
            else -> null
        }
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
        if (!allowed()) throw SecurityException("Not allowed")
        val ctx = context!!.applicationContext
        check(uri.lastPathSegment == "data.zip" && mode == "r") { "Unknown file" }
        check(!ServerMove.isRunning()) { "Stop the server first" }
        val zip = zipFile(ctx)
        zip.delete()
        ServerMove.zipServerData(ctx, zip)
        return ParcelFileDescriptor.open(zip, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
    override fun getType(uri: Uri): String? = if (uri.lastPathSegment == "data.zip") "application/zip" else null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}

/** Android's answer to the install of the standalone server app started by [ServerMove.installStandalone]. */
class MoveInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
                runCatching { context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            }
            // Opening it straight away may be refused from the background; the screen also offers a button.
            PackageInstaller.STATUS_SUCCESS -> ServerMove.openStandalone(context, move = true)
            else -> Log.w("ServerMove", "Install failed: ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
        }
    }
}
