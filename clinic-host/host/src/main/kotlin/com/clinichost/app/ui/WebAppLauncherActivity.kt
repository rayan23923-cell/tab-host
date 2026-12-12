package com.clinichost.app.ui

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import com.clinichost.app.service.ClinicHostForegroundService
import com.clinichost.app.service.ServerMove
import com.clinichost.app.service.ServerSettingsStore
import com.clinichost.app.service.ServerStatus
import com.clinichost.app.service.WebAppShortcut
import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.api.https.LocalHttpsStatus
import kotlin.concurrent.thread

/**
 * What the home-screen icon of the web app opens (see [WebAppShortcut]). It has no screen of its
 * own: it starts the server when it isn't running, waits a few seconds for it (and for HTTPS when
 * that is on), then opens [WebAppShortcut.bestUrl] in the browser and closes.
 */
class WebAppLauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = applicationContext
        val stopped = ClinicHostForegroundService.statusFlow.value.let { it is ServerStatus.Stopped || it is ServerStatus.Failed }
        if (stopped && !ServerMove.movedAway(app)) {
            Toast.makeText(this, "جارٍ تشغيل سيرفر العيادة…", Toast.LENGTH_SHORT).show()
            runCatching { ClinicHostForegroundService.start(app) }
        }
        thread(name = "web-app-link", isDaemon = true) {
            val httpsWanted = runCatching { ServerSettingsStore(app).localHttpsEnabled }.getOrDefault(false)
            val deadline = System.currentTimeMillis() + 10_000
            while (System.currentTimeMillis() < deadline) {
                val running = ClinicHostForegroundService.statusFlow.value is ServerStatus.Running
                val https = LocalHttps.status.value
                val httpsSettled = !httpsWanted || https is LocalHttpsStatus.Ready || https is LocalHttpsStatus.Problem
                if (running && httpsSettled) break
                Thread.sleep(250)
            }
            val url = WebAppShortcut.bestUrl(app)
            runOnUiThread { open(url) }
        }
    }

    private fun open(url: String) {
        val view = Intent(Intent.ACTION_VIEW, Uri.parse(url))
            .addCategory(Intent.CATEGORY_BROWSABLE)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(view)
        } catch (_: ActivityNotFoundException) {
            Toast.makeText(this, "لا يوجد متصفح على هذا الجهاز لفتح $url", Toast.LENGTH_LONG).show()
        }
        finish()
    }
}
