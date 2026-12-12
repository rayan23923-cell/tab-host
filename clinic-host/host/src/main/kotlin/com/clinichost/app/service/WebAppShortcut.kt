package com.clinichost.app.service

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.security.KeyChain
import com.clinichost.app.R
import com.clinichost.app.ui.WebAppLauncherActivity
import com.clinichost.app.update.ServerUpdater
import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.api.https.LocalHttpsStatus
import java.net.InetAddress
import java.security.KeyStore
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * The browser version of the clinic system as an icon on this device's home screen.
 *
 * The icon opens [WebAppLauncherActivity], which picks the link at the moment it is tapped
 * ([bestUrl]): the server's fixed name over HTTPS (its DNS link) when this device trusts the
 * certificate and can reach the name, otherwise the server on this device itself.
 *
 * Android lets no app put an icon on the home screen by itself: it asks "Add to home screen?"
 * once. So on the first start after an install or an update of the standalone server app
 * ([onAppStart]) the app asks for it, unless the icon is already there; the same icon is also
 * in the app icon's long-press menu, which needs no question.
 */
object WebAppShortcut {
    const val SHORTCUT_ID = "clinic_web_app"
    private const val PREFS = "clinic_web_app"
    private const val KEY_ASKED_VERSION = "pin_asked_version"

    private fun manager(context: Context): ShortcutManager? = context.getSystemService(ShortcutManager::class.java)

    private fun shortcut(context: Context): ShortcutInfo {
        val intent = Intent(context, WebAppLauncherActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        return ShortcutInfo.Builder(context, SHORTCUT_ID)
            .setShortLabel("العيادة ويب")
            .setLongLabel("نظام العيادة (نسخة الويب)")
            .setIcon(Icon.createWithResource(context, R.mipmap.clinic_host_launcher))
            .setIntent(intent)
            .build()
    }

    /** True when the icon is on the home screen. */
    fun isPinned(context: Context): Boolean =
        runCatching { manager(context)?.pinnedShortcuts.orEmpty().any { it.id == SHORTCUT_ID && it.isEnabled } }.getOrDefault(false)

    /** Whether this device's home screen takes icons from apps at all. */
    fun canPin(context: Context): Boolean = runCatching { manager(context)?.isRequestPinShortcutSupported == true }.getOrDefault(false)

    /** Puts the icon in the long-press menu and refreshes one already on the home screen. No question asked. */
    fun publish(context: Context) {
        val sm = manager(context) ?: return
        val info = shortcut(context)
        runCatching { sm.addDynamicShortcuts(listOf(info)) }
        if (isPinned(context)) runCatching { sm.updateShortcuts(listOf(info)) }
    }

    /** Asks Android to put the icon on the home screen (Android shows its own "Add" question). */
    fun requestPin(context: Context): Boolean {
        val sm = manager(context) ?: return false
        publish(context)
        if (isPinned(context)) return true
        if (!canPin(context)) return false
        return runCatching { sm.requestPinShortcut(shortcut(context), null) }.getOrDefault(false)
    }

    /**
     * The app opened (MainActivity) or the server started (its foreground service). On the first
     * of these after an install or update of the standalone server app, asks once for the icon.
     * Android allows that question only while the app is on screen or its foreground service runs,
     * which is the case at both callers.
     */
    @Synchronized
    fun onAppStart(context: Context) {
        val app = context.applicationContext
        publish(app)
        if (!ServerUpdater.isStandalone(app)) return // the clinic app has its own icon
        val version = ServerUpdater.currentVersionCode(app)
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getLong(KEY_ASKED_VERSION, -1L) == version) return
        // Remembered first, so the app and its service starting together ask only once.
        prefs.edit().putLong(KEY_ASKED_VERSION, version).commit()
        if (!isPinned(app)) requestPin(app)
    }

