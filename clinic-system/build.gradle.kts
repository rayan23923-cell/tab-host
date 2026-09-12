plugins {
    kotlin("jvm") version "2.4.20" apply false
    kotlin("plugin.serialization") version "2.4.20" apply false
}

// Lets `clinic-host` (a separate Android Gradle build) consume `:api` and its dependencies
// as a source dependency via `includeBuild("../clinic-system")` + automatic composite-build
// substitution, instead of publishing to a repository.
allprojects {
    group = "com.clinicsystem"
    version = "1.0.0"
}

tasks.register("clean", Delete::class) {
    delete(rootProject.layout.buildDirectory)
}
