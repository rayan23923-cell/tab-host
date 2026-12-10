import org.gradle.internal.os.OperatingSystem
import org.gradle.jvm.application.tasks.CreateStartScripts

plugins {
    kotlin("jvm")
    application
}

application {
    mainClass.set("com.clinichost.desktop.MainKt")
}

dependencies {
    // :core and :api are declared `implementation` by every module here (see their own
    // build.gradle.kts), so neither is exposed transitively — clinic-host's Android app depends
    // on both explicitly for the same reason; this module mirrors that.
    implementation(project(":api"))
    implementation(project(":core"))
    implementation("org.slf4j:slf4j-api:2.0.19")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    // Pure-Java mDNS responder — advertises this machine as clinic-host.local (see
    // MdnsAdvertiser). No native Bonjour/Avahi binding needed.
    implementation("org.jmdns:jmdns:3.5.9")
    // Prints the browser's A4/A5 prescriptions (PDF) on the printers installed in Windows.
    implementation("org.apache.pdfbox:pdfbox:3.0.8")
    runtimeOnly("ch.qos.logback:logback-classic:1.6.3")

    testImplementation(kotlin("test"))
}

tasks.test {
    useJUnitPlatform()
}

/**
 * The `application` plugin's generated `bin/desktop-host.bat` (used by `installDist`/`distZip`,
 * and so also by whatever `.bat` `StartupManager` copies into the Windows Startup folder — see
 * its own doc comment, which re-invokes whatever command actually launched the current process)
 * has two separate things that would otherwise leave a visible console/CMD window open for as
 * long as the tray app runs:
 *
 * 1. It launches via `java.exe`, a console-subsystem executable. `javaw.exe` is the exact same
 *    JVM built as a Windows GUI-subsystem executable instead — ships alongside `java.exe` in
 *    every JDK/JRE — so it opens no console of its own.
 * 2. Even with that fix, the generated script still runs `"%JAVA_EXE%" ...` as a *foreground*
 *    child of the cmd.exe that Explorer creates when the `.bat` itself is double-clicked or
 *    auto-started — cmd.exe blocks on it and keeps its own (empty but visible) window open for
 *    as long as the server runs. Wrapping that one line in `start ""` detaches it, so cmd.exe
 *    returns and closes immediately after launch instead.
 *
 * Trade-off from (2): the script's own %ERRORLEVEL%-based error branch below can no longer see a
 * runtime failure in the now-detached process — acceptable here since Main.kt already shows a
 * proper error dialog on server-start failure (see its own try/catch), which is strictly better
 * UX than a console message nobody would see anyway once the console is hidden.
 *
 * Unix's plain shell script has no console-window concept, so it's left untouched. The
 * `jpackageWindows` MSI below needs no equivalent fix: `jpackage` already defaults to a
 * console-less GUI launcher unless `--win-console` is explicitly passed, which it isn't.
 */
tasks.named<CreateStartScripts>("startScripts") {
    doLast {
        val bat = windowsScript
        val patched = bat.readText()
            .replace("java.exe", "javaw.exe")
            .replace("\"%JAVA_EXE%\" %DEFAULT_JVM_OPTS%", "start \"\" \"%JAVA_EXE%\" %DEFAULT_JVM_OPTS%")
        bat.writeText(patched)
    }
}

/**
 * Produces a native Windows installer (bundled JRE, no separate Java install needed) from the
 * `installDist` output using the JDK's own `jpackage` tool (bundled since JDK 14, no extra
 * Gradle plugin required). This MUST be run on an actual Windows machine with the WiX Toolset
 * installed (jpackage's `--type msi` dependency) — jpackage always targets the OS it runs on,
 * there is no cross-compiling a Windows installer from Linux/macOS. On any other OS this task is
 * registered but refuses to run (see `onlyIf` below); use `installDist`/`distZip` there instead
 * for a plain runnable folder.
 */
tasks.register<Exec>("jpackageWindows") {
    dependsOn("installDist")
    onlyIf { OperatingSystem.current().isWindows }

    val installDir = layout.buildDirectory.dir("install/desktop-host").get().asFile
    val outputDir = layout.buildDirectory.dir("jpackage").get().asFile
    val javaHome = System.getProperty("java.home")
    // Resolved lazily in doFirst (after installDist has actually run) rather than hardcoded,
    // since the jar's filename includes the project version (see the root build.gradle.kts).
    val mainJarName = tasks.named<Jar>("jar").flatMap { it.archiveFileName }

    doFirst {
        outputDir.mkdirs()
        commandLine(
            "$javaHome/bin/jpackage",
            "--type", "msi",
            "--name", "Clinic Host",
            "--app-version", project.version.toString().ifBlank { "1.0.0" },
            "--vendor", "Clinic System",
            "--input", File(installDir, "lib").absolutePath,
            "--main-jar", mainJarName.get(),
            "--main-class", "com.clinichost.desktop.MainKt",
            "--dest", outputDir.absolutePath,
            "--win-menu",
            "--win-shortcut",
            "--description", "Runs the clinic-system server for this LAN — other devices connect to it over Wi-Fi.",
        )
    }
}
