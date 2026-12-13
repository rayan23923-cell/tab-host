package com.clinicsystem.api.license

import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.TimeUnit

/**
 * The machine ID the licensing portal binds a code to: `XXXX-XXXX-XXXX-XXXX` (hex), the same shape the portal's
 * other products send. It is a hash of the device's own ID, so the real ID never leaves the device.
 */
object MachineId {
    private const val PREFIX = "clinichost|"

    fun fromFingerprint(fingerprint: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest((PREFIX + fingerprint.trim().lowercase()).toByteArray())
        val hex = digest.joinToString("") { "%02X".format(it) }.substring(0, 16)
        return hex.chunked(4).joinToString("-")
    }

    /**
     * The device's own ID: what the host program gives ([hostFingerprint], e.g. Android's ID), else the Windows
     * MachineGuid, else `/etc/machine-id`, else a random ID kept in [fallbackFile].
     */
    fun deviceFingerprint(hostFingerprint: String?, fallbackFile: File): String {
        hostFingerprint?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
        windowsMachineGuid()?.let { return it }
        for (path in listOf("/etc/machine-id", "/var/lib/dbus/machine-id")) {
            runCatching { File(path).readText().trim() }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { return it }
        }
        return runCatching {
            if (fallbackFile.exists()) fallbackFile.readText().trim().takeIf { it.isNotEmpty() } else null
        }.getOrNull() ?: UUID.randomUUID().toString().also { id ->
            runCatching { fallbackFile.parentFile?.mkdirs(); fallbackFile.writeText(id) }
        }
    }

    private fun windowsMachineGuid(): String? {
        if (!System.getProperty("os.name").orEmpty().lowercase().contains("windows")) return null
        return runCatching {
            val process = ProcessBuilder("reg", "query", "HKLM\\SOFTWARE\\Microsoft\\Cryptography", "/v", "MachineGuid")
                .redirectErrorStream(true).start()
            val out = process.inputStream.bufferedReader().readText()
            process.waitFor(5, TimeUnit.SECONDS)
            Regex("MachineGuid\\s+REG_SZ\\s+([0-9A-Fa-f-]+)").find(out)?.groupValues?.get(1)
        }.getOrNull()
    }
}
