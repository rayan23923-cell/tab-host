import org.gradle.internal.os.OperatingSystem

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
    runtimeOnly("ch.qos.logback:logback-classic:1.6.3")

    testImplementation(kotlin("test"))
}

tasks.test {
    useJUnitPlatform()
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
