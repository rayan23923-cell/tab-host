package com.clinichost.desktop

import java.io.File
import java.io.IOException
import java.net.URI
import java.util.concurrent.TimeUnit
import org.slf4j.LoggerFactory

/**
 * Downloads and silently installs Tailscale's current stable Windows MSI, then — if an auth key
 * is given — runs `tailscale up --authkey=...` so the clinic station connects unattended, with
 * no one having to visit tailscale.com or sign in by hand. This is deliberately never called
 * automatically/silently on its own: see `Main.kt`'s first-run offer dialog and its
 * "Install & Configure Tailscale..." tray action, both of which require an explicit yes from
 * whoever is at the machine first — installing third-party software isn't something to do
 * without asking, and Windows will show its own UAC elevation prompt for the `msiexec` step
 * regardless of anything this code does.
 *
 * The auth key itself is never something this app can generate — it comes from the clinic's own
 * Tailscale admin console (see [DesktopSettingsStore.tailscaleAuthKey]'s doc comment) and is
 * entirely optional: without one, this still installs Tailscale, just leaves the actual sign-in
 * for later (via Tailscale's own tray icon).
 *
 * IMPORTANT — could not be tested end to end: this sandbox's network egress blocks
 * pkgs.tailscale.com/tailscale.com entirely (confirmed directly, not assumed), and `msiexec` is
 * Windows-only regardless. Every piece here (the JSON version lookup, the download, the MSI
 * property names, `tailscale up`'s flags) is based on Tailscale's own published Windows MSI
 * deployment docs, not on a real run. Verify on a real Windows machine with real internet access
 * before relying on this for a clinic rollout.
 */
object TailscaleInstaller {
    private val logger = LoggerFactory.getLogger(TailscaleInstaller::class.java)
    private val msiUrlPattern = Regex("""https://pkgs\.tailscale\.com/stable/tailscale-setup-[\w.\-]+-amd64\.msi""")

    sealed class Result {
        data class Success(val message: String) : Result()
        data class Failed(val reason: String) : Result()
    }

    /**
     * Runs entirely synchronously and can take minutes (download, MSI install, waiting on a UAC
     * prompt) — always call this from a background thread, never the UI thread.
     *
     * Without [authKey], this only gets as far as installing Tailscale — `tailscale up` with no
     * key needs an interactive browser sign-in, which isn't something to attempt from a
     * subprocess with no visible way to show the person the login URL it would print. Instead
     * this launches Tailscale's own GUI so they can sign in exactly as they would on a fresh
     * manual install.
     */
    fun installAndConfigure(authKey: String?, hostname: String?): Result {
        if (!System.getProperty("os.name").orEmpty().contains("Windows", ignoreCase = true)) {
            return Result.Failed("Automatic installation is only implemented for Windows (msiexec)")
        }

        if (!TailscaleManager.currentStatus().installed) {
            val installFailure = downloadAndInstallMsi()
            if (installFailure != null) return installFailure
        }

        if (!authKey.isNullOrBlank()) {
            if (!connectWithAuthKey(authKey, hostname)) {
                return Result.Failed("Tailscale was installed, but 'tailscale up' with the saved auth key did not succeed")
            }
            return Result.Success("Tailscale is installed and connected.")
        }

        if (!TailscaleManager.currentStatus().connected) {
            launchTailscaleGui()
            return Result.Success("Tailscale is installed. Sign in from its icon in the Windows system tray to finish connecting.")
        }
        return Result.Success("Tailscale is installed and connected.")
    }

