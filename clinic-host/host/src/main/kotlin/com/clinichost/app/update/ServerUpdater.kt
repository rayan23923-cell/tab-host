package com.clinichost.app.update

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.pm.PackageInfoCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.clinichost.app.service.BackupManager
import com.clinichost.app.service.ClinicHostForegroundService
import com.clinichost.app.service.ServerSettingsStore
import com.clinichost.app.service.ServerStatus
import com.clinichost.app.service.ServerUse
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Calendar
import java.util.concurrent.TimeUnit

/**
 * Updates of the standalone server app ("Clinic Host", com.clinichost.app), which has releases
 * of its own apart from the clinic app's: every build of the release branch publishes
 * `server-v<version>` with `azo-clinic-host-android-<version>.apk`, and the fixed release
 * `server-latest` carries `latest-server-android.json` (.github/workflows/clinic-host-windows.yml).
 *
 * Only the standalone app updates itself this way. The same library is bundled inside clinic-app,
 * whose server is updated together with the clinic app by the app's own updater, so everything
 * here is a no-op there ([isStandalone]).
 *
 * Automatic updates: [UpdateWorker] checks every 6 hours, downloads at once, and installs at the
 * chosen hour (3 AM by default) or straight away. Before installing it stops the server, makes a
 * backup, and remembers to start the server again: [PackageReplacedReceiver] does that when the
 * new version is in place. Android lets an app update itself without asking only once it is the
 * app's own installer, so the first update (and any while the system insists) shows Android's
 * "Update this app?" prompt, as a notification when nobody is looking at the screen.
 */
object ServerUpdater {
    const val STANDALONE_PACKAGE = "com.clinichost.app"
    const val FEED = "https://github.com/rayan23923-cell/tab-host/releases/download/server-latest/latest-server-android.json"
    const val RELEASES_PAGE = "https://github.com/rayan23923-cell/tab-host/releases"
    private const val PREFS = "clinic_host_updates"
    private const val CHANNEL_ID = "clinic_host_updates"
    private const val NOTIFY_ID = 4711

    data class Info(
        val versionName: String,
        val versionCode: Long,
        val apk: String,
        val apkUrl: String,
        val sha256: String,
        val sizeBytes: Long,
        val notesAr: String,
        val mandatory: Boolean,
    )

    sealed class State {
        object Idle : State()
        object Checking : State()
        object UpToDate : State()
        data class Available(val info: Info) : State()
        data class Downloading(val info: Info, val percent: Int) : State()
        data class Ready(val info: Info) : State()
        data class Installing(val info: Info) : State()
        data class Failed(val message: String, val info: Info? = null) : State()
    }

    private val state = MutableStateFlow<State>(State.Idle)
    val stateFlow: StateFlow<State> = state.asStateFlow()
    private val lock = Mutex()

    fun isStandalone(context: Context) = context.packageName == STANDALONE_PACKAGE

    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    var Context.autoUpdate: Boolean
        get() = prefs(this).getBoolean("auto_update", true)
        set(value) = prefs(this).edit().putBoolean("auto_update", value).apply()
    var Context.updateHour: Int
        get() = prefs(this).getInt("update_hour", 3)
        set(value) = prefs(this).edit().putInt("update_hour", value.coerceIn(0, 23)).apply()
    var Context.updateAtOnce: Boolean
        get() = prefs(this).getBoolean("update_at_once", false)
        set(value) = prefs(this).edit().putBoolean("update_at_once", value).apply()
    val Context.lastCheck: Long get() = prefs(this).getLong("last_check", 0L)

    fun currentVersionName(context: Context): String = runCatching {
        context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "?"
    }.getOrDefault("?")

    fun currentVersionCode(context: Context): Long = runCatching {
        PackageInfoCompat.getLongVersionCode(context.packageManager.getPackageInfo(context.packageName, 0))
    }.getOrDefault(0L)

    /** Reads the feed; returns the newer version, or null when this one is the newest. */
    suspend fun check(context: Context): Info? = withContext(Dispatchers.IO) {
        state.value = State.Checking
        try {
            val info = readFeed()
            prefs(context).edit().putLong("last_check", System.currentTimeMillis()).apply()
            val newer = if (info.versionCode > currentVersionCode(context)) info else null
            state.value = when {
                newer == null -> State.UpToDate
                downloaded(context, newer) != null -> State.Ready(newer)
                else -> State.Available(newer)
            }
            newer
        } catch (e: Exception) {
            prefs(context).edit().putLong("last_check", System.currentTimeMillis()).apply()
            state.value = State.Failed("تعذّر البحث عن تحديث: ${e.message ?: e.javaClass.simpleName}")
            throw e
        }
    }

