import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing config (Fase 6) — keystore.jks and its passwords are never
// committed (see android/.gitignore); local.properties-style key file
// generated once and kept only on the machine that produces release builds.
// See docs/roadmap.md Fase 6 for how it was generated and what the user
// still needs to decide (keep this key long-term, or replace it with one of
// their own before ever publishing for real).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}

android {
    namespace = "io.github.brunoamaral507.filebrowsersync"
    // flutter_secure_storage requires API 37+ (file_picker's own
    // flutter_plugin_android_lifecycle dependency only needed 36) —
    // flutter.compileSdkVersion (this Flutter version's own default) isn't
    // high enough on its own. Also needed: a platforms/android-37 symlink
    // to platforms/android-37.0, since this SDK release named its
    // directory with the decimal API level but AGP's own hash-string
    // lookup for compileSdk=37 asks for the plain "android-37" — see
    // CLAUDE.md.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (the "a sincronização parou" notice)
        // refuses to link without it: its own AAR metadata requires core
        // library desugaring, and the build fails at
        // :app:checkReleaseAarMetadata, not at compile time.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.brunoamaral507.filebrowsersync"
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
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = keystoreProperties["storeFile"]?.let { rootProject.file(it) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Falls back to the debug key when key.properties isn't present
            // (e.g. a fresh checkout before generating a release keystore),
            // so `flutter run --release` keeps working out of the box.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
