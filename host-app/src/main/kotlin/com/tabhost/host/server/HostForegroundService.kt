package com.tabhost.host.server

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Binder
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.tabhost.host.data.AppDatabase
import com.tabhost.host.data.ClinicRepository
import com.tabhost.host.discovery.NsdAdvertiser

/**
 * Keeps the embedded HTTP/WebSocket server and NSD advertisement alive while the
 * tablet acts as the clinic's local host, independent of the foreground activity.
 */
class HostForegroundService : Service() {

    private lateinit var repository: ClinicRepository
    private lateinit var hub: ConnectionHub
    private lateinit var server: ClinicServer
    private lateinit var advertiser: NsdAdvertiser

    override fun onCreate() {
        super.onCreate()
        repository = ClinicRepository(applicationContext, AppDatabase.get(applicationContext))
        hub = ConnectionHub()
        server = ClinicServer(repository, hub)
        advertiser = NsdAdvertiser(applicationContext)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTIFICATION_ID, buildNotification())
        server.start()
        advertiser.start(deviceName = Build.MODEL ?: "Tab Host")
        return START_STICKY
    }

    override fun onDestroy() {
        advertiser.stop()
        server.stop()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder = LocalBinder()

    inner class LocalBinder : Binder() {
        fun repository(): ClinicRepository = repository
        fun connectionHub(): ConnectionHub = hub
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "Clinic host", NotificationManager.IMPORTANCE_LOW)
            manager.createNotificationChannel(channel)
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("محطة العيادة تعمل")
            .setContentText("الخادم المحلي نشط ويستقبل الأجهزة")
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "tabhost_server"
        private const val NOTIFICATION_ID = 42
    }
}
