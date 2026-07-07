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

    buildTypes {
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
