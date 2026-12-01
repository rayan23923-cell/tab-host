pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "clinic-host"

// `clinic-system` is a separate, independent Gradle build (own Kotlin/serialization plugin
// versions, own settings.gradle.kts) — included here as a *composite build* rather than a
// git submodule or a published artifact. `host/build.gradle.kts` depends on it as
// `implementation("com.clinicsystem:api:1.0.0")`; Gradle automatically substitutes that
// coordinate with `clinic-system`'s own `:api` project (see the `group`/`version` set on
// `allprojects` in clinic-system/build.gradle.kts) and compiles it from source, so this app
// always runs against exactly the same server code as `clinic-system`'s own tests exercise —
// no jar publishing step, no version-skew risk between the two.
includeBuild("../clinic-system")

include(":host")
include(":app")
