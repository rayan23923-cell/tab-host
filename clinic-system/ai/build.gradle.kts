plugins {
    kotlin("jvm")
}

dependencies {
    implementation(project(":core"))

    implementation("org.slf4j:slf4j-api:2.0.19")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")

    testImplementation(kotlin("test"))
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
}

tasks.test {
    useJUnitPlatform()
}
