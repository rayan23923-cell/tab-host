package com.clinichost.app.service

import android.content.Context
import android.location.LocationManager
import android.net.wifi.SoftApConfiguration
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

sealed class HotspotState {
    object Off : HotspotState()
    object Starting : HotspotState()
    data class On(val ssid: String, val password: String) : HotspotState()
    data class Failed(val reason: String) : HotspotState()
}

/**
 * Wraps [WifiManager.startLocalOnlyHotspot] — a Wi-Fi-only, no-internet-sharing access point
 * built for exactly this scenario (a local server other devices join over Wi-Fi with no existing
 * network to join), unlike full Wi-Fi tethering, which needs system-app privileges this app
 * doesn't have. Requires `ACCESS_FINE_LOCATION`, per Android's own Wi-Fi API requirements — not
 * because the hotspot itself touches location.
 *
 * A process-wide singleton (like [ClinicHostForegroundService]'s own status pattern) rather than
 * tied to one Activity instance: the held [WifiManager.LocalOnlyHotspotReservation] must stay
 * referenced for as long as the hotspot should stay up, and the status screen can be navigated
 * away from and back to without that meaning "stop the hotspot".
 */
object HotspotManager {

    private val status = MutableStateFlow<HotspotState>(HotspotState.Off)
    val statusFlow: StateFlow<HotspotState> = status.asStateFlow()

    private var reservation: WifiManager.LocalOnlyHotspotReservation? = null

    /**
     * True once the runtime `ACCESS_FINE_LOCATION` permission is granted — but Android's own
     * `WifiServiceImpl.startLocalOnlyHotspot()` separately enforces that system Location
     * Services (Settings > Location) be turned on, throwing a `SecurityException` otherwise.
     * Confirmed on a real device: that exception was uncaught here originally, which crashed
     * this Activity's input-dispatch thread badly enough that Android force-finished it — from
     * the outside, tapping "Start hotspot" looked exactly like it silently kicked the app back
     * to the home screen. Check this first so a disabled Location toggle becomes a clear
     * [HotspotState.Failed] message instead of a crash.
     */
    fun isLocationEnabled(context: Context): Boolean {
        val locationManager = context.applicationContext.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return locationManager.isLocationEnabled
    }

    /** True only from API 30 (Android 11) onward — [SoftApConfiguration] wasn't accepted by
     * [WifiManager.startLocalOnlyHotspot] before that, so [start]'s custom name/password is
     * silently ignored (Android picks its own) on older devices rather than failing outright. */
    fun supportsCustomCredentials(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R

    fun start(context: Context, customSsid: String? = null, customPassword: String? = null) {
        if (status.value is HotspotState.On || status.value is HotspotState.Starting) return
        status.value = HotspotState.Starting

        if (!isLocationEnabled(context)) {
            status.value = HotspotState.Failed(
                "Location Services must be turned on for Android to allow a Wi-Fi hotspot " +
                    "(a platform requirement, not something this app's own permissions control). " +
                    "Enable it in Settings > Location, then try again.",
            )
            return
        }

        val trimmedSsid = customSsid?.trim()?.takeIf { it.isNotEmpty() }
        val trimmedPassword = customPassword?.trim()?.takeIf { it.isNotEmpty() }
        if (trimmedPassword != null && trimmedPassword.length !in 8..63) {
            status.value = HotspotState.Failed(
                "Hotspot password must be between 8 and 63 characters (a Wi-Fi WPA2 requirement).",
            )
            return
        }

        val wifiManager = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val callback = object : WifiManager.LocalOnlyHotspotCallback() {
            override fun onStarted(res: WifiManager.LocalOnlyHotspotReservation) {
                reservation = res
                @Suppress("DEPRECATION")
                val config = res.wifiConfiguration
                val ssid = config?.SSID ?: res.softApConfiguration?.ssid ?: "(unknown)"
                @Suppress("DEPRECATION")
                val password = config?.preSharedKey ?: res.softApConfiguration?.passphrase ?: "(unknown)"
                status.value = HotspotState.On(ssid = ssid.trim('"'), password = password)
            }

            override fun onStopped() {
                reservation = null
                status.value = HotspotState.Off
            }

            override fun onFailed(reason: Int) {
                reservation = null
                status.value = HotspotState.Failed(
                    when (reason) {
                        WifiManager.LocalOnlyHotspotCallback.ERROR_NO_CHANNEL -> "No Wi-Fi channel available"
                        WifiManager.LocalOnlyHotspotCallback.ERROR_GENERIC -> "Generic failure"
                        WifiManager.LocalOnlyHotspotCallback.ERROR_INCOMPATIBLE_MODE ->
                            "Wi-Fi is in a mode that can't host a hotspot right now"
                        WifiManager.LocalOnlyHotspotCallback.ERROR_TETHERING_DISALLOWED ->
                            "Tethering is disallowed on this device (MDM/admin policy)"
                        else -> "Failed (code $reason)"
                    },
                )
            }
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && (trimmedSsid != null || trimmedPassword != null)) {
                startWithCustomCredentials(context, wifiManager, callback, trimmedSsid, trimmedPassword)
            } else {
                wifiManager.startLocalOnlyHotspot(callback, Handler(Looper.getMainLooper()))
            }
        } catch (e: Exception) {
            reservation = null
            status.value = HotspotState.Failed(e.message ?: e.toString())
        }
    }

    /**
     * [SoftApConfiguration.Builder.setSsid]/[SoftApConfiguration.Builder.setPassphrase] and
     * [WifiManager]'s 3-arg `startLocalOnlyHotspot(SoftApConfiguration, Executor, Callback)`
     * overload aren't resolvable against this project's local SDK stub jars (every locally
     * installed platform here — 30 through 35 — ships a `SoftApConfiguration.Builder` missing
     * both setters, and even android-36's names the 3-arg overload differently) even though real
     * API 30+ devices have all of it. Reflection sidesteps the broken stub at compile time and
     * resolves against whatever the real device actually exposes at runtime.
     */
    private fun startWithCustomCredentials(
        context: Context,
        wifiManager: WifiManager,
        callback: WifiManager.LocalOnlyHotspotCallback,
        ssid: String?,
        password: String?,
    ) {
        val builder = SoftApConfiguration.Builder()
        val builderClass = builder.javaClass
        if (ssid != null) {
            builderClass.getMethod("setSsid", CharSequence::class.java).invoke(builder, ssid)
        }
        if (password != null) {
            builderClass
                .getMethod("setPassphrase", CharSequence::class.java, Int::class.javaPrimitiveType)
                .invoke(builder, password, SoftApConfiguration.SECURITY_TYPE_WPA2_PSK)
        }
        val config = builder.build()

        val method = WifiManager::class.java.methods.firstOrNull { m ->
            m.parameterTypes.size == 3 &&
                m.parameterTypes[0] == SoftApConfiguration::class.java &&
                m.parameterTypes[1] == java.util.concurrent.Executor::class.java &&
                WifiManager.LocalOnlyHotspotCallback::class.java.isAssignableFrom(m.parameterTypes[2])
        } ?: throw NoSuchMethodException("No 3-arg SoftApConfiguration startLocalOnlyHotspot overload on this device")
        method.invoke(wifiManager, config, context.mainExecutor, callback)
    }

    fun stop() {
        reservation?.close()
        reservation = null
        status.value = HotspotState.Off
    }
}