    /** The newest standalone server app the feed offers. Blocking; call it off the main thread. */
    fun readFeed(): Info {
        val json = JSONObject(httpGet(FEED).bufferedReader(Charsets.UTF_8).use { it.readText() })
        val info = Info(
            versionName = json.optString("version"),
            versionCode = json.optLong("versionCode"),
            apk = json.optString("apk"),
            apkUrl = json.optString("apkUrl"),
            sha256 = json.optString("sha256").lowercase(),
            sizeBytes = json.optLong("sizeBytes"),
            notesAr = json.optString("notesAr"),
            mandatory = json.optBoolean("mandatory", false),
        )
        require(info.versionCode > 0 && info.apkUrl.startsWith("https://") && info.sha256.length == 64 &&
            info.apk.isNotEmpty() && !info.apk.contains('/')) { "ملف التحديث غير صالح" }
        return info
    }

    private fun httpGet(url: String): java.io.InputStream {
        var target = URL(url)
        repeat(6) {
            val c = target.openConnection() as HttpURLConnection
            c.connectTimeout = 30_000
            c.readTimeout = 60_000
            c.instanceFollowRedirects = false
            c.setRequestProperty("User-Agent", "ClinicHost")
            c.useCaches = false
            val code = c.responseCode
            if (code in 300..399) {
                target = URL(target, c.getHeaderField("Location"))
                c.disconnect()
                return@repeat
            }
            if (code != 200) throw IllegalStateException("HTTP $code")
            return c.inputStream
        }
        throw IllegalStateException("too many redirects")
    }

    private fun updatesDir(context: Context) = File(context.filesDir, "updates").apply { mkdirs() }

    private fun downloaded(context: Context, info: Info): File? {
        val f = File(updatesDir(context), info.apk)
        return if (f.exists() && sha256(f) == info.sha256) f else null
    }

