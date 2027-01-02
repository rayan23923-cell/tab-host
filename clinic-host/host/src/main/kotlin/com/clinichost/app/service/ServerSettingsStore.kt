package com.clinichost.app.service

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.clinicsystem.api.push.NtfySettings
import java.security.SecureRandom
import java.util.Base64

/**
 * Everything clinic-host needs to boot clinic-system's server, persisted per-install.
 *
 * The JWT signing secret and the admin bootstrap password are generated locally on first run
 * (never hardcoded, never the well-known `dev-insecure-secret-change-me` / `admin-change-me`
 * defaults clinic-system falls back to) and stored in an Android Keystore-backed encrypted
 * file — appropriate since, unlike the JVM `server/`/`clinic-system` deployments, this secret
 * lives on a device a patient could physically pick up in the waiting room.
 */
class ServerSettingsStore(context: Context) {

    private val prefs = run {
        val masterKey = MasterKey.Builder(context)
            .setKeyGenParameterSpec(
                KeyGenParameterSpec.Builder(MasterKey.DEFAULT_MASTER_KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            .build()
        EncryptedSharedPreferences.create(
            context,
            "clinic_host_server_settings",
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }

    var port: Int
        get() = prefs.getInt(KEY_PORT, DEFAULT_PORT)
        set(value) = prefs.edit().putInt(KEY_PORT, value).apply()

    var autoStartOnBoot: Boolean
        get() = prefs.getBoolean(KEY_AUTO_START, true)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_START, value).apply()

    var adminEmail: String
        get() = prefs.getString(KEY_ADMIN_EMAIL, DEFAULT_ADMIN_EMAIL) ?: DEFAULT_ADMIN_EMAIL
        set(value) = prefs.edit().putString(KEY_ADMIN_EMAIL, value).apply()

    /** See [BackupWorker] — off by default since it briefly stops the server while it runs. */
    var autoBackupEnabled: Boolean
        get() = prefs.getBoolean(KEY_AUTO_BACKUP, false)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_BACKUP, value).apply()

    /**
     * The server-side opt-in for AI features (see [com.clinicsystem.core.config.AppConfig.aiEnabled]).
     * Off by default; also needs [anthropicApiKey] set before AI actually does anything.
     */
    var aiEnabled: Boolean
        get() = prefs.getBoolean(KEY_AI_ENABLED, false)
        set(value) = prefs.edit().putBoolean(KEY_AI_ENABLED, value).apply()

    /**
     * Same encrypted store as [jwtSecret]/[adminPassword] — appropriate since, like those, this
     * key lives on a device a patient could physically pick up in the waiting room. Null means
     * AI stays unavailable regardless of [aiEnabled]; see [com.clinicsystem.ai.AiService].
     */
    var anthropicApiKey: String?
        get() = prefs.getString(KEY_ANTHROPIC_API_KEY, null)
        set(value) = prefs.edit().putString(KEY_ANTHROPIC_API_KEY, value?.trim()?.takeIf { it.isNotEmpty() }).apply()

    /** See [com.clinicsystem.core.config.AppConfig.aiMockMode] — lets AI be tried out with fake,
     * clearly-labeled responses before [anthropicApiKey] is provisioned. */
    var aiMockMode: Boolean
        get() = prefs.getBoolean(KEY_AI_MOCK_MODE, false)
        set(value) = prefs.edit().putBoolean(KEY_AI_MOCK_MODE, value).apply()

    /**
     * Which dashboard this device's owner sees: the doctor-facing simple view (status, storage,
     * backups, connecting a device — no jargon) or the full technical view (port, hotspot, SMS
     * test, raw settings). Defaults to simple since most installs are run by clinic staff, not
     * whoever set the tablet up.
     */
    var simpleMode: Boolean
        get() = prefs.getBoolean(KEY_SIMPLE_MODE, true)
        set(value) = prefs.edit().putBoolean(KEY_SIMPLE_MODE, value).apply()

    /** Generated once on first access and reused for the life of the install. */
    val jwtSecret: String
        get() = prefs.getString(KEY_JWT_SECRET, null) ?: generateSecret().also {
            prefs.edit().putString(KEY_JWT_SECRET, it).apply()
        }

    /**
     * Generated once on first access unless [setAdminPassword] is called explicitly from the
     * setup screen — either way, callers should surface this once (e.g. right after first
     * launch) so whoever runs the clinic actually knows the admin login, since it is never the
     * clinic-system default.
     */
    val adminPassword: String
        get() = prefs.getString(KEY_ADMIN_PASSWORD, null) ?: generateSecret(byteLength = 12).also {
            prefs.edit().putString(KEY_ADMIN_PASSWORD, it).apply()
        }

    fun setAdminPassword(password: String) {
        prefs.edit().putString(KEY_ADMIN_PASSWORD, password).apply()
    }

    /** Local cache of the admin account's username, kept in sync after a successful rename. */
    var adminUsername: String
        get() = prefs.getString(KEY_ADMIN_USERNAME, DEFAULT_ADMIN_USERNAME) ?: DEFAULT_ADMIN_USERNAME
        set(value) = prefs.edit().putString(KEY_ADMIN_USERNAME, value).apply()

    /**
     * Custom hotspot name/password, set from the Advanced dashboard. Null means "let Android pick
     * one" — [HotspotManager] only passes a [android.net.wifi.SoftApConfiguration] when both this
     * and the platform version (API 30+) support it; on older Android these are silently ignored
     * rather than failing the whole hotspot.
     */
    var hotspotSsid: String?
        get() = prefs.getString(KEY_HOTSPOT_SSID, null)
        set(value) = prefs.edit().putString(KEY_HOTSPOT_SSID, value).apply()

    var hotspotPassword: String?
        get() = prefs.getString(KEY_HOTSPOT_PASSWORD, null)
        set(value) = prefs.edit().putString(KEY_HOTSPOT_PASSWORD, value).apply()

    /** Set once this phone refused a fixed hotspot name, so the dashboard points to the phone's own hotspot settings. */
    var hotspotCustomDenied: Boolean
        get() = prefs.getBoolean(KEY_HOTSPOT_CUSTOM_DENIED, false)
        set(value) = prefs.edit().putBoolean(KEY_HOTSPOT_CUSTOM_DENIED, value).apply()

    /**
     * Name/password of the phone's own hotspot (set in Android's settings), typed here by the user because apps
     * can't read them; only used to draw the "join the network" QR code.
     */
    var systemHotspotSsid: String?
        get() = prefs.getString(KEY_SYSTEM_HOTSPOT_SSID, null)
        set(value) = prefs.edit().putString(KEY_SYSTEM_HOTSPOT_SSID, value).apply()

    var systemHotspotPassword: String?
        get() = prefs.getString(KEY_SYSTEM_HOTSPOT_PASSWORD, null)
        set(value) = prefs.edit().putString(KEY_SYSTEM_HOTSPOT_PASSWORD, value).apply()

    /**
     * Fixed name + HTTPS inside the clinic (clinic-system's LocalHttps): the DuckDNS sub-domain this server keeps
     * pointed at its LAN address and gets a Let's Encrypt certificate for. Both this and [duckDnsToken] must be
     * set for it to run. The token lives in this encrypted store like the other secrets.
     */
    var duckDnsDomain: String?
        get() = prefs.getString(KEY_DUCKDNS_DOMAIN, null)
        set(value) = prefs.edit().putString(KEY_DUCKDNS_DOMAIN, value?.trim()?.takeIf { it.isNotEmpty() }).apply()

    var duckDnsToken: String?
        get() = prefs.getString(KEY_DUCKDNS_TOKEN, null)
        set(value) = prefs.edit().putString(KEY_DUCKDNS_TOKEN, value?.trim()?.takeIf { it.isNotEmpty() }).apply()

    var httpsPort: Int
        get() = prefs.getInt(KEY_HTTPS_PORT, 8443)
        set(value) = prefs.edit().putInt(KEY_HTTPS_PORT, value).apply()

    /**
     * HTTPS with no internet at all (clinic-system's OfflineHttps): the server's own certificate authority,
     * installed once on each device from `/https-setup`, and the name [localHostName]`.local`. On by default;
     * the DuckDNS mode above takes over when its name and token are set.
     */
    var localHttpsEnabled: Boolean
        get() = prefs.getBoolean(KEY_LOCAL_HTTPS, true)
        set(value) = prefs.edit().putBoolean(KEY_LOCAL_HTTPS, value).apply()

    var localHostName: String
        get() = prefs.getString(KEY_LOCAL_HOSTNAME, null) ?: "azo-clinic"
        set(value) = prefs.edit().putString(KEY_LOCAL_HOSTNAME, value.trim().lowercase().removeSuffix(".local").takeIf { it.isNotEmpty() }).apply()

    /**
     * Outgoing tunnel to the cloud server that exposes the clinic API on the internet (see [PublicTunnel]).
     * Nothing is stored until a tunnel setup is imported ([TunnelImport]); the private key lives in this same
     * Keystore-encrypted store as the JWT secret. Switched on by default once imported.
     */
    var tunnelEnabled: Boolean
        get() = prefs.getBoolean(KEY_TUNNEL_ENABLED, true)
        set(value) = prefs.edit().putBoolean(KEY_TUNNEL_ENABLED, value).apply()

    /** The address clients type in clinic-app to use the tunnel, e.g. `https://azoclinic.duckdns.org:8443`. */
    var tunnelPublicUrl: String?
        get() = prefs.getString(KEY_TUNNEL_PUBLIC_URL, null)
        set(value) = prefs.edit().putString(KEY_TUNNEL_PUBLIC_URL, value).apply()

    fun saveTunnel(config: TunnelConfig, publicUrl: String?) {
        prefs.edit()
            .putString(KEY_TUNNEL_HOST, config.host)
            .putInt(KEY_TUNNEL_PORT, config.port)
            .putString(KEY_TUNNEL_USER, config.user)
            .putString(KEY_TUNNEL_KEY, config.privateKeyPem)
            .putString(KEY_TUNNEL_HOST_KEY, config.hostKeyLine)
            .putInt(KEY_TUNNEL_REMOTE_PORT, config.remotePort)
            .putString(KEY_TUNNEL_PUBLIC_URL, publicUrl)
            .apply()
    }

    /** The saved tunnel, aimed at this server's own [port]; null when none has been imported. */
    fun tunnelConfig(): TunnelConfig? {
        val host = prefs.getString(KEY_TUNNEL_HOST, null) ?: return null
        val user = prefs.getString(KEY_TUNNEL_USER, null) ?: return null
        val key = prefs.getString(KEY_TUNNEL_KEY, null) ?: return null
        val hostKey = prefs.getString(KEY_TUNNEL_HOST_KEY, null) ?: return null
        return TunnelConfig(
            host = host,
            port = prefs.getInt(KEY_TUNNEL_PORT, 22),
            user = user,
            privateKeyPem = key,
            hostKeyLine = hostKey,
            remotePort = prefs.getInt(KEY_TUNNEL_REMOTE_PORT, TunnelConfig.DEFAULT_REMOTE_PORT),
            localPort = port,
        )
    }

    /**
     * The server password (PBKDF2 hash, see [com.clinicsystem.api.control.ServerPassword]) that protects the
     * `/server-admin` web page. Null until set here or, the first time, from a browser on this device.
     */
    var serverPasswordHash: String?
        get() = prefs.getString(KEY_SERVER_PASSWORD_HASH, null)
        set(value) = prefs.edit().putString(KEY_SERVER_PASSWORD_HASH, value).apply()

    /** Start/stop/restart/status by SMS (see [SmsCommandReceiver]); off until a code is set and this is on. */
    var smsControlEnabled: Boolean
        get() = prefs.getBoolean(KEY_SMS_CONTROL, false)
        set(value) = prefs.edit().putBoolean(KEY_SMS_CONTROL, value).apply()

    /** The secret word every SMS command must carry, e.g. «تشغيل 4821». */
    var smsControlCode: String?
        get() = prefs.getString(KEY_SMS_CODE, null)
        set(value) = prefs.edit().putString(KEY_SMS_CODE, value?.trim()?.takeIf { it.isNotEmpty() }).apply()

    /** Comma-separated phone numbers allowed to send commands; empty = any number that knows the code. */
    var smsControlNumbers: String
        get() = prefs.getString(KEY_SMS_NUMBERS, "") ?: ""
        set(value) = prefs.edit().putString(KEY_SMS_NUMBERS, value.trim()).apply()

    /** Phone notifications through ntfy; off until turned on. The random topic is made on first use. */
    var ntfy: NtfySettings
        get() = NtfySettings(
            enabled = prefs.getBoolean(KEY_NTFY_ENABLED, false),
            server = prefs.getString(KEY_NTFY_SERVER, null) ?: NtfySettings.DEFAULT_SERVER,
            topic = prefs.getString(KEY_NTFY_TOPIC, null)
                ?: NtfySettings.newTopic().also { prefs.edit().putString(KEY_NTFY_TOPIC, it).apply() },
            token = prefs.getString(KEY_NTFY_TOKEN, null),
            includeDetails = prefs.getBoolean(KEY_NTFY_DETAILS, false),
        )
        set(value) = prefs.edit()
            .putBoolean(KEY_NTFY_ENABLED, value.enabled)
            .putString(KEY_NTFY_SERVER, value.server)
            .putString(KEY_NTFY_TOPIC, value.topic.ifEmpty { NtfySettings.newTopic() })
            .putString(KEY_NTFY_TOKEN, value.token)
            .putBoolean(KEY_NTFY_DETAILS, value.includeDetails)
            .apply()

    /**
     * Every saved setting, secrets included, for moving the server to the standalone app
     * ([ServerMove]). The encrypted file can't simply be copied: its key lives in this app's own
     * Android Keystore, which no other app can use.
     */
    fun exportAll(): android.os.Bundle = android.os.Bundle().apply {
        for ((key, value) in prefs.all) {
            when (value) {
                is String -> putString(key, value)
                is Int -> putInt(key, value)
                is Boolean -> putBoolean(key, value)
                is Long -> putLong(key, value)
                is Float -> putFloat(key, value)
            }
        }
    }

    /** Replaces every saved setting with [settings], as [exportAll] wrote them. */
    fun importAll(settings: android.os.Bundle) {
        val edit = prefs.edit().clear()
        for (key in settings.keySet()) {
            @Suppress("DEPRECATION")
            when (val value = settings.get(key)) {
                is String -> edit.putString(key, value)
                is Int -> edit.putInt(key, value)
                is Boolean -> edit.putBoolean(key, value)
                is Long -> edit.putLong(key, value)
                is Float -> edit.putFloat(key, value)
            }
        }
        edit.commit()
    }

    private fun generateSecret(byteLength: Int = 32): String {
        val bytes = ByteArray(byteLength)
        SecureRandom().nextBytes(bytes)
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }

    companion object {
        private const val KEY_PORT = "port"
        private const val KEY_AUTO_START = "auto_start_on_boot"
        private const val KEY_ADMIN_EMAIL = "admin_email"
        private const val KEY_AUTO_BACKUP = "auto_backup_enabled"
        private const val KEY_AI_ENABLED = "ai_enabled"
        private const val KEY_ANTHROPIC_API_KEY = "anthropic_api_key"
        private const val KEY_AI_MOCK_MODE = "ai_mock_mode"
        private const val KEY_DUCKDNS_DOMAIN = "duckdns_domain"
        private const val KEY_DUCKDNS_TOKEN = "duckdns_token"
        private const val KEY_HTTPS_PORT = "https_port"
        private const val KEY_LOCAL_HTTPS = "local_https"
        private const val KEY_LOCAL_HOSTNAME = "local_hostname"
        private const val KEY_SIMPLE_MODE = "simple_mode"
        private const val KEY_JWT_SECRET = "jwt_secret"
        private const val KEY_ADMIN_PASSWORD = "admin_password"
        private const val KEY_ADMIN_USERNAME = "admin_username"
        private const val KEY_HOTSPOT_SSID = "hotspot_ssid"
        private const val KEY_HOTSPOT_PASSWORD = "hotspot_password"
        private const val KEY_HOTSPOT_CUSTOM_DENIED = "hotspot_custom_denied"
        private const val KEY_SYSTEM_HOTSPOT_SSID = "system_hotspot_ssid"
        private const val KEY_SYSTEM_HOTSPOT_PASSWORD = "system_hotspot_password"
        private const val KEY_TUNNEL_ENABLED = "tunnel_enabled"
        private const val KEY_TUNNEL_HOST = "tunnel_host"
        private const val KEY_TUNNEL_PORT = "tunnel_port"
        private const val KEY_TUNNEL_USER = "tunnel_user"
        private const val KEY_TUNNEL_KEY = "tunnel_private_key"
        private const val KEY_TUNNEL_HOST_KEY = "tunnel_host_key"
        private const val KEY_TUNNEL_REMOTE_PORT = "tunnel_remote_port"
        private const val KEY_TUNNEL_PUBLIC_URL = "tunnel_public_url"
        private const val KEY_SERVER_PASSWORD_HASH = "server_password_hash"
        private const val KEY_SMS_CONTROL = "sms_control_enabled"
        private const val KEY_SMS_CODE = "sms_control_code"
        private const val KEY_SMS_NUMBERS = "sms_control_numbers"
        private const val KEY_NTFY_ENABLED = "ntfy_enabled"
        private const val KEY_NTFY_SERVER = "ntfy_server"
        private const val KEY_NTFY_TOPIC = "ntfy_topic"
        private const val KEY_NTFY_TOKEN = "ntfy_token"
        private const val KEY_NTFY_DETAILS = "ntfy_details"
        const val DEFAULT_PORT = 8080
        const val DEFAULT_ADMIN_EMAIL = "admin@clinic.local"
        const val DEFAULT_ADMIN_USERNAME = "admin"
    }
}
