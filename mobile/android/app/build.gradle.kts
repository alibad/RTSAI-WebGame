import java.util.Properties

// Release signing: android/key.properties (never committed) names the upload keystore Google Play knows this app by.
// Without it, release builds fall back to the debug key, which Google Play refuses.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "net.rtsai.rtsai_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The store identity: permanent once the first build reaches Google Play (the same as the iOS bundle id).
        applicationId = "net.rtsai.app"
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

    // The game (an install-time asset pack: with it inside, the app is over Google Play's 200 MB limit). Its files stay
    // uncompressed in the package, so they can be read in place by byte range (MainActivity.kt); most are packed already.
    assetPacks += ":game"
    androidResources {
        noCompress += listOf("wav", "png", "wasm", "bin", "json", "svg", "js", "ogg", "webp", "vtt", "mp4", "html", "dat", "css", "pack", "aud", "ico", "txt", "md", "webmanifest", "_headers", "NOTICE")
    }

    signingConfigs {
        if (keyProperties.containsKey("storeFile")) create("upload") {
            storeFile = file(keyProperties.getProperty("storeFile"))
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload") ?: signingConfigs.getByName("debug")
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
