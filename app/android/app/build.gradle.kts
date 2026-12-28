import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}
val allowDebugSigning = project.findProperty("allowDebugSigning") == "true"

android {
    namespace = "com.mondallabs.medicinereminder"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.mondallabs.medicinereminder"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    androidResources {
        localeFilters += listOf("en", "bn")
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            val req = listOf("keyAlias", "keyPassword", "storeFile", "storePassword")
            val missing = req.filter { keystoreProperties.getProperty(it).isNullOrBlank() }
            if (missing.isEmpty()) {
                create("release") {
                    keyAlias = keystoreProperties.getProperty("keyAlias")
                    keyPassword = keystoreProperties.getProperty("keyPassword")
                    storeFile = file(keystoreProperties.getProperty("storeFile"))
                    storePassword = keystoreProperties.getProperty("storePassword")
                }
            }
        }
    }

    buildTypes {
        release {
            val releaseConfig = signingConfigs.findByName("release")
            val isReleaseTask = gradle.startParameter.taskNames.any {
                it.contains("release", ignoreCase = true)
            }
            if (releaseConfig != null) {
                signingConfig = releaseConfig
            } else if (isReleaseTask && !allowDebugSigning) {
                throw GradleException(
                    "Release signing config missing or incomplete (android/key.properties). " +
                        "Pass -PallowDebugSigning=true only for local throwaway builds.",
                )
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        debug {
        }
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

// Per-variant packaging excludes via AGP Variant API (never leak release excludes into debug!).
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll(
            listOf("**/libsqlite3.so", "lib/x86_64/**", "lib/x86/**"),
        )
    }
    onVariants(selector().withBuildType("debug")) { variant ->
        variant.packaging.jniLibs.excludes.add("**/libsqlite3.so")
    }
}

// Strip unused Lucide variable-weight fonts and web service worker from merged assets.
tasks.configureEach {
    if (name.startsWith("merge") && name.endsWith("Assets")) {
        doLast {
            outputs.files.files.forEach { dir ->
                if (dir.isDirectory) {
                    dir.walkTopDown()
                        .filter { f ->
                            f.isFile && (
                                f.name.contains("LucideVariable-", ignoreCase = true) ||
                                    f.name == "notifications_service_worker.js"
                                )
                        }
                        .forEach { it.delete() }
                }
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}

flutter {
    source = "../.."
}
