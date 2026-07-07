plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "org.morow.morow"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "org.morow.morow"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val keystorePath = System.getenv("MOROW_KEYSTORE_PATH")
            storeFile = if (keystorePath != null) file(keystorePath) else null
            storePassword = System.getenv("MOROW_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("MOROW_KEY_ALIAS")
            keyPassword = System.getenv("MOROW_KEY_PASSWORD")
        }
    }

    buildFeatures {
        resValues = true
    }

    buildTypes {
        debug {
            // Separate applicationId so debug builds install alongside the
            // release app rather than over it — debug builds are always
            // debug-signed (a different certificate from the release
            // keystore below), so without this, installing a debug build
            // after a release build (or vice versa) would silently wipe
            // local data. Same root cause class as the release keystore
            // fix, covering the debug-vs-release case specifically.
            applicationIdSuffix = ".debug"
            resValue("string", "app_name", "MOROW Debug")
        }
        release {
            // Only sign with the release keystore if credentials are available;
            // otherwise fall back to debug signing so `flutter run --release`
            // still works for local iteration without the keystore present.
            if (System.getenv("MOROW_KEYSTORE_PATH") != null) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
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
