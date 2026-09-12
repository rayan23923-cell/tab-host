package com.tabhost.host

import android.app.Application
import android.content.Intent
import com.tabhost.host.server.HostForegroundService

class HostApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        startService(Intent(this, HostForegroundService::class.java))
    }
}
