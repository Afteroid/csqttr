// SPDX-FileCopyrightText: 2026 amurcanov
// SPDX-License-Identifier: LicenseRef-CSQTT-CUSTOM-1.0

pluginManagement {
    resolutionStrategy {
        eachPlugin {
            if (requested.id.id == "org.jetbrains.kotlin.plugin.compose" && requested.version != null) {
                useModule("org.jetbrains.kotlin:compose-compiler-gradle-plugin:${requested.version}")
            }
        }
    }
    repositories {
        mavenCentral()
        google()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        if (providers.gradleProperty("csqtt.flutterPreview").orNull == "true") {
            maven { url = uri("flutter_ui/build/host/outputs/repo") }
            maven { url = uri("https://storage.googleapis.com/download.flutter.io") }
        }
        mavenCentral()
    }
}
rootProject.name = "CSQTT"
include(":app")
