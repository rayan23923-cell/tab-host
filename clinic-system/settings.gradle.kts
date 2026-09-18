pluginManagement {
    repositories {
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        mavenCentral()
    }
}

rootProject.name = "clinic-system-server"

include(":core")
include(":database")
include(":identity")
include(":patients")
include(":prescriptions")
include(":finance")
include(":queue")
include(":laboratory")
include(":xray")
include(":pharmacy")
include(":conditions")
include(":notes")
include(":cosmetic")
include(":appointments")
include(":messaging")
include(":ai")
include(":api")
include(":desktop-host")
