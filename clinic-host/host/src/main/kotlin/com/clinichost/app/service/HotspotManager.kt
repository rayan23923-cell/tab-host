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
    /** [note] is set when the saved custom name/password couldn't be applied and Android's own
     * generated ones are in use instead (most phones don't let normal apps pick them). */
    data class On(
        val ssid: String,
        val password: String,
        val note: String? = null,
        /** True when this phone refused the fixed name/password, so the UI offers the phone's own hotspot settings. */
        val customDenied: Boolean = false,
    ) : HotspotState()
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
        val wantsCustom = trimmedSsid != null || trimmedPassword != null

        if (wantsCustom && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val customCallback = makeCallback(note = null, onFailedOverride = { reason ->
                // The platform accepted the call but refused the custom config: retry with
                // Android's own name/password rather than leaving the hotspot off.
                startPlain(wifiManager, fallbackNote(reason), customDenied = true)
            })
            val error = try {
                startWithCustomCredentials(context, wifiManager, customCallback, trimmedSsid, trimmedPassword)
                null
            } catch (e: Throwable) {
                unwrap(e)
            }
            if (error != null) startPlain(wifiManager, fallbackNote(describe(error)), customDenied = true)
        } else {
            startPlain(
                wifiManager,
                if (wantsCustom) "أندرويد ${Build.VERSION.RELEASE} لا يسمح للتطبيقات باختيار اسم الشبكة، فاختاره أندرويد بنفسه." else null,
                customDenied = wantsCustom,
            )
        }
    }

    @Suppress("UNUSED_PARAMETER")
    private fun fallbackNote(reason: String): String =
        "هذا الهاتف لا يسمح للتطبيقات باختيار اسم الشبكة وكلمة السر، لذلك اختارهما أندرويد بنفسه " +
            "وقد يتغيّران في كل مرة. تتصل الأجهزة بالاسم وكلمة السر الظاهرين أعلاه."

    private fun startPlain(wifiManager: WifiManager, note: String?, customDenied: Boolean = false) {
        try {
            wifiManager.startLocalOnlyHotspot(makeCallback(note, onFailedOverride = null, customDenied), Handler(Looper.getMainLooper()))
        } catch (e: Throwable) {
            reservation = null
            status.value = HotspotState.Failed(describe(unwrap(e)))
        }
    }

    private fun makeCallback(
        note: String?,
        onFailedOverride: ((String) -> Unit)?,
        customDenied: Boolean = false,
    ) = object : WifiManager.LocalOnlyHotspotCallback() {
        override fun onStarted(res: WifiManager.LocalOnlyHotspotReservation) {
            reservation = res
            var ssid: String? = null
            var password: String? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                runCatching {
                    val soft = res.softApConfiguration
                    ssid = soft.ssid
                    password = soft.passphrase
                }
            }
            if (ssid == null || password == null) {
                runCatching {
                    @Suppress("DEPRECATION")
                    val config = res.wifiConfiguration
                    if (ssid == null) ssid = config?.SSID
                    if (password == null) password = config?.preSharedKey
                }
            }
            status.value = HotspotState.On(
                ssid = (ssid ?: "(unknown)").trim('"'),
                password = password ?: "(unknown)",
                note = note,
                customDenied = customDenied,
            )
        }

        override fun onStopped() {
            reservation = null
            status.value = HotspotState.Off
        }

        override fun onFailed(reason: Int) {
            reservation = null
            val text = when (reason) {
                ERROR_NO_CHANNEL -> "No Wi-Fi channel available"
                ERROR_GENERIC -> "Generic failure"
                ERROR_INCOMPATIBLE_MODE -> "Wi-Fi is in a mode that can't host a hotspot right now (turn off the normal hotspot/tethering first)"
                ERROR_TETHERING_DISALLOWED -> "Tethering is disallowed on this device (MDM/admin policy)"
                else -> "Failed (code $reason)"
            }
            if (onFailedOverride != null) onFailedOverride(text) else status.value = HotspotState.Failed(text)
        }
    }

    private fun unwrap(e: Throwable): Throwable =
        if (e is java.lang.reflect.InvocationTargetException && e.targetException != null) e.targetException else e

    private fun describe(e: Throwable): String = when (e) {
        is NoSuchMethodException -> "not supported by this Android version"
        is SecurityException -> "permission denied by Android"
        else -> e.message ?: e.javaClass.simpleName
    }

    /**
     * Builds a [SoftApConfiguration] with the saved name/password and hands it to the
     * config-taking `startLocalOnlyHotspot` overload, all through reflection: the builder's
     * setters and that overload are system/hidden API before Android 16, and their names and
     * signatures differ between versions (`setSsid(String)` on 11-12, `setWifiSsid(WifiSsid)`
     * from 13, `startLocalOnlyHotspotWithConfiguration` on 16). Every candidate is tried; if the
     * device exposes none of them (most phones block hidden API for normal apps), this throws and
     * [start] falls back to Android's own generated name/password instead of failing.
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
        if (ssid != null) setSsid(builderClass, builder, ssid)
        if (password != null) {
            builderClass
                .getMethod("setPassphrase", String::class.java, Int::class.javaPrimitiveType)
                .invoke(builder, password, SoftApConfiguration.SECURITY_TYPE_WPA2_PSK)
        }
        val config = builder.build()

        val candidates = WifiManager::class.java.methods.filter { m ->
            (m.name == "startLocalOnlyHotspotWithConfiguration" || m.name == "startLocalOnlyHotspot") &&
                m.parameterTypes.size == 3 &&
                m.parameterTypes[0] == SoftApConfiguration::class.java &&
                m.parameterTypes[1] == java.util.concurrent.Executor::class.java &&
                WifiManager.LocalOnlyHotspotCallback::class.java.isAssignableFrom(m.parameterTypes[2])
        }.sortedBy { if (it.name == "startLocalOnlyHotspotWithConfiguration") 0 else 1 }
        if (candidates.isEmpty()) throw NoSuchMethodException("startLocalOnlyHotspot(SoftApConfiguration, Executor, Callback)")
        candidates.first().invoke(wifiManager, config, context.mainExecutor, callback)
    }

    private fun setSsid(builderClass: Class<*>, builder: Any, ssid: String) {
        // Android 13+: setWifiSsid(WifiSsid.fromBytes(utf8)).
        if (Build.VERSION.SDK_INT >= 33) {
            val ok = runCatching {
                val wifiSsidClass = Class.forName("android.net.wifi.WifiSsid")
                val wifiSsid = wifiSsidClass.getMethod("fromBytes", ByteArray::class.java)
                    .invoke(null, ssid.toByteArray(Charsets.UTF_8))
                builderClass.getMethod("setWifiSsid", wifiSsidClass).invoke(builder, wifiSsid)
            }.isSuccess
            if (ok) return
        }
        // Android 11-12 (and some later builds): setSsid(String).
        builderClass.getMethod("setSsid", String::class.java).invoke(builder, ssid)
    }

    /**
     * Opens the phone's own hotspot (tethering) settings, where the user can set a fixed name and password that
     * Android won't let this app set. There is no public intent for it, so the known screens are tried in turn,
     * ending with the general wireless settings.
     */
    fun openSystemHotspotSettings(context: Context): Boolean {
        val intents = listOf(
            android.content.Intent("android.settings.TETHER_SETTINGS"),
            android.content.Intent().setClassName("com.android.settings", "com.android.settings.TetherSettings"),
            android.content.Intent().setClassName("com.android.settings", "com.android.settings.Settings\$TetherSettingsActivity"),
            android.content.Intent().setClassName("com.android.settings", "com.android.settings.Settings\$WifiApSettingsActivity"),
            android.content.Intent(android.provider.Settings.ACTION_WIRELESS_SETTINGS),
            android.content.Intent(android.provider.Settings.ACTION_SETTINGS),
        )
        for (intent in intents) {
            intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            if (runCatching { context.startActivity(intent) }.isSuccess) return true
        }
        return false
    }

    fun stop() {
        reservation?.close()
        reservation = null
        status.value = HotspotState.Off
    }
}
