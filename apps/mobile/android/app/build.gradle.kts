import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (written by CI from repository secrets, never committed).
// Without it the release build falls back to the debug key, which Google Play refuses.
val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.exists()) keyPropertiesFile.inputStream().use { load(it) }
}

android {
    namespace = "com.w3converter.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.w3converter.app"
        // ML Kit's document scanner and PdfBox-Android need API 21+; Flutter's default is higher.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyPropertiesFile.exists()) {
            create("release") {
                storeFile = file(keyProperties["storeFile"] as String)
                storePassword = keyProperties["storePassword"] as String
                keyAlias = keyProperties["keyAlias"] as String
                keyPassword = keyProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (keyPropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // PDF engine: Apache PDFBox ported to Android (Apache 2.0). Everything runs on the phone.
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
    // Document scanner: on-device, delivered by Google Play services, no camera permission.
    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0")
    // Text recognition (OCR) with the models inside the app: works offline, nothing is downloaded.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-devanagari:16.0.1")
    // "Update available" prompt from Google Play.
    implementation("com.google.android.play:app-update:2.1.0")
    implementation("androidx.core:core:1.13.1")
    // PdfBox-Android brings Bouncy Castle 1.70, which has known CVEs (DoS and timing issues in
    // parts W3Converter never uses). Pin the current release so the app ships no known-vulnerable copy.
    constraints {
        listOf("bcprov", "bcpkix", "bcutil").forEach { lib ->
            implementation("org.bouncycastle:$lib-jdk15to18:1.82") {
                because("Bouncy Castle 1.70 has published CVEs")
            }
        }
    }
}
