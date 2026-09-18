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
        val info = ProcessHandle.current().info()
        val command = info.command().orElse(null) ?: return
        val args = info.arguments().orElse(emptyArray())
        val quotedArgs = args.joinToString(" ") { "\"$it\"" }
        launcher.parentFile?.mkdirs()
        launcher.writeText("@echo off\r\nstart \"\" \"$command\" $quotedArgs\r\n")
    }
}
