plugins {
    id("com.android.application")
    kotlin("android")
    kotlin("plugin.compose")
}

android {
    namespace = "com.clinichost.app"
    compileSdk = 34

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

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    // clinic-system's server code, compiled from source via the composite build declared in
    // settings.gradle.kts — startServer(config)/ServerHandle from :api, transitively pulling
    // in :core, :database, :identity, :patients, :prescriptions and Ktor/Exposed/Hikari.
    implementation("com.clinicsystem:api:1.0.0")

    // clinic-system's :database module hardcodes org.xerial:sqlite-jdbc's driver class name as
    // AppConfig's default, but that driver's native binaries target desktop OSes and do not
    // load on Android's ART runtime. SQLDroid wraps Android's built-in native SQLite behind the
    // same java.sql.Driver interface, so ClinicHostForegroundService overrides
    // JDBC_DRIVER_CLASS_NAME to point at it instead (see AppConfig.jdbcDriverClassName).
    //
    // UNVERIFIED: there is no Android SDK/emulator in the environment that wrote this project,
    // so this pairing (Exposed's JDBC access patterns + HikariCP's single-connection pool +
    // SQLDroid) has not been run once. Validate this on a real device before relying on it; if
    // SQLDroid doesn't work out, the fallback is a small Room/androidx.sqlite-backed
    // `PatientRepository`/`PrescriptionRepository`... implementation swapped in per-module, or
    // driving clinic-system as a plain JVM child process via Termux-style packaging instead of
    // in-process.
    implementation("org.sqldroid:sqldroid:1.0.3")

    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.activity:activity-compose:1.9.1")
    implementation("androidx.security:security-crypto:1.1.0-alpha06")
    implementation(platform("androidx.compose:compose-bom:2024.06.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.material3:material3")

    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
}
