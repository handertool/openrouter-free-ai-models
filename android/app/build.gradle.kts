import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingPropertiesFile = rootProject.file("key.properties")
val signingProperties = Properties().apply {
    if (signingPropertiesFile.isFile) {
        signingPropertiesFile.inputStream().use(::load)
    }
}
val releaseRequested = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true)
}

if (releaseRequested) {
    check(signingPropertiesFile.isFile) {
        "Release builds require android/key.properties. See README.md for setup."
    }
    val requiredProperties = listOf(
        "storeFile",
        "storePassword",
        "keyAlias",
        "keyPassword",
    )
    val missingProperties = requiredProperties.filter {
        signingProperties.getProperty(it).isNullOrBlank()
    }
    check(missingProperties.isEmpty()) {
        "android/key.properties is missing: ${missingProperties.joinToString()}"
    }
    check(rootProject.file(signingProperties.getProperty("storeFile")).isFile) {
        "The upload keystore configured in android/key.properties was not found."
    }
}

android {
    namespace = "com.handertool.openrouterfreeaimodels"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.handertool.openrouterfreeaimodels"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            signingProperties.getProperty("storeFile")?.let {
                storeFile = rootProject.file(it)
            }
            signingProperties.getProperty("storePassword")?.let {
                storePassword = it
            }
            signingProperties.getProperty("keyAlias")?.let {
                keyAlias = it
            }
            signingProperties.getProperty("keyPassword")?.let {
                keyPassword = it
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