    /** Downloads the APK (once) and checks it against the feed's SHA-256. */
    suspend fun download(context: Context, info: Info): File = withContext(Dispatchers.IO) {
        lock.withLock {
            downloaded(context, info)?.let { state.value = State.Ready(info); return@withLock it }
            updatesDir(context).listFiles()?.forEach { it.delete() }
            val target = File(updatesDir(context), info.apk)
            val part = File(target.path + ".part")
            try {
                state.value = State.Downloading(info, 0)
                httpGet(info.apkUrl).use { input ->
                    part.outputStream().use { out ->
                        val buf = ByteArray(64 * 1024)
                        var got = 0L
                        var last = -1
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            out.write(buf, 0, n)
                            got += n
                            val pct = if (info.sizeBytes > 0) (got * 100 / info.sizeBytes).toInt().coerceIn(0, 100) else -1
                            if (pct != last) { last = pct; state.value = State.Downloading(info, pct) }
                        }
                    }
                }
                if (sha256(part) != info.sha256) {
                    part.delete()
                    throw IllegalStateException("الملف الذي نُزّل تالف (لا يطابق البصمة). أعد المحاولة.")
                }
                part.renameTo(target)
                state.value = State.Ready(info)
                target
            } catch (e: Exception) {
                part.delete()
                state.value = State.Failed("تعذّر تنزيل التحديث: ${e.message ?: e.javaClass.simpleName}", info)
                throw e
            }
        }
    }

    /**
     * Stops the server, backs up the clinic's data, and hands the APK to Android's installer.
     * The app is replaced (and this process killed) when Android installs it.
     */
    suspend fun install(context: Context, info: Info): Result<Unit> = runCatching {
        val app = context.applicationContext
        val apk = download(app, info)
        state.value = State.Installing(info)
        val wasRunning = ClinicHostForegroundService.statusFlow.value.let { it is ServerStatus.Running || it is ServerStatus.Starting }
        if (wasRunning) {
            ClinicHostForegroundService.stop(app)
            withTimeoutOrNull(30_000) { ClinicHostForegroundService.statusFlow.first { it is ServerStatus.Stopped } }
                ?: run { ClinicHostForegroundService.start(app); error("لم يتوقف الخادم، فلم يُثبّت التحديث") }
        }
        // An independent copy of the clinic's data before anything changes.
        val backup = withContext(Dispatchers.IO) { BackupManager.backup(app) }
        if (backup.isFailure) {
            if (wasRunning) ClinicHostForegroundService.start(app)
            error("لم يُثبّت التحديث لأن النسخة الاحتياطية تعذّرت: ${backup.exceptionOrNull()?.message}")
        }
        prefs(app).edit().putBoolean("restart_after_update", wasRunning).putString("pending_version", info.versionName).apply()
        try {
            withContext(Dispatchers.IO) { commit(app, apk) }
        } catch (e: Exception) {
            prefs(app).edit().remove("restart_after_update").remove("pending_version").apply()
            if (wasRunning) ClinicHostForegroundService.start(app)
            throw e
        }
    }.onFailure { e -> state.value = State.Failed(e.message ?: e.javaClass.simpleName, info) }

    private fun commit(context: Context, apk: File) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            setSize(apk.length())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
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
            val pi = PendingIntent.getBroadcast(
                context, id, Intent(context, InstallResultReceiver::class.java).setPackage(context.packageName), flags,
            )
            session.commit(pi.intentSender)
        }
    }

    internal fun onInstallResult(context: Context, intent: Intent) {
        val app = context.applicationContext
        when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val confirm = (intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                // Shown straight away when the app is on screen; otherwise (Android blocks
                // activities from the background) from the notification.
                runCatching { app.startActivity(confirm) }
                notify(
                    app, "تحديث السيرفر جاهز",
                    "اضغط هنا ثم «تحديث» لإكمال تحديث السيرفر إلى ${prefs(app).getString("pending_version", "")}.",
                    PendingIntent.getActivity(app, 1, confirm, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
                )
            }
            PackageInstaller.STATUS_SUCCESS -> Unit // PackageReplacedReceiver takes it from here.
            else -> {
                val msg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "status $status"
                val restart = prefs(app).getBoolean("restart_after_update", false)
                prefs(app).edit().remove("restart_after_update").remove("pending_version").apply()
                if (restart) ClinicHostForegroundService.start(app)
                state.value = State.Failed("لم يكتمل تحديث السيرفر: $msg")
                notify(app, "لم يكتمل تحديث السيرفر", "ما زالت النسخة ${currentVersionName(app)} تعمل. أعد المحاولة من لوحة السيرفر.", null)
            }
        }
    }

    internal fun onPackageReplaced(context: Context) {
        val app = context.applicationContext
        val p = prefs(app)
        val restart = p.getBoolean("restart_after_update", false)
        val wasPending = p.contains("pending_version")
        p.edit().remove("restart_after_update").remove("pending_version").apply()
        updatesDir(app).listFiles()?.forEach { it.delete() }
        if (!ServerUse.isUsed(app)) return
        val start = restart || runCatching { ServerSettingsStore(app).autoStartOnBoot }.getOrDefault(false)
        val started = start && runCatching { ClinicHostForegroundService.start(app) }.isSuccess
        if (!isStandalone(app)) {
            // Updating the clinic app also turned off a hotspot started from this app, and Android
            // only lets the app turn it on again from its screen.
            val screen = PendingIntent.getActivity(
                app, 3, Intent(app, com.clinichost.app.ui.MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            if (started) {
                notify(app, "عاد السيرفر للعمل بعد التحديث", "إذا كانت الأجهزة تتصل عبر شبكة العيادة (هوتسبوت) فاضغط هنا لتشغيلها من جديد.", screen)
            } else {
                notify(app, "السيرفر متوقف بعد التحديث", "اضغط هنا ثم «تشغيل الخادم» لتتصل الأجهزة.", screen)
            }
        } else if (wasPending) {
            notify(app, "تم تحديث السيرفر", "النسخة ${currentVersionName(app)} تعمل الآن. بيانات العيادة كما هي.", null)
        }
        UpdateWorker.schedule(app)
    }

    /** The periodic check; installs when it is time. */
    internal suspend fun autoRun(context: Context) {
        val app = context.applicationContext
        if (!isStandalone(app) || !app.autoUpdate) return
        val info = (state.value as? State.Ready)?.info
            ?: if (System.currentTimeMillis() - app.lastCheck >= TimeUnit.HOURS.toMillis(6)) runCatching { check(app) }.getOrNull() else null
        info ?: return
        download(app, info)
        val now = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        if (app.updateAtOnce || info.mandatory || now == app.updateHour) {
            install(app, info)
        } else if (prefs(app).getString("announced", "") != info.versionName) {
            prefs(app).edit().putString("announced", info.versionName).apply()
            notify(app, "تحديث جديد للسيرفر: ${info.versionName}", "سيُثبّت تلقائياً الساعة ${app.updateHour}:00. أو افتح لوحة السيرفر وحدّثه الآن.", openApp(app))
        }
    }

    private fun openApp(context: Context): PendingIntent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 2, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

    private fun notify(context: Context, title: String, text: String, action: PendingIntent?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val nm = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL_ID, "تحديثات السيرفر", NotificationManager.IMPORTANCE_HIGH))
        }
        val n = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .apply { if (action != null) setContentIntent(action) }
            .build()
        runCatching { nm.notify(NOTIFY_ID, n) }
    }

    private fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}

class UpdateWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        runCatching { ServerUpdater.autoRun(applicationContext) }
        return Result.success()
    }

    companion object {
        private const val NAME = "clinic_host_server_update"

        /** Hourly, so the install happens in the chosen hour; the feed itself is read every 6 hours. */
        fun schedule(context: Context) {
            if (!ServerUpdater.isStandalone(context)) return
            val request = PeriodicWorkRequestBuilder<UpdateWorker>(1, TimeUnit.HOURS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }
}

/** Android's answer to [ServerUpdater]'s install session. Declared only in the standalone app's manifest. */
class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = ServerUpdater.onInstallResult(context, intent)
}

/**
 * The new version is in place: start the server again. In the standalone app and in the clinic
 * app's bundled copy, since updating either one stops the server.
 */
class PackageReplacedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) ServerUpdater.onPackageReplaced(context)
    }
}
