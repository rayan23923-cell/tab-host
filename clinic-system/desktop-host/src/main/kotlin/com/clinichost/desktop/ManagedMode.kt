package com.clinichost.desktop

import com.clinicsystem.api.ServerHandle
import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.push.NtfyPush
import java.io.File
import java.sql.DriverManager
import kotlin.concurrent.thread
import org.slf4j.LoggerFactory

/**
 * How the server runs under the Windows control panel (`clinic-host-windows/panel`,
 * `AzoClinicHost.exe`): no tray icon or dialogs of its own, and the panel talks to it through
 * small request files in the data folder, so it works from any process (the panel window, the
 * panel's `--stop` command line, the CI smoke test) without opening another port.
 *
 * - `stop.request`: stop cleanly (SQLite checkpoints its -wal file on a clean close) and exit.
 * - `backup.request`: its text is a file path; a consistent copy of the database is written
 *   there with `VACUUM INTO` (safe while the server keeps serving), then `backup.result` gets
 *   `ok` or `error: <reason>`.
 * - `ntfy-test.request`: sends a test notification with the saved ntfy settings, then
 *   `ntfy-test.result` gets `ok` or `error: <reason>`.
 */
object ManagedMode {
    private val logger by lazy { LoggerFactory.getLogger("ClinicHostManaged") }

    fun run(baseDir: File, database: File, handle: ServerHandle, stopExtras: () -> Unit) {
        val stopFile = File(baseDir, "stop.request")
        val backupFile = File(baseDir, "backup.request")
        val resultFile = File(baseDir, "backup.result")
        val ntfyFile = File(baseDir, "ntfy-test.request")
        val ntfyResult = File(baseDir, "ntfy-test.result")
        stopFile.delete()
        logger.info("Running under the Windows control panel (data in {})", baseDir.absolutePath)

        while (true) {
            if (stopFile.exists()) {
                stopFile.delete()
                logger.info("Stop requested by the control panel")
                runCatching(stopExtras)
                runCatching { handle.stop() }.onFailure { logger.warn("Stop failed", it) }
                // Daemon threads (discovery, mDNS) must not keep the process alive.
                kotlin.system.exitProcess(0)
            }
            if (backupFile.exists()) {
                val target = runCatching { backupFile.readText(Charsets.UTF_8).trim() }.getOrDefault("")
                backupFile.delete()
                val result = runCatching { backup(database, File(target)) }
                resultFile.writeText(
                    result.fold({ "ok" }, { "error: ${it.message ?: it.javaClass.simpleName}" }),
                    Charsets.UTF_8,
                )
                result.onFailure { logger.warn("Backup to {} failed", target, it) }
            }
            if (ntfyFile.exists()) {
                ntfyFile.delete()
                // On its own thread: a slow network must not hold up a stop or backup request.
                thread(isDaemon = true, name = "ntfy-test") {
                    val result = runCatching { NtfyPush.sendTest(checkNotNull(ServerControlCenter.host?.ntfy()) { "ntfy غير متاح" }) }
                    ntfyResult.writeText(result.fold({ "ok" }, { "error: ${it.message ?: it.javaClass.simpleName}" }), Charsets.UTF_8)
                    result.onFailure { logger.warn("ntfy test failed: {}", it.message) }
                }
            }
            Thread.sleep(500)
        }
    }

    private fun backup(database: File, target: File) {
        require(target.path.isNotBlank()) { "no target path" }
        target.parentFile?.mkdirs()
        target.delete()
        Class.forName("org.sqlite.JDBC")
        DriverManager.getConnection("jdbc:sqlite:${database.absolutePath}").use { c ->
            c.prepareStatement("VACUUM INTO ?").use { st ->
                st.setString(1, target.absolutePath)
                st.execute()
            }
        }
        logger.info("Database copied to {}", target.absolutePath)
    }
}
