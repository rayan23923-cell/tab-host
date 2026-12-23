package com.clinichost.app.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.clinichost.app.R
import com.clinichost.app.ui.MainActivity
import com.clinicsystem.api.ServerHandle
import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.startServer
import com.clinicsystem.core.config.AppConfig
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * Runs clinic-system's Ktor server for as long as this app is meant to be "the clinic station".
 * `startServer` is non-blocking (see clinic-system/api/.../Application.kt) and already designed
 * to be called from exactly this kind of host — a foreground service keeps it alive even with
 * the app UI closed, matching how `server/`'s original design doc for this scenario described it.
 */
class ClinicHostForegroundService : Service() {

    private var handle: ServerHandle? = null
    private var serverJob: kotlinx.coroutines.Job? = null
    private var restartJob: kotlinx.coroutines.Job? = null

    /** Android drops multicast on Wi-Fi without this, so `<name>.local` (mDNS) would never answer. */
    private var multicastLock: android.net.wifi.WifiManager.MulticastLock? = null

    /**
     * Keeps Wi-Fi out of power saving while the server runs. In power saving the radio wakes only every
     * few hundred milliseconds and hands over what queued up meanwhile in one go, which made a camera
     * relayed through this tablet play fast, then freeze, then stutter. High-performance mode covers
     * older Android versions; low-latency mode (Android 10+) applies while the app is in front.
     */
    private var wifiLocks: List<android.net.wifi.WifiManager.WifiLock> = emptyList()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_RESTART && serverJob != null) {
            // From the /server-admin page: let its response go out first, then start again with the saved settings.
            restartJob?.cancel()
            restartJob = scope.launch {
                delay(1_000)
                serverJob?.cancel()
                serverJob = null
                runCatching { handle?.stop() }
                handle = null
                DiscoveryResponder.stop()
                PublicTunnelHost.stop()
                val config = buildConfig(ServerSettingsStore(applicationContext))
                serverJob = scope.launch { if (startServerOnce(config)) watchdogLoop(config) }
            }
            return START_STICKY
        }
        if (handle != null || serverJob?.isActive == true) return START_STICKY // already running or starting

        startForeground(NOTIFICATION_ID, buildNotification(contentText = getString(R.string.clinic_host_notification_channel_description)))
        // The first start after an update (the server app restarts itself): the web app's icon.
        runCatching { WebAppShortcut.onAppStart(applicationContext) }
        status.value = ServerStatus.Starting

        // logback.xml resolves ${LOG_DIR:-./logs} via System.getProperty/getenv directly — it
        // never goes through AppConfig's env lookup lambda below, so setting "LOG_DIR" there
        // (as every other setting here does) silently does nothing. "./logs" resolves relative
        // to a working directory Android doesn't give this process write access to, so every
        // rotation attempt failed with ENOENT and no log file was ever written — confirmed by
        // reading the server's own logcat output. Must be set before Application.kt's top-level
        // `logger` property is first touched (by startServer() below), since that's what
        // triggers logback's one-time static init.
        System.setProperty("LOG_DIR", File(applicationContext.filesDir, "logs").absolutePath)

        ServerControlCenter.host = AndroidServerHostControl(applicationContext)
        val config = buildConfig(ServerSettingsStore(applicationContext))

        // startServer() blocks on HikariCP acquiring its first connection (SQLDroid's SQLite
        // access needs the calling thread's Looper free to complete a round trip) — calling it
        // directly on this Service's main-thread onStartCommand deadlocks the process instantly
        // (the main thread waits on itself). Run it on a background dispatcher instead.
        serverJob = scope.launch {
            if (startServerOnce(config)) {
                watchdogLoop(config)
            }
        }

        return START_STICKY
    }

    private fun buildConfig(settings: ServerSettingsStore): AppConfig = AppConfig.load { key ->
        when (key) {
            "SERVER_PORT" -> settings.port.toString()
            "DATABASE_PATH" -> File(applicationContext.filesDir, "clinicsystem.db").absolutePath
            // Same relative-path problem as LOG_DIR above: the default "./data/uploads"
            // resolves against a working directory this process can't write to. Unlike
            // LOG_DIR this one *is* read through AppConfig's own env lookup (not a separate
            // system property), so overriding it here is enough on its own.
            "UPLOADS_PATH" -> File(applicationContext.filesDir, "uploads").absolutePath
            // xerial's desktop-only sqlite-jdbc driver (clinic-system's own default) cannot
            // load on Android; SQLDroid was tried first but its connect() hung indefinitely
            // on a real device (see AndroidSqliteDriver's doc comment for the full story).
            "JDBC_DRIVER_CLASS_NAME" -> "com.clinichost.app.jdbc.AndroidSqliteDriver"
            // Confirmed on a real device: HikariCP's own connection setup calls
            // Connection.getNetworkTimeout() unconditionally, which doesn't exist on
            // Android's runtime java.sql.Connection interface at all (a JDBC 4.1 addition
            // Android's core libraries never picked up) — an unrecoverable NoSuchMethodError
            // at the interface-dispatch level, regardless of what this app's own Connection
            // class implements. See AppConfig.useConnectionPool's doc comment.
            "JDBC_USE_CONNECTION_POOL" -> "false"
            "JWT_SECRET" -> settings.jwtSecret
            "ADMIN_BOOTSTRAP_EMAIL" -> settings.adminEmail
            "ADMIN_BOOTSTRAP_PASSWORD" -> settings.adminPassword
            // Deliberately not "production": that mode is for an internet-facing deployment
            // behind its own TLS/reverse-proxy story (see clinic-system/README.md), which is
            // out of scope for a LAN-only kiosk device. The secrets above are still real,
            // per-install generated values, never the well-known development defaults.
            "ENVIRONMENT" -> "development"
            "AI_ENABLED" -> settings.aiEnabled.toString()
            "ANTHROPIC_API_KEY" -> settings.anthropicApiKey
            "AI_MOCK_MODE" -> settings.aiMockMode.toString()
            "DUCKDNS_DOMAIN" -> settings.duckDnsDomain
            "DUCKDNS_TOKEN" -> settings.duckDnsToken
            "HTTPS_PORT" -> settings.httpsPort.toString()
            "TLS_DIR" -> File(applicationContext.filesDir, "tls").absolutePath
            "LOCAL_HTTPS" -> settings.localHttpsEnabled.toString()
            "LOCAL_HOSTNAME" -> settings.localHostName
            else -> null
        }
    }

    /** Starts the server once and updates [statusFlow]; returns whether it succeeded. */
    private suspend fun startServerOnce(config: AppConfig): Boolean {
        status.value = ServerStatus.Starting
        return try {
            handle = startServer(
                config,
                smsSender = AndroidSmsSender(applicationContext),
                printerTransports = androidPrinterTransports(applicationContext),
                pdfRasterizer = AndroidPdfRasterizer(applicationContext),
            )
            val addresses = NetworkUtils.currentLanAddresses()
            status.value = ServerStatus.Running(port = config.serverPort, lanAddresses = addresses, startedAt = java.time.Instant.now())
            DiscoveryResponder.start(applicationContext, config.serverPort)
            if (wifiLocks.isEmpty()) wifiLocks = acquireWifiLocks()
            if (config.localHttpsEnabled && multicastLock == null) {
                multicastLock = runCatching {
                    (applicationContext.getSystemService(WIFI_SERVICE) as android.net.wifi.WifiManager)
                        .createMulticastLock("clinic-mdns").apply { setReferenceCounted(false); acquire() }
                }.getOrNull()
            }
            // Optional internet access through the cloud server: the tablet dials out, so it needs nothing
            // opened on the router and simply stays down while there is no internet.
            PublicTunnelHost.sync(applicationContext)
            updateNotification(
                if (addresses.isEmpty()) getString(R.string.clinic_host_notification_channel_description)
                else "http://${addresses.first()}:${config.serverPort}",
            )
            true
        } catch (e: Throwable) {
            // Throwable, not Exception: a driver mismatch with Android's partial JDBC surface
            // can surface as an Error (e.g. NoSuchMethodError), not an Exception — confirmed
            // while diagnosing the HikariCP incompatibility documented on
            // AppConfig.useConnectionPool.
            android.util.Log.e(TAG, "startServer failed", e)
            status.value = ServerStatus.Failed(e.message ?: e.toString())
            handle = null
            false
        }
    }

    /**
     * Periodically confirms the server is actually still answering `/health` — not just that
     * the coroutine that started it never threw. A silent internal hang (this project has hit
     * exactly that once already, with SQLDroid's `connect()` never returning) leaves the
     * foreground service "running" from Android's perspective while the server behind it is
     * dead to every real client. On a failed check, restarts in place; gives up (surfacing
     * [ServerStatus.Failed] and stopping the service) after too many consecutive failures rather
     * than retrying forever against something that keeps failing.
     */
    private suspend fun watchdogLoop(config: AppConfig) {
        var consecutiveFailures = 0
        while (true) {
            delay(HEALTH_CHECK_INTERVAL_MS)
            if (isHealthy(config.serverPort)) {
                consecutiveFailures = 0
                continue
            }
            consecutiveFailures++
            android.util.Log.w(TAG, "Watchdog: health check failed ($consecutiveFailures/$MAX_CONSECUTIVE_FAILURES)")
            if (consecutiveFailures > MAX_CONSECUTIVE_FAILURES) {
                status.value = ServerStatus.Failed("Server stopped responding to health checks")
                runCatching { handle?.stop() }
                handle = null
                stopSelf()
                return
            }
            runCatching { handle?.stop() }
            handle = null
            if (!startServerOnce(config)) return // startServerOnce already set Failed + logged
        }
    }

    private fun isHealthy(port: Int): Boolean = try {
        (URL("http://127.0.0.1:$port/health").openConnection() as HttpURLConnection).run {
            connectTimeout = HEALTH_CHECK_TIMEOUT_MS
            readTimeout = HEALTH_CHECK_TIMEOUT_MS
            requestMethod = "GET"
            val ok = responseCode in 200..299
            disconnect()
            ok
        }
    } catch (e: Exception) {
        false
    }

    override fun onDestroy() {
        DiscoveryResponder.stop()
        runCatching { multicastLock?.release() }
        multicastLock = null
        wifiLocks.forEach { runCatching { it.release() } }
        wifiLocks = emptyList()
        PublicTunnelHost.stop()
        handle?.stop()
        handle = null
        status.value = ServerStatus.Stopped
        scope.cancel()
        super.onDestroy()
    }

    @Suppress("DEPRECATION") // WIFI_MODE_FULL_HIGH_PERF is the only mode that works on Android 9 and older.
    private fun acquireWifiLocks(): List<android.net.wifi.WifiManager.WifiLock> {
        val wifi = applicationContext.getSystemService(WIFI_SERVICE) as? android.net.wifi.WifiManager ?: return emptyList()
        val modes = buildList {
            add(android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF)
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                add(android.net.wifi.WifiManager.WIFI_MODE_FULL_LOW_LATENCY)
            }
        }
        return modes.mapNotNull { mode ->
            runCatching {
                wifi.createWifiLock(mode, "clinic-server-$mode").apply { setReferenceCounted(false); acquire() }
            }.onFailure { android.util.Log.w(TAG, "Wi-Fi lock $mode failed", it) }.getOrNull()
        }
    }

    private fun buildNotification(contentText: String): Notification {
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.clinic_host_notification_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        )
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)

        val openAppIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(getString(R.string.clinic_host_app_name))
            .setContentText(contentText)
            .setSmallIcon(R.drawable.clinic_host_icon)
            .setContentIntent(openAppIntent)
            .setOngoing(true)
            .build()
    }

    private fun updateNotification(contentText: String) {
        getSystemService(NotificationManager::class.java)
            .notify(NOTIFICATION_ID, buildNotification(contentText))
    }

    companion object {
        private const val TAG = "ClinicHostForegroundService"
        private const val ACTION_RESTART = "com.clinichost.app.action.RESTART_SERVER"
        private const val CHANNEL_ID = "clinic_server"
        private const val NOTIFICATION_ID = 1
        private const val HEALTH_CHECK_INTERVAL_MS = 60_000L
        private const val HEALTH_CHECK_TIMEOUT_MS = 5_000
        private const val MAX_CONSECUTIVE_FAILURES = 3

        private val status = MutableStateFlow<ServerStatus>(ServerStatus.Stopped)
        val statusFlow: StateFlow<ServerStatus> = status.asStateFlow()

        fun start(context: Context) {
            // Moved to the standalone server app: this bundled copy never runs again (see ServerMove).
            if (ServerMove.movedAway(context)) return
            ServerUse.markUsed(context)
            context.startForegroundService(Intent(context, ClinicHostForegroundService::class.java))
        }

        /** Restarts the running server in place with the current settings (no-op when it is not running). */
        fun restart(context: Context) {
            context.startService(Intent(context, ClinicHostForegroundService::class.java).setAction(ACTION_RESTART))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ClinicHostForegroundService::class.java))
        }

        /**
         * Re-reads the device's current LAN addresses and updates [statusFlow] if the server is
         * already running — e.g. after [HotspotManager] brings up a new interface, so the status
         * screen's address list (and QR code) picks up the hotspot's own IP without needing a
         * server restart.
         */
        fun refreshLanAddresses() {
            val current = status.value
            if (current is ServerStatus.Running) {
                status.value = current.copy(lanAddresses = NetworkUtils.currentLanAddresses())
            }
        }
    }
}