    /**
     * The link the icon opens now. Blocking (a name lookup), so call it off the main thread.
     *  - HTTPS ready and trusted here (a public certificate, or the clinic's own one installed on
     *    this device): the fixed name, `https://<name>:<port>/`, or the same by number when this
     *    device can't look the name up.
     *  - Otherwise the server on this device itself, `http://localhost:<port>/`, which browsers
     *    treat as secure with no certificate at all.
     */
    fun bestUrl(context: Context): String {
        val local = "http://localhost:${ServerSettingsStore(context.applicationContext).port}/"
        val https = LocalHttps.status.value as? LocalHttpsStatus.Ready ?: return local
        if (https.needsCaInstall && ClinicCertificate.isTrusted() != true) return local
        if (resolves(https.name)) return https.url
        return https.addressUrl ?: local
    }

    private fun resolves(name: String): Boolean {
        val pool = Executors.newSingleThreadExecutor()
        return try {
            pool.submit<Boolean> { InetAddress.getAllByName(name).isNotEmpty() }.get(2, TimeUnit.SECONDS)
        } catch (_: Exception) {
            false
        } finally {
            pool.shutdownNow()
        }
    }
}

/**
 * The clinic's own certificate authority (offline HTTPS mode, served at `/ca.crt`) on this device.
 *
 * Android never lets an app trust a certificate authority silently. Up to Android 10 the app can
 * open Android's own install screen with the certificate filled in ([installIntent]); the person
 * only names it and confirms with the screen lock. From Android 11 that screen refuses certificate
 * authorities from apps, so the app saves the file to Downloads ([saveToDownloads]) and opens
 * Settings, where it is installed from "Install a certificate > CA certificate".
 */
object ClinicCertificate {
    const val FILE_NAME = "azo-clinic-ca.crt"

    /** The clinic's CA while the offline HTTPS mode runs, else null. */
    fun current(): X509Certificate? = LocalHttps.caCertificatePem?.let { pem ->
        runCatching {
            CertificateFactory.getInstance("X.509").generateCertificate(pem.byteInputStream()) as X509Certificate
        }.getOrNull()
    }

    /** Whether this device trusts the clinic's CA; null when there is none (no offline HTTPS now). */
    fun isTrusted(ca: X509Certificate? = current()): Boolean? {
        ca ?: return null
        return runCatching {
            val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
            store.aliases().toList().any { alias ->
                store.getCertificate(alias)?.encoded?.contentEquals(ca.encoded) == true
            }
        }.getOrDefault(false)
    }

    /** True where Android's own install screen still takes a CA from an app (Android 10 and older). */
    val installScreenWorks: Boolean get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.R

    /** Android's install screen with the clinic's CA filled in, up to Android 10. */
    fun installIntent(ca: X509Certificate): Intent? {
        if (!installScreenWorks) return null
        return KeyChain.createInstallIntent()
            .putExtra(KeyChain.EXTRA_CERTIFICATE, ca.encoded)
            .putExtra(KeyChain.EXTRA_NAME, "A-ZO Clinic")
    }

    /** Saves the CA as Downloads/[FILE_NAME] (once), for Settings to install it from. Android 10+. */
    fun saveToDownloads(context: Context, ca: X509Certificate): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val resolver = context.contentResolver
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        return runCatching {
            val exists = resolver.query(
                collection,
                arrayOf(MediaStore.Downloads._ID),
                "${MediaStore.Downloads.DISPLAY_NAME} = ? AND ${MediaStore.Downloads.SIZE} = ?",
                arrayOf(FILE_NAME, ca.encoded.size.toString()),
                null,
            )?.use { it.count > 0 } == true
            if (exists) return@runCatching true
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, FILE_NAME)
                put(MediaStore.Downloads.MIME_TYPE, "application/x-x509-ca-cert")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val uri = resolver.insert(collection, values) ?: return@runCatching false
            resolver.openOutputStream(uri)?.use { it.write(ca.encoded) } ?: return@runCatching false
            true
        }.getOrDefault(false)
    }
}
