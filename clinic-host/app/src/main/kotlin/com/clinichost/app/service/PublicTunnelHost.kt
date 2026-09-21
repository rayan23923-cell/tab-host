package com.clinichost.app.service

import android.content.Context
import android.util.Log
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONObject

/**
 * Process-wide owner of the [PublicTunnel], so the server's foreground service and the dashboard switch drive
 * the same one connection. [sync] is safe to call any time: it (re)reads the settings and starts or stops the
 * tunnel to match.
 */
object PublicTunnelHost {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val tunnel = PublicTunnel(scope, JschTunnelConnector())

    val status: StateFlow<TunnelStatus> get() = tunnel.status

    fun sync(context: Context) {
        val settings = ServerSettingsStore(context.applicationContext)
        TunnelImport.importIfPresent(context.applicationContext, settings)
        val config = settings.tunnelConfig()
        if (settings.tunnelEnabled && config != null) tunnel.start(config) else tunnel.stop()
    }

    /** Skips the reconnect wait, e.g. right after the device gets a network. */
    fun retryNow() = tunnel.retryNow()

    fun stop() = tunnel.stop()
}

/**
 * Hands a tunnel setup to the app without typing a key on a tablet keyboard: a JSON file dropped into the app's
 * private files folder (`adb`, or the file manager of a debug build) is read once, stored encrypted, and deleted.
 *
 * ```json
 * { "host": "203.0.113.5", "port": 22, "user": "tunnel", "privateKey": "-----BEGIN EC PRIVATE KEY-----\n...",
 *   "hostKey": "203.0.113.5 ecdsa-sha2-nistp256 AAAA...", "remotePort": 18080, "publicUrl": "https://example.org:8443" }
 * ```
 */
object TunnelImport {
    const val FILE_NAME = "tunnel-import.json"

    fun importIfPresent(context: Context, settings: ServerSettingsStore): Boolean {
        val file = File(context.filesDir, FILE_NAME)
        if (!file.isFile) return false
        return try {
            val (config, publicUrl) = parse(file.readText())
            settings.saveTunnel(config, publicUrl)
            file.delete()
            true
        } catch (e: Exception) {
            // Left in place so the mistake can be fixed and retried; never logs the key itself.
            Log.e("TunnelImport", "Ignoring $FILE_NAME: ${e.message}")
            false
        }
    }

    internal fun parse(json: String): Pair<TunnelConfig, String?> {
        val o = JSONObject(json)
        fun required(name: String) = o.optString(name).takeIf { it.isNotBlank() } ?: error("missing \"$name\"")
        val key = required("privateKey")
        require(key.contains("PRIVATE KEY")) { "\"privateKey\" is not a PEM private key" }
        val hostKey = required("hostKey").trim()
        require(hostKey.split(' ').size >= 3) { "\"hostKey\" must be a known_hosts line: host algorithm base64" }
        val config = TunnelConfig(
            host = required("host"),
            port = o.optInt("port", 22),
            user = required("user"),
            privateKeyPem = key,
            hostKeyLine = hostKey,
            remotePort = o.optInt("remotePort", TunnelConfig.DEFAULT_REMOTE_PORT),
            localPort = 0, // filled in from the server's own port when the settings are read back
        )
        return config to o.optString("publicUrl").takeIf { it.isNotBlank() }
    }
}
