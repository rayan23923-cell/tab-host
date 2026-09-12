plugins {
    kotlin("jvm")
}

dependencies {
    implementation(project(":core"))
    implementation(project(":database"))

    implementation("org.jetbrains.exposed:exposed-core:1.5.0")
    implementation("org.jetbrains.exposed:exposed-jdbc:1.5.0")
    implementation("org.slf4j:slf4j-api:2.0.19")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")

    testImplementation(kotlin("test"))
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
    testImplementation("org.xerial:sqlite-jdbc:3.53.4.0")
    testImplementation("com.zaxxer:HikariCP:7.1.0")
    // Only for test wiring: the V4 migration seeds a permission row into tables :identity
    // creates (V2), so tests need both applied against the same throwaway database. Main
    // source never references :identity — module composition happens for real in :api.
    testImplementation(project(":identity"))
}

tasks.test {
    useJUnitPlatform()
}
