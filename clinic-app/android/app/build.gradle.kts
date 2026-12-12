import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// One fixed signing key for every build, wherever it's built. Android only installs an update
// over an existing app when both are signed with the same key; with a different key the old app
// must be uninstalled first, and uninstalling deletes the clinic's database. key.properties
// (not committed) names the keystore: storeFile, storePassword, keyAlias, keyPassword.
val signingProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

// The clinic-only edition (no bundled server, no "Clinic Host" icon) is the default. The server is
// its own app now (clinic-host/app, with its own releases and updates); "server" still builds the
// old edition with the server bundled, only for devices whose server hasn't moved to that app yet
// (see clinic-host's ServerMove). Set by the AZO_EDITION environment variable or -Pazo.edition=server.
val clinicOnly = ((findProperty("azo.edition") as String?) ?: System.getenv("AZO_EDITION") ?: "clinic") != "server"

android {
    namespace = "com.example.mikrotik_manager"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    // logback/httpclient5 jars pulled in by the bundled clinic server (:clinic_host) all ship
    // these two files, which collide when merged into one APK — same exclusion clinic-host's own
    // app uses. They're attribution/index text, not read at runtime.
    packaging {
        resources.excludes.add("META-INF/INDEX.LIST")
        resources.excludes.add("META-INF/DEPENDENCIES")
        // OSGi metadata that both jsch (pulled in by the bundled clinic server) and jspecify ship;
        // Android never reads it, and two copies otherwise fail mergeDebugJavaResource.
        resources.excludes.add("META-INF/versions/9/OSGI-INF/MANIFEST.MF")
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.mikrotik_manager"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // 26 (Android 8.0), not 24: the bundled clinic server (:clinic_host) and its Ktor/
        // Exposed stack need API 26. Android 7.x devices can no longer install this app.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (signingProps.getProperty("storeFile") != null) {
            create("clinic") {
                storeFile = rootProject.file(signingProps.getProperty("storeFile"))
                storePassword = signingProps.getProperty("storePassword")
                keyAlias = signingProps.getProperty("keyAlias")
                keyPassword = signingProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("clinic") ?: signingConfigs.getByName("debug")
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android.txt"), "proguard-rules.pro")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3")
    // FileProvider, to hand a downloaded update APK to the system installer.
    implementation("androidx.core:core-ktx:1.13.1")
    // The clinic server, bundled so one install provides both apps — see settings.gradle.kts.
    // The clinic-only edition, for every device except the one that runs the server, leaves it
    // out: build it with AZO_EDITION=clinic. Both editions share the package name and signing key,
    // so a device can move from one to the other by installing the other APK, keeping its data.
    if (!clinicOnly) implementation(project(":clinic_host"))
}

// `kotlinOptions {}` is a compile error in Kotlin 2.2+ build scripts — compilerOptions is its
// replacement. (Kotlin was raised to 2.4.20 for the bundled server; see settings.gradle.kts.)
kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}