    /** Returns null on success, a [Result.Failed] describing what went wrong otherwise. */
    private fun downloadAndInstallMsi(): Result.Failed? {
        val msiUrl = try {
            resolveLatestMsiUrl()
        } catch (e: IOException) {
            logger.warn("Could not reach pkgs.tailscale.com to look up the current installer", e)
            return Result.Failed("Could not reach tailscale.com to find the current installer (check the internet connection)")
        } ?: return Result.Failed("tailscale.com's package page didn't contain a Windows installer link")

        val msiFile = File.createTempFile("tailscale-setup-", ".msi")
        try {
            downloadFile(msiUrl, msiFile)
            if (!runMsiInstall(msiFile)) {
                return Result.Failed("The Tailscale installer ran but did not finish successfully (see its own log under %TEMP%)")
            }
        } catch (e: IOException) {
            return Result.Failed("Could not download the Tailscale installer: ${e.message}")
        } finally {
            msiFile.delete()
        }
        return null
    }

    /**
     * Tailscale doesn't publish a fixed "latest.msi" filename (the version number is embedded in
     * it), so the current one has to be looked up first — `?mode=json` is the same endpoint
     * Tailscale's own install scripts use for this. Scanning the response text for a URL
     * matching the expected filename pattern (rather than parsing it as structured JSON with an
     * assumed schema) is deliberately tolerant of exactly which JSON shape that endpoint returns,
     * at the cost of being a bit fuzzy — acceptable here since a failed match just means "try
     * again later" (see the null-safe caller), not a wrong download.
     */
    private fun resolveLatestMsiUrl(): String? {
        val text = URI("https://pkgs.tailscale.com/stable/?mode=json&os=windows").toURL().openStream()
            .bufferedReader().use { it.readText() }
        return msiUrlPattern.find(text)?.value
    }

    private fun downloadFile(url: String, dest: File) {
        URI(url).toURL().openStream().use { input ->
            dest.outputStream().use { output -> input.copyTo(output) }
        }
    }

    /**
     * `/quiet` for no UI beyond Windows' own UAC elevation prompt. The `TS_*` properties are
     * Tailscale's own documented MSI install-time settings (stored under
     * `HKLM\SOFTWARE\Policies\Tailscale`, not just used once): `TS_NOLAUNCH` skips auto-launching
     * the GUI right after install (this app doesn't need it open), and `TS_UNATTENDEDMODE=always`
     * lets the tailscaled service keep running without a signed-in Windows user — exactly what a
     * clinic station needs, since it's meant to run unattended.
     */
    private fun runMsiInstall(msiFile: File): Boolean {
        val process = ProcessBuilder(
            "msiexec", "/i", msiFile.absolutePath, "/quiet", "/norestart",
            "TS_NOLAUNCH=1", "TS_UNATTENDEDMODE=always",
        ).redirectErrorStream(true).start()
        // Generous: covers the MSI's own work plus however long the person takes to click the
        // UAC prompt msiexec triggers, which this code has no way to detect or wait on directly.
        val finished = process.waitFor(10, TimeUnit.MINUTES)
        if (!finished) {
            process.destroyForcibly()
            return false
        }
        return process.exitValue() == 0
    }

    /** Best-effort: starts Tailscale's own Windows tray app so the person can sign in through
     * its normal onboarding UI, same as a fresh manual install would show them. */
    private fun launchTailscaleGui() {
        val programFiles = System.getenv("ProgramFiles") ?: return
        try {
            ProcessBuilder("$programFiles\\Tailscale\\tailscale-ipn.exe").start()
        } catch (e: IOException) {
            logger.debug("Could not launch the Tailscale GUI: {}", e.message)
        }
    }

    private fun connectWithAuthKey(authKey: String, hostname: String?): Boolean {
        for (command in TailscaleManager.candidateCommands()) {
            try {
                val args = mutableListOf(command, "up", "--authkey=$authKey")
                hostname?.let { args.add("--hostname=$it") }
                val process = ProcessBuilder(args).redirectErrorStream(true).start()
                val finished = process.waitFor(1, TimeUnit.MINUTES)
                if (!finished) {
                    process.destroyForcibly()
                    return false
                }
                return process.exitValue() == 0
            } catch (e: IOException) {
                logger.debug("Tailscale CLI not found via '{}': {}", command, e.message)
            } catch (e: InterruptedException) {
                Thread.currentThread().interrupt()
                return false
            }
        }
        return false
    }
}
