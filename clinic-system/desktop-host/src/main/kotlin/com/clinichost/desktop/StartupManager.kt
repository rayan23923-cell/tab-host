package com.clinichost.desktop

import java.io.File

/**
 * Registers/unregisters this app to launch automatically when the current Windows user logs in,
 * by dropping (or removing) a `.bat` launcher in the per-user Startup folder — the standard,
 * no-admin-rights way to do this on Windows, and far simpler than a real Windows Service (which
 * needs SYSTEM-level installation and a wrapper such as WinSW). A no-op on any other OS.
 *
 * The launcher re-invokes whatever command actually started this process (via
 * [ProcessHandle.current]), so it works the same whether this is running from the
 * `installDist`/`distZip` folder's generated `.bat` or from a `jpackage`-produced native exe —
 * no assumption is made about jar names or install paths. It's also already wrapped in
 * `start ""` below, so it launches detached; combined with `build.gradle.kts` patching that
 * generated `.bat` to run via `javaw.exe` instead of `java.exe`, the whole chain — this launcher
 * included — opens no visible console window at login.
 */
object StartupManager {
    private fun startupFolder(): File? {
        val appData = System.getenv("APPDATA") ?: return null
        return File(appData, "Microsoft\\Windows\\Start Menu\\Programs\\Startup")
    }

    private fun launcherFile(): File? = startupFolder()?.let { File(it, "ClinicHost.bat") }

    fun isSupported(): Boolean = startupFolder() != null

    fun isEnabled(): Boolean = launcherFile()?.exists() == true

    fun setEnabled(enabled: Boolean) {
        val launcher = launcherFile() ?: return
        if (!enabled) {
            launcher.delete()
            return
        }
        // ProcessHandle.current().info().arguments() looked like the more direct way to do this,
        // but on real Windows JVMs it comes back empty (the OS doesn't expose a live process's
        // argument vector the way it does on Linux/macOS) — confirmed by hand: it produced a
        // launcher that just ran bare `java.exe` with no classpath or main class, silently doing
        // nothing. `java.home`/`java.class.path` are ordinary JVM system properties, always
        // populated however this process was started (installDist's .bat or a jpackage exe), so
        // they don't have that gap.
        val javaBin = File(File(System.getProperty("java.home"), "bin"), "java.exe")
        val classpath = System.getProperty("java.class.path") ?: return
        launcher.parentFile?.mkdirs()
        launcher.writeText(
            "@echo off\r\nstart \"\" \"${javaBin.absolutePath}\" -cp \"$classpath\" com.clinichost.desktop.MainKt\r\n",
        )
    }
}
