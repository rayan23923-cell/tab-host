plugins {
    id("com.android.application")
}

// The standalone "Clinic Host" APK: just a shell around the :host library, which holds all of
// the server's code, UI and resources (see host/build.gradle.kts for why it's split this way —
// the same library is also bundled into clinic-app). applicationId stays com.clinichost.app so
// tablets that already run this app update in place and keep their clinic database.
android {
    namespace = "com.clinichost.app.standalone"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.clinichost.app"
        minSdk = 26
        targetSdk = 34
        // CI passes the server's own version (app version + build number, the same as the Windows
        // server's) and a growing code, so ServerUpdater can tell a newer build apart.
        versionCode = (findProperty("hostVersionCode") as String?)?.toInt() ?: 1
        versionName = (findProperty("hostVersionName") as String?) ?: "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // logback-classic/logback-core (pulled in transitively from clinic-system's :api, a desktop
    // JVM logging backend) both ship META-INF/INDEX.LIST, which collides when merged into an APK.
    // httpclient5/httpcore5/httpcore5-h2 (pulled in transitively by :ai's Anthropic SDK) likewise
    // all ship META-INF/DEPENDENCIES — same class of collision, same fix: drop it from the APK,
    // it's just dependency-attribution text, not anything the app reads at runtime.
    // Release builds come from CI (clinic-host-windows.yml) and are signed there with the clinic key.
    lint {
        checkReleaseBuilds = false
    }

    packaging {
        resources.excludes.add("META-INF/INDEX.LIST")
        resources.excludes.add("META-INF/DEPENDENCIES")
    }
}

dependencies {
    implementation(project(":host"))
}
