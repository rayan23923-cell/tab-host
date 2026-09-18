package com.clinichost.desktop

import java.awt.Desktop
import java.io.IOException
import java.net.URI
import java.util.concurrent.TimeUnit
import org.slf4j.LoggerFactory

/**
 * Reads this machine's Tailscale status by shelling out to Tailscale's own CLI — a proper,
 * first-class Windows client ships one (`tailscale.exe`, usually already on `PATH`; falls back
 * to its well-known install location under `%ProgramFiles%` otherwise), so there's no need for
 * anything like clinic-host's Android `TailscaleReconnectAccessibilityService`, which only
 * exists because Android has no cross-app API to query or drive another app's VPN state at all.
 * `tailscale ip -4` alone answers both "is it installed" (the command either resolves or it
 * doesn't) and "is it connected" (prints an address only while connected) in one call.
 */
object TailscaleManager {
    private val logger = LoggerFactory.getLogger(TailscaleManager::class.java)
    private val ipv4Pattern = Regex("""^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$""")

    data class Status(val installed: Boolean, val tailscaleIp: String?) {
        val connected: Boolean get() = tailscaleIp != null
    }

    /** Not private: [TailscaleInstaller] reuses this exact resolution to invoke `tailscale up`
     * after installing, so both classes agree on how the CLI is found. */
    internal fun candidateCommands(): List<String> {
        val programFiles = System.getenv("ProgramFiles")
        return listOfNotNull(
            "tailscale", // resolved via PATH if present — true on Linux/macOS too, not just Windows
            programFiles?.let { "$it\\Tailscale\\tailscale.exe" },
        )
    }

    /** Best-effort, synchronous, with a short timeout — call this off the UI/main thread's
     * critical path if it's ever called more than once per run (currently it's a one-time
     * snapshot taken while building the tray menu / headless status line, same as the LAN
     * address and mDNS hostname next to it). */
    fun currentStatus(): Status {
        for (command in candidateCommands()) {
            try {
                val process = ProcessBuilder(command, "ip", "-4").redirectErrorStream(true).start()
                val finished = process.waitFor(3, TimeUnit.SECONDS)
                if (!finished) {
                    process.destroyForcibly()
                    continue
                }
                val output = process.inputStream.bufferedReader().readText().trim().lineSequence().firstOrNull() ?: ""
                if (process.exitValue() == 0 && ipv4Pattern.matches(output)) {
                    return Status(installed = true, tailscaleIp = output)
                }
                // The command ran (so Tailscale is installed) but returned no usable address —
                // logged out, tunnel down, or awaiting approval. Not a "try the next candidate"
                // case: this candidate IS the real Tailscale install, it's just disconnected.
                return Status(installed = true, tailscaleIp = null)
            } catch (e: IOException) {
                // This candidate doesn't exist on this machine — try the next one.
                logger.debug("Tailscale CLI not found via '{}': {}", command, e.message)
            } catch (e: InterruptedException) {
                Thread.currentThread().interrupt()
                return Status(installed = false, tailscaleIp = null)
            }
        }
        return Status(installed = false, tailscaleIp = null)
    }

    fun openDownloadPage() {
        try {
            Desktop.getDesktop().browse(URI("https://tailscale.com/download/windows"))
        } catch (e: Exception) {
            logger.debug("Could not open the Tailscale download page: {}", e.message)
        }
    }
}
