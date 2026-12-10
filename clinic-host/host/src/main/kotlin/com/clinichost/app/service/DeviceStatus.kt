package com.clinichost.app.service

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Environment
import android.os.StatFs

/** Snapshot of the device's own storage and battery — relevant for a tablet meant to run as an
 * unattended 24/7 server: running out of disk silently corrupts writes, and an unplugged tablet
 * eventually just turns off. */
object DeviceStatus {

    data class Storage(val totalBytes: Long, val freeBytes: Long) {
        val usedBytes: Long get() = totalBytes - freeBytes
        val usedPercent: Int get() = if (totalBytes > 0) ((usedBytes * 100) / totalBytes).toInt() else 0
    }

    data class Battery(val percent: Int, val isCharging: Boolean, val source: String?)

    fun storage(): Storage {
        val stat = StatFs(Environment.getDataDirectory().path)
        return Storage(totalBytes = stat.totalBytes, freeBytes = stat.availableBytes)
    }

    fun battery(context: Context): Battery {
        val batteryManager = context.applicationContext.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val percent = batteryManager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        val isCharging = batteryManager.isCharging

        // BatteryManager has no "how" (AC/USB/wireless), only "is it charging" — that detail is
        // only available from the battery-changed sticky broadcast.
        val stickyStatus = context.applicationContext.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val source = when (stickyStatus?.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1)) {
            BatteryManager.BATTERY_PLUGGED_AC -> "AC adapter"
            BatteryManager.BATTERY_PLUGGED_USB -> "USB"
            BatteryManager.BATTERY_PLUGGED_WIRELESS -> "Wireless"
            else -> null
        }
        return Battery(percent = percent, isCharging = isCharging, source = source)
    }

    private fun Long.toGb(): Double = this / (1024.0 * 1024.0 * 1024.0)
    fun Storage.totalGbText(): String = "%.1f GB".format(totalBytes.toGb())
    fun Storage.freeGbText(): String = "%.1f GB".format(freeBytes.toGb())
    fun Storage.usedGbText(): String = "%.1f GB".format(usedBytes.toGb())
}
