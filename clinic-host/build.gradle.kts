plugins {
    id("com.android.application") version "8.3.2" apply false
    kotlin("android") version "1.9.24" apply false
    kotlin("plugin.compose") version "1.9.24" apply false
}

tasks.register("clean", Delete::class) {
    delete(rootProject.layout.buildDirectory)
}
