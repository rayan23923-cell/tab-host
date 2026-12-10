package com.clinichost.app.service

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.text.TextUtils
import java.net.Inet4Address
import java.net.NetworkInterface

private const val TAILSCALE_PACKAGE = "com.tailscale.ipn"

/**
 * Whether the tablet can be reached remotely over Tailscale — installed and, separately,
 * actually connected right now. There's no official cross-app API for the second question (this
 * app isn't Tailscale's own client), but Tailscale's Android client assigns itself an address in
 * the CGNAT range (100.64.0.0/10) on its tun interface whenever connected — the same range every
 * device in this conversation's tailnet used (e.g. honor-pad-x9 at 100.97.65.14) — so scanning
 * for that is a reliable, permission-light proxy that needs nothing beyond what this app already
 * declares.
 */
object TailscaleStatus {

    fun isInstalled(context: Context): Boolean {
        return try {
            context.packageManager.getPackageInfo(TAILSCALE_PACKAGE, 0)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }
    }

    /** The device's current Tailscale address (e.g. "100.97.65.14"), or null if Tailscale isn't
     * connected right now (not installed, installed but signed out, or toggled off). */
    fun connectedAddress(): String? {
        return try {
            NetworkInterface.getNetworkInterfaces().asSequence()
                .flatMap { it.inetAddresses.asSequence() }
                .filterIsInstance<Inet4Address>()
                .map { it.hostAddress }
                .firstOrNull { it != null && isCgnatAddress(it) }
        } catch (e: Exception) {
            null
        }
    }

    /** 100.64.0.0/10: the whole CGNAT block, so this doesn't just check a "100." prefix (that
     * would also match a plain LAN address if a router happened to use 100.x.x.x, unlikely but
     * not impossible). */
    private fun isCgnatAddress(address: String): Boolean {
        val parts = address.split(".")
        if (parts.size != 4) return false
        val first = parts[0].toIntOrNull() ?: return false
        val second = parts[1].toIntOrNull() ?: return false
        return first == 100 && second in 64..127
    }

    fun openInPlayStore(context: Context) {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$TAILSCALE_PACKAGE"))
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    fun openApp(context: Context): Boolean {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(TAILSCALE_PACKAGE) ?: return false
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(launchIntent)
        return true
    }

    /**
     * Whether this APK declares [TailscaleReconnectAccessibilityService] at all. The standalone
     * Clinic Host app does; the clinic-app APK that bundles this server removes it from its
     * manifest, because Google Play Protect blocks sideloaded apps that combine an accessibility
     * service with SMS permissions. Without it the auto-reconnect section has nothing to enable.
     */
    fun isAccessibilityServiceDeclared(context: Context): Boolean = try {
        context.packageManager.getServiceInfo(
            android.content.ComponentName(context, TailscaleReconnectAccessibilityService::class.java),
            0,
        )
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    /**
     * Whether [TailscaleReconnectAccessibilityService] is enabled — it needs a one-time manual
     * grant under Settings → Accessibility like any accessibility service; there is no API for
     * an app to enable its own. Checked the standard way: this service's component name must
     * appear in the colon-separated ENABLED_ACCESSIBILITY_SERVICES system setting.
     */
    fun isAccessibilityServiceEnabled(context: Context): Boolean {
        val expected = "${context.packageName}/${TailscaleReconnectAccessibilityService::class.java.name}"
        val enabled = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?: return false
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabled)
        for (componentName in splitter) {
            if (componentName.equals(expected, ignoreCase = true)) return true
        }
        return false
    }

    fun openAccessibilitySettings(context: Context) {
        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }
}
