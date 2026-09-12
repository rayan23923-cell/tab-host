package com.clinichost.app.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.clinichost.app.R
import com.clinichost.app.ui.MainActivity
import com.clinicsystem.api.ServerHandle
import com.clinicsystem.api.startServer
import com.clinicsystem.core.config.AppConfig
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Runs clinic-system's Ktor server for as long as this app is meant to be "the clinic station".
 * `startServer` is non-blocking (see clinic-system/api/.../Application.kt) and already designed
 * to be called from exactly this kind of host — a foreground service keeps it alive even with
 * the app UI closed, matching how `server/`'s original design doc for this scenario described it.
 */
class ClinicHostForegroundService : Service() {

    private var handle: ServerHandle? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (handle != null) return START_STICKY // already running

        startForeground(NOTIFICATION_ID, buildNotification(contentText = getString(R.string.notification_channel_description)))
        status.value = ServerStatus.Starting

        val settings = ServerSettingsStore(applicationContext)
        val config = AppConfig.load { key ->
            when (key) {
                "SERVER_PORT" -> settings.port.toString()
                "DATABASE_PATH" -> File(applicationContext.filesDir, "clinicsystem.db").absolutePath
                // See app/build.gradle.kts's comment on the SQLDroid dependency: xerial's
                // desktop-only sqlite-jdbc driver (clinic-system's own default) cannot load here.
                "JDBC_DRIVER_CLASS_NAME" -> "org.sqldroid.SQLDroidDriver"
                "JWT_SECRET" -> settings.jwtSecret
                "ADMIN_BOOTSTRAP_EMAIL" -> settings.adminEmail
                "ADMIN_BOOTSTRAP_PASSWORD" -> settings.adminPassword
                // Deliberately not "production": that mode is for an internet-facing deployment
                // behind its own TLS/reverse-proxy story (see clinic-system/README.md), which is
                // out of scope for a LAN-only kiosk device. The secrets above are still real,
                // per-install generated values, never the well-known development defaults.
                "ENVIRONMENT" -> "development"
                else -> null
            }
        }

        try {
            handle = startServer(config)
            val addresses = NetworkUtils.currentLanAddresses()
            status.value = ServerStatus.Running(port = config.serverPort, lanAddresses = addresses)
            updateNotification(
                if (addresses.isEmpty()) getString(R.string.notification_channel_description)
                else "http://${addresses.first()}:${config.serverPort}",
            )
        } catch (e: Exception) {
            status.value = ServerStatus.Failed(e.message ?: e.toString())
            stopSelf()
        }

        return START_STICKY
    }

    override fun onDestroy() {
        handle?.stop()
        handle = null
        status.value = ServerStatus.Stopped
        super.onDestroy()
    }

    private fun buildNotification(contentText: String): Notification {
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.notification_channel_name),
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
            .setContentTitle(getString(R.string.app_name))
            .setContentText(contentText)
            .setSmallIcon(R.drawable.ic_launcher)
            .setContentIntent(openAppIntent)
            .setOngoing(true)
            .build()
    }

    private fun updateNotification(contentText: String) {
        getSystemService(NotificationManager::class.java)
            .notify(NOTIFICATION_ID, buildNotification(contentText))
    }

    companion object {
        private const val CHANNEL_ID = "clinic_server"
        private const val NOTIFICATION_ID = 1

        private val status = MutableStateFlow<ServerStatus>(ServerStatus.Stopped)
        val statusFlow: StateFlow<ServerStatus> = status.asStateFlow()

        fun start(context: Context) {
            context.startForegroundService(Intent(context, ClinicHostForegroundService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ClinicHostForegroundService::class.java))
        }
    }
}
