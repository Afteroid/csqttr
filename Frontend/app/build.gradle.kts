import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.isFile) {
    localPropertiesFile.inputStream().use { input -> localProperties.load(input) }
}

fun releaseSigningValue(name: String): String? =
    providers.gradleProperty(name).orNull
        ?: providers.environmentVariable(name).orNull
        ?: localProperties.getProperty(name)

fun requiredReleaseSigningValue(name: String): String? =
    releaseSigningValue(name)?.takeIf { it.isNotBlank() }

val releaseKeystorePath = requiredReleaseSigningValue("KEYSTORE_FILE")?.trim()
val releaseKeystoreFile = releaseKeystorePath?.let { path ->
    if (path.startsWith("../") || path.startsWith("..\\")) {
        rootProject.file(path.substring(3))
    } else {
        rootProject.file(path)
    }
}
val releaseStorePassword = requiredReleaseSigningValue("KEYSTORE_PASSWORD")
val releaseKeyAlias = requiredReleaseSigningValue("KEY_ALIAS")
val releaseKeyPassword = requiredReleaseSigningValue("KEY_PASSWORD")
val releaseSigningProblems = mutableListOf<String>().apply {
    when {
        releaseKeystoreFile == null -> add("KEYSTORE_FILE is not configured")
        !releaseKeystoreFile.isFile -> add("the configured release keystore is unavailable")
        !releaseKeystoreFile.canRead() -> add("the configured release keystore is not readable")
    }
    if (releaseStorePassword == null) add("KEYSTORE_PASSWORD is not configured")
    if (releaseKeyAlias == null) add("KEY_ALIAS is not configured")
    if (releaseKeyPassword == null) add("KEY_PASSWORD is not configured")
}
val releaseSigningReady = releaseSigningProblems.isEmpty()

val supportedAbis = listOf("arm64-v8a", "armeabi-v7a", "x86_64")
val selectedAbis = providers.gradleProperty("csqtt.abis").orNull
    ?.split(',')?.map(String::trim)?.filter(String::isNotEmpty)?.distinct()
    ?: supportedAbis
require(selectedAbis.isNotEmpty() && selectedAbis.all { it in supportedAbis }) {
    "csqtt.abis must contain supported ABIs: ${supportedAbis.joinToString()}"
}

val verifyReleaseSigning = tasks.register("verifyReleaseSigning") {
    group = "verification"
    description = "Verifies that a release build has an explicit, readable signing configuration."
    inputs.property("releaseSigningProblems", releaseSigningProblems.joinToString("; "))
    doLast {
        val signingProblems = inputs.properties["releaseSigningProblems"] as String
        check(signingProblems.isEmpty()) {
            "Release signing is not configured: $signingProblems. " +
                "Provide the required values through Gradle properties, environment variables, " +
                "or an untracked local.properties file."
        }
    }
}

