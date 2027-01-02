package com.clinicsystem.api.control

import com.clinicsystem.api.push.NtfySettings
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/**
 * One setting of the program that hosts this server (the Android Clinic Host app or the Windows panel), as the
 * `/server-admin` page shows it. The host owns where and how it is stored; the page only reads and changes it.
 *
 * [type] is `bool`, `int`, `text`, `secret` (never sent back to the browser, only replaced) or `choice`.
 */
data class HostSetting(
    val key: String,
    val label: String,
    val type: String,
    val value: String,
    val group: String,
    val hint: String? = null,
    val min: Int? = null,
    val max: Int? = null,
    val choices: List<Pair<String, String>> = emptyList(),
)

/** What happened when the page saved settings. [restarting] means the host restarts the server to apply them. */
data class ApplyResult(val message: String, val restarting: Boolean)

/**
 * The bridge between the server and the program that runs it, set once by that program before (or right after)
 * it calls `startServer`. The plain server with no host program leaves [ServerControlCenter.host] null and the
 * settings page says it is not available there.
 */
interface ServerHostControl {
    /** Shown on the page, e.g. "أندرويد" or "ويندوز". */
    val platformLabel: String

    fun settings(): List<HostSetting>

    /**
     * Applies changed values (key to the new value as text, already limited to keys from [settings]).
     * Throws [IllegalArgumentException] with an Arabic message for a value it refuses.
     */
    fun apply(changes: Map<String, String>): ApplyResult

    /** Restarts the server a moment later, after the current response has gone out. */
    fun restart()

    /** Extra lines for the page's status card (label to value), e.g. the SMS commands. */
    fun info(): List<Pair<String, String>> = emptyList()

    /** The server password, as made by [ServerPassword.hash]; null until one is set. */
    fun passwordHash(): String?

    fun savePasswordHash(hash: String)

    /**
     * This device's own ID for the server licence (e.g. Android's ID), or null to let the server find one itself
     * (the Windows machine ID, `/etc/machine-id`, or a saved random ID). It is hashed before it is sent anywhere.
     */
    fun machineFingerprint(): String? = null

    /** Current ntfy settings, read on every send so a change needs no restart; null where the host has none. */
    fun ntfy(): NtfySettings? = null
}

object ServerControlCenter {
    @Volatile
    var host: ServerHostControl? = null
}

/** PBKDF2 hashes for the server password; the same code runs on Android and on a desktop JVM. */
object ServerPassword {
    private const val ITERATIONS = 120_000
    const val MIN_LENGTH = 6

    fun hash(password: String): String {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val b64 = Base64.getEncoder()
        return "pbkdf2:$ITERATIONS:${b64.encodeToString(salt)}:${b64.encodeToString(derive(password, salt, ITERATIONS))}"
    }

    fun verify(password: String, stored: String?): Boolean {
        val parts = stored?.split(':') ?: return false
        if (parts.size != 4 || parts[0] != "pbkdf2") return false
        val iterations = parts[1].toIntOrNull() ?: return false
        val b64 = Base64.getDecoder()
        val salt = runCatching { b64.decode(parts[2]) }.getOrNull() ?: return false
        val expected = runCatching { b64.decode(parts[3]) }.getOrNull() ?: return false
        return MessageDigest.isEqual(derive(password, salt, iterations), expected)
    }

    /** Null when acceptable, otherwise the Arabic reason. */
    fun problem(password: String): String? = when {
        password.length < MIN_LENGTH -> "كلمة السر قصيرة: $MIN_LENGTH أحرف على الأقل."
        password.isBlank() -> "كلمة السر فارغة."
        else -> null
    }

    private fun derive(password: String, salt: ByteArray, iterations: Int): ByteArray {
        val spec = PBEKeySpec(password.toCharArray(), salt, iterations, 256)
        return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA1").generateSecret(spec).encoded
    }
}
