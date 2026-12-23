import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// round 156: Play Store upload key. Put android/key.properties (storePassword, keyPassword, keyAlias, storeFile) and
// the upload keystore next to it (both are in .gitignore). Without key.properties the release build is signed with
// the debug key as before (fine for sideloaded APKs, refused by the Play Store).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// round 156: the Play Store package id of each brand (brands/<brand>/android/app/brand.properties, copied by
// tool/set_brand.dart). The Kotlin namespace stays in.accountingproject.accounting for both.
val brandProperties = Properties()
val brandPropertiesFile = file("brand.properties")
if (brandPropertiesFile.exists()) {
    brandProperties.load(FileInputStream(brandPropertiesFile))
}

android {
    namespace = "in.accountingproject.accounting"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = (brandProperties["applicationId"] as String?) ?: "in.accountingproject.accounting"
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
            create("upload") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // round 156: the upload key when android/key.properties is there (Play Store), else the debug key
            signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("upload") else signingConfigs.getByName("debug")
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

// round 81: Firebase Cloud Messaging (push notifications). Put the google-services.json of your Firebase project
// (Android app with package name in.accountingproject.accounting) in this folder (android/app/). Without it the
// APK builds and works as before, only without push notifications.
dependencies {
    implementation(platform("com.google.firebase:firebase-bom:34.6.0"))
    implementation("com.google.firebase:firebase-messaging")
}
// round 82: put the real google-services.json here (it is in .gitignore; google-services.example.json shows the shape). Without
// it (or with the example copied by mistake) the plugin is not applied and the APK builds without push.
val gsj = file("google-services.json")
if (gsj.exists() && !gsj.readText().contains("DUMMY")) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.warn("Push notifications off: android/app/google-services.json not found (see APP_ROUND82_CHECKLIST.md)")
}