android {
    namespace = "com.csqtt.client"
    compileSdk = 37
    providers.gradleProperty("csqtt.buildTools").orNull?.let { buildToolsVersion = it }

    defaultConfig {
        applicationId = "csqttr.quic.amurcanov"
        minSdk = 26
        targetSdk = 37
        versionCode = 250
        versionName = "3.0.0"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        vectorDrawables {
            useSupportLibrary = true
        }

    }

    splits {
        abi {
            isEnable = true
            reset()
            include(*selectedAbis.toTypedArray())
            isUniversalApk = selectedAbis.size > 1
        }
    }

    signingConfigs {
        create("release") {
            if (releaseSigningReady) {
                storeFile = requireNotNull(releaseKeystoreFile)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    buildTypes {
        getByName("debug") {
            if (providers.gradleProperty("csqtt.compactApk").orNull == "true") {
                isMinifyEnabled = true
                isShrinkResources = true
                proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            }
            applicationIdSuffix = providers.gradleProperty("csqtt.debugApplicationIdSuffix")
                .getOrElse(".forktest")
            manifestPlaceholders["csqttDebugAppLabel"] = providers.gradleProperty("csqtt.debugAppLabel")
                .getOrElse("@string/app_name")
            versionNameSuffix = providers.gradleProperty("csqtt.debugVersionNameSuffix")
                .getOrElse("-fork-test.3")
        }
        getByName("release") {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (releaseSigningReady) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }

    packaging {
        jniLibs {
            excludes += "**/x86/**"
            // ABI splits alone do not filter the universal APK.
            (supportedAbis - selectedAbis.toSet()).forEach { excludes += "**/$it/**" }
            useLegacyPackaging = true
            keepDebugSymbols += "**/libclient.so"
            keepDebugSymbols += "**/libandroidx.graphics.path.so"
            keepDebugSymbols += "**/libdatastore_shared_counter.so"
        }
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
            excludes += "/META-INF/INDEX.LIST"
            excludes += "/META-INF/DEPENDENCIES"
            excludes += "/META-INF/LICENSE.md"
            excludes += "/META-INF/NOTICE.md"
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        encoding = "UTF-8"
    }

    androidResources {
        // Keep sources locally for verification, but fetch pinned server cores during deploy.
        ignoreAssetsPattern = "csqtt-linux-*"
    }

    sourceSets {
        getByName("test").kotlin.directories.add(rootProject.file("Engine/src/test/java").absolutePath)
        getByName("main") {
            kotlin.directories.add(rootProject.file("Engine/src/main/java").absolutePath)
            jniLibs.directories.add("src/main/jniLibs")
            assets.directories.add(layout.buildDirectory.dir("generated/mainTheme").get().asFile.absolutePath)
        }
    }
}

tasks.configureEach {
    val taskName = name.lowercase()
    val preparesReleaseBuild = taskName == "prereleasebuild"
    val producesReleaseArtifact = taskName.contains("release") &&
        (taskName.startsWith("assemble") ||
            taskName.startsWith("bundle") ||
            taskName.startsWith("package") ||
            taskName.startsWith("sign") ||
            taskName.startsWith("install") ||
            taskName.startsWith("publish") ||
            taskName.startsWith("upload"))
    if (preparesReleaseBuild || producesReleaseArtifact) {
        dependsOn(verifyReleaseSigning)
    }
}

dependencies {
    implementation("com.google.zxing:core:3.5.3")
    implementation("androidx.core:core-ktx:1.19.0")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.msgpack:msgpack-core:0.9.9")
    implementation("org.lz4:lz4-java:1.8.0")
    implementation(platform("androidx.compose:compose-bom:2026.08.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3:1.5.0-alpha28")
    implementation("androidx.graphics:graphics-shapes:1.0.1")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.11.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.0")
    implementation("androidx.datastore:datastore-preferences:1.2.1")
    implementation("com.hierynomus:sshj:0.38.0") {
        exclude(group = "org.bouncycastle", module = "bcprov-jdk18on")
        exclude(group = "org.bouncycastle", module = "bcpkix-jdk18on")
        exclude(group = "org.bouncycastle", module = "bcutil-jdk18on")
    }
    implementation("org.bouncycastle:bcprov-jdk18on:1.85")
    implementation("org.bouncycastle:bcpkix-jdk18on:1.85")
    implementation("org.bouncycastle:bcutil-jdk18on:1.85")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
    testImplementation("org.mockito:mockito-core:5.23.0")
    testImplementation("org.json:json:20260814")

    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test.espresso:espresso-core:3.7.0")
}

val packMainTheme by tasks.registering(Exec::class) {
    val script = rootProject.file("pack_theme.py")
    val theme = rootProject.file("MainTheme")
    val output = layout.buildDirectory.file("generated/mainTheme/main.zip")
    inputs.file(script)
    inputs.dir(theme)
    outputs.file(output)
    commandLine("python3", script.absolutePath, theme.absolutePath, output.get().asFile.absolutePath)
}
tasks.named("preBuild") { dependsOn(packMainTheme) }
