plugins {
    id("com.android.application")
    kotlin("android")
    kotlin("plugin.compose")
}

android {
    namespace = "com.clinichost.app"
    // SoftApConfiguration.Builder (used by HotspotManager for custom hotspot SSID/password on
    // API 30+) is missing from this SDK's android-34/33/31/30 stub jars — only android-36's
    // stub actually declares it here. targetSdk stays at 34; this only changes which stub the
    // compiler resolves symbols against.
    compileSdk = 36

    defaultConfig {
        applicationId = "com.clinichost.app"
        minSdk = 26
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    buildFeatures {
        compose = true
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
    packaging {
        resources.excludes.add("META-INF/INDEX.LIST")
        resources.excludes.add("META-INF/DEPENDENCIES")
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    // clinic-system's server code, compiled from source via the composite build declared in
    // settings.gradle.kts — startServer(config)/ServerHandle from :api, transitively pulling
    // in :core, :database, :identity, :patients, :prescriptions and Ktor/Exposed/Hikari.
    implementation("com.clinicsystem:api:1.0.0")
    // :api depends on :core via `implementation`, so it isn't exposed transitively — this app
    // calls AppConfig.load(...) directly (see ClinicHostForegroundService), so it needs :core
    // on its own compile classpath too.
    implementation("com.clinicsystem:core:1.0.0")
    // Same story for :database — AndroidSqliteConnection implements its RealCloseable so
    // SingleConnectionDataSource can tell a real shutdown apart from Exposed's per-transaction
    // close() (see RealCloseable's doc comment).
    implementation("com.clinicsystem:database:1.0.0")

    // clinic-system's :database module hardcodes org.xerial:sqlite-jdbc's driver class name as
    // AppConfig's default, but that driver's native binaries target desktop OSes and do not
    // load on Android's ART runtime. This app's own com.clinichost.app.jdbc.AndroidSqliteDriver
    // (see that package) bridges Exposed/HikariCP to Android's native SQLite instead —
    // ClinicHostForegroundService overrides JDBC_DRIVER_CLASS_NAME to point at it (see
    // AppConfig.jdbcDriverClassName). SQLDroid was tried first here but its connect() hung
    // indefinitely on a real device — confirmed by testing, not assumed — so it was replaced
    // rather than debugged further; see AndroidSqliteDriver's doc comment for the full story.

    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.activity:activity-compose:1.9.1")
    implementation("androidx.security:security-crypto:1.1.0-alpha06")
    implementation(platform("androidx.compose:compose-bom:2024.06.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.material3:material3")

    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")

    // Renders the "scan to connect" QR code on the status screen — just the encoder (no camera/
    // scanning UI needed here, that lives in clinic-app).
    implementation("com.google.zxing:core:3.5.3")

    // Schedules the periodic automatic backup (see BackupWorker) — survives reboots and respects
    // Doze/battery constraints better than a hand-rolled AlarmManager + coroutine loop would.
    implementation("androidx.work:work-runtime-ktx:2.9.1")

    // SSH client for the optional outgoing tunnel that makes the clinic API reachable from the internet
    // through the cloud server (see PublicTunnel / JschTunnelConnector). Pure Java, no native code.
    implementation("com.github.mwiede:jsch:0.2.20")

    testImplementation("junit:junit:4.13.2")
    testImplementation(kotlin("test"))
    // Android's org.json is only a stub in plain JVM unit tests.
    testImplementation("org.json:json:20240303")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
}
