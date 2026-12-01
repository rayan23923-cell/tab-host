pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.9.1" apply false
    // 2.4.20, matching clinic-host/clinic-system: the bundled server (see :clinic_host below) is
    // compiled with Kotlin 2.4 and pulls in a 2.4 kotlin-stdlib, which an older Kotlin compiler
    // can't read ("compiled with an incompatible version of Kotlin"). Flutter plugins whose
    // Groovy build.gradle still use the deprecated `kotlinOptions {}` keep working — that block
    // is only a compile error in Kotlin-DSL (.kts) scripts like this app's own.
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
    // Needed by :clinic_host, whose server dashboard UI is Jetpack Compose.
    id("org.jetbrains.kotlin.plugin.compose") version "2.4.20" apply false
    id("com.google.gms.google-services") version "4.4.2" apply false
}

include(":app")

// The clinic server (clinic-host) bundled into this same APK, so a clinic installs one file and
// gets both apps: this Flutter app plus a separate "Clinic Host" launcher icon for the server.
// :clinic_host is clinic-host's library module, compiled from source; it in turn depends on
// clinic-system's server code, which needs clinic-system included as a composite build here too
// (same mechanism clinic-host's own settings.gradle.kts uses — see its comment).
includeBuild("../../clinic-system")
include(":clinic_host")
project(":clinic_host").projectDir = file("../../clinic-host/host")
