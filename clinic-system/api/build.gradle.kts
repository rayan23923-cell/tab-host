plugins {
    kotlin("jvm")
    kotlin("plugin.serialization")
    application
}

application {
    mainClass.set("com.clinicsystem.api.ApplicationKt")
}

dependencies {
    implementation(project(":core"))
    implementation(project(":database"))
    implementation(project(":identity"))
    implementation(project(":patients"))
    implementation(project(":prescriptions"))
    implementation(project(":finance"))
    implementation(project(":queue"))
    implementation(project(":laboratory"))
    implementation(project(":xray"))
    implementation(project(":pharmacy"))
    implementation(project(":conditions"))
    implementation(project(":notes"))
    implementation(project(":cosmetic"))
    implementation(project(":appointments"))
    implementation(project(":messaging"))
    implementation(project(":ai"))
    // The composition root (Application.kt) wires Exposed's Database handle into identity's
    // repositories directly, so it needs the type on its own compile classpath too.
    implementation("org.jetbrains.exposed:exposed-jdbc:1.5.0")

    val ktorVersion = "3.5.2"
    implementation("io.ktor:ktor-server-core:$ktorVersion")
    implementation("io.ktor:ktor-server-cio:$ktorVersion")
    implementation("io.ktor:ktor-server-content-negotiation:$ktorVersion")
    implementation("io.ktor:ktor-serialization-kotlinx-json:$ktorVersion")
    implementation("io.ktor:ktor-server-call-logging:$ktorVersion")
    implementation("io.ktor:ktor-server-status-pages:$ktorVersion")
    implementation("io.ktor:ktor-server-rate-limit:$ktorVersion")
    // Real-time push to connected clients (see api/realtime/RealtimeHub.kt) — the LAN this server
    // runs on has no guaranteed internet access, so FCM/APNs-style push is off the table; a plain
    // WebSocket the client keeps open while the app is running is the local equivalent.
    implementation("io.ktor:ktor-server-websockets:$ktorVersion")

    // Announces the server's `<name>.local` on the clinic network for offline HTTPS (https/OfflineHttps.kt).
    // Pure Java, so it also runs inside the Android server app.
    implementation("org.jmdns:jmdns:3.6.1")

    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")

    runtimeOnly("ch.qos.logback:logback-classic:1.6.3")

    testImplementation(kotlin("test"))
    testImplementation("io.ktor:ktor-server-test-host:$ktorVersion")
    testImplementation("io.ktor:ktor-client-websockets:$ktorVersion")
}

tasks.test {
    useJUnitPlatform()
}
