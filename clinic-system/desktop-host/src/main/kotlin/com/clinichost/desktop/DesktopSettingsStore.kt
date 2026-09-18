package com.clinichost.desktop

import java.io.File
import java.security.SecureRandom
import java.util.Base64
import java.util.Properties

/**
 * Everything this desktop host needs to boot clinic-system's server, persisted per install under
 * [baseDir] as a plain properties file. Unlike clinic-host's Android `ServerSettingsStore`
 * (Android Keystore-backed `EncryptedSharedPreferences`), there's no desktop-JVM equivalent of
 * Android Keystore without pulling in a native Windows DPAPI binding — not justified for a
 * LAN-only clinic station kept in a back office, unlike a tablet a patient could pick up in the
 * waiting room. The generated secrets below are still real, per-install random values, never
 * clinic-system's well-known dev defaults; they're just protected by the OS's own per-user file
 * permissions on [baseDir] rather than hardware-backed encryption.
 */
class DesktopSettingsStore(private val baseDir: File) {
    private val file = File(baseDir, "config.properties")
    private val props = Properties()

    init {
        baseDir.mkdirs()
        if (file.exists()) file.inputStream().use { props.load(it) }
    }

    private fun save() {
        file.outputStream().use { props.store(it, "Clinic Host desktop server settings") }
    }

    var port: Int
        get() = props.getProperty(KEY_PORT)?.toIntOrNull() ?: DEFAULT_PORT
        set(value) {
            props.setProperty(KEY_PORT, value.toString())
            save()
        }

    var adminEmail: String
        get() = props.getProperty(KEY_ADMIN_EMAIL) ?: DEFAULT_ADMIN_EMAIL
        set(value) {
            props.setProperty(KEY_ADMIN_EMAIL, value)
            save()
        }

    /**
     * Defaults to true: a clinic station is meant to be always-on, so launching automatically
     * when the PC starts (or whoever runs the clinic logs in) is the behavior clinic staff
     * actually want out of the box, not an opt-in — unlike clinic-host's Android
     * `autoStartOnBoot` default of `true` behind a boot receiver that still needs the app opened
     * once first, this one is applied proactively by [main] on every launch (see its own
     * comment), so a fresh install is already registered after its very first run.
     */
    var autoStartOnBoot: Boolean
        get() = props.getProperty(KEY_AUTO_START)?.toBooleanStrictOrNull() ?: true
        set(value) {
            props.setProperty(KEY_AUTO_START, value.toString())
            save()
        }

    /**
     * Master switch for AI features — off by default; also needs [anthropicApiKey] set before AI
     * actually does anything (see `com.clinicsystem.core.config.AppConfig.aiEnabled`).
     */
    var aiEnabled: Boolean
        get() = props.getProperty(KEY_AI_ENABLED)?.toBooleanStrictOrNull() ?: false
        set(value) {
            props.setProperty(KEY_AI_ENABLED, value.toString())
            save()
        }

    var anthropicApiKey: String?
        get() = props.getProperty(KEY_ANTHROPIC_API_KEY)?.takeIf { it.isNotBlank() }
        set(value) {
            props.setProperty(KEY_ANTHROPIC_API_KEY, value?.trim() ?: "")
            save()
        }

    /** Lets AI be tried out with fake, clearly-labeled responses before [anthropicApiKey] is
     * provisioned — see `com.clinicsystem.core.config.AppConfig.aiMockMode`. */
    var aiMockMode: Boolean
        get() = props.getProperty(KEY_AI_MOCK_MODE)?.toBooleanStrictOrNull() ?: false
        set(value) {
            props.setProperty(KEY_AI_MOCK_MODE, value.toString())
            save()
        }

    /**
     * A reusable Tailscale auth key (generated from the clinic's own Tailscale admin console —
     * never something this app can invent on its own), used by [TailscaleInstaller] to run
     * `tailscale up --authkey=...` unattended after installing Tailscale. Null means Tailscale
     * gets installed but not automatically connected — whoever set the PC up would still need to
     * sign in once via Tailscale's own UI.
     */
    var tailscaleAuthKey: String?
        get() = props.getProperty(KEY_TAILSCALE_AUTH_KEY)?.takeIf { it.isNotBlank() }
        set(value) {
            props.setProperty(KEY_TAILSCALE_AUTH_KEY, value?.trim() ?: "")
            save()
        }

    /** Generated once on first access and reused for the life of the install. */
    val jwtSecret: String
        get() = props.getProperty(KEY_JWT_SECRET) ?: generateSecret().also {
            props.setProperty(KEY_JWT_SECRET, it)
            save()
        }

    /** Generated once on first access; surfaced in the tray UI so whoever sets the PC up
     * actually knows the admin login, since it is never clinic-system's default. */
    val adminPassword: String
        get() = props.getProperty(KEY_ADMIN_PASSWORD) ?: generateSecret(byteLength = 12).also {
            props.setProperty(KEY_ADMIN_PASSWORD, it)
            save()
        }

    private fun generateSecret(byteLength: Int = 32): String {
        val bytes = ByteArray(byteLength)
        SecureRandom().nextBytes(bytes)
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }

    companion object {
        private const val KEY_PORT = "port"
        private const val KEY_ADMIN_EMAIL = "admin_email"
        private const val KEY_AUTO_START = "auto_start_on_boot"
        private const val KEY_AI_ENABLED = "ai_enabled"
        private const val KEY_ANTHROPIC_API_KEY = "anthropic_api_key"
        private const val KEY_AI_MOCK_MODE = "ai_mock_mode"
        private const val KEY_TAILSCALE_AUTH_KEY = "tailscale_auth_key"
        private const val KEY_JWT_SECRET = "jwt_secret"
        private const val KEY_ADMIN_PASSWORD = "admin_password"
        const val DEFAULT_PORT = 8080
        const val DEFAULT_ADMIN_EMAIL = "admin@clinic.local"
    }
}
