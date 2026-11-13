import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val sourcePilotValues = project.findProperty("dart-defines")?.toString()
    ?.split(',')?.filter { it.isNotBlank() }?.map {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
    }?.filter { it.startsWith("DOCSAFE_SOURCE_PILOT=") }.orEmpty()
check(sourcePilotValues.size <= 1) { "Duplicate document-input pilot configuration" }
check(sourcePilotValues.all { it == "DOCSAFE_SOURCE_PILOT=true" || it == "DOCSAFE_SOURCE_PILOT=false" }) {
    "Document-input pilot must be explicitly true or false"
}
val sourcePilotRequested = sourcePilotValues.singleOrNull() == "DOCSAFE_SOURCE_PILOT=true"

// Explicitly authorized unattended tests: a DIFFERENT Android UID/data/Keystore.
// Never enable this for the normal package, arbitrary entries or release tasks.
val isolatedAuthValues = project.findProperty("dart-defines")?.toString()
    ?.split(',')?.filter { it.isNotBlank() }?.map {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
    }?.filter { it.startsWith("DOCSAFE_ISOLATED_TEST_AUTH=") }.orEmpty()
check(isolatedAuthValues.size <= 1 && isolatedAuthValues.all {
    it == "DOCSAFE_ISOLATED_TEST_AUTH=true" || it == "DOCSAFE_ISOLATED_TEST_AUTH=false"
}) { "Invalid isolated workflow authentication configuration" }
val isolatedAuthRequested = isolatedAuthValues.singleOrNull() == "DOCSAFE_ISOLATED_TEST_AUTH=true"
check(!isolatedAuthRequested || gradle.startParameter.taskNames.none {
    it.contains("release", ignoreCase = true) || it.contains("profile", ignoreCase = true)
}) { "Isolated workflow authentication is debug-only" }


android {
    namespace = "dev.docorg.docorg"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    buildFeatures { buildConfig = true }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        buildConfigField("boolean", "DOCSAFE_SOURCE_PILOT", "false")
        buildConfigField("boolean", "DOCSAFE_ISOLATED_TEST_AUTH", "false")
        manifestPlaceholders["docSafeLabel"] = "DocSafe"
        buildConfigField("boolean", "DOCSAFE_ENTRY_ONLY_SESSION", "false")
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.docorg.docorg"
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

    buildTypes {
        debug {
            externalNativeBuild {
                ndkBuild {
                    arguments += listOf("APP_PLATFORM=android-30", "DOCSAFE_DEBUG_ARCHIVE=1", "-j1")
                }
            }
            // Only the generated-wallet developer target needs native storage channels.
            // Normal preview/debug probes keep MainActivity as their default launcher.
            val generatedWallet = project.findProperty("target")?.toString()
                ?.replace('\\', '/')?.substringAfterLast('/') == "enrolled_wallet_main.dart"
            check(!isolatedAuthRequested || (generatedWallet && sourcePilotRequested)) {
                "Isolated workflow authentication requires the explicit source-pilot wallet target"
            }
            if (isolatedAuthRequested) {
                applicationIdSuffix = ".workflowtest"
                manifestPlaceholders["docSafeLabel"] = "DocSafe Test"
            }
            buildConfigField("boolean", "DOCSAFE_ISOLATED_TEST_AUTH", isolatedAuthRequested.toString())
            check(!sourcePilotRequested || generatedWallet) {
                "Document-input pilot requires the enrolled wallet developer target"
            }
            buildConfigField("boolean", "DOCSAFE_SOURCE_PILOT", (sourcePilotRequested && generatedWallet).toString())
            buildConfigField("boolean", "DOCSAFE_ENTRY_ONLY_SESSION", generatedWallet.toString())
            manifestPlaceholders["docSafeMainEnabled"] = (!generatedWallet).toString()
            manifestPlaceholders["docSafeWalletLauncherEnabled"] = generatedWallet.toString()
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Release signing is deliberately unconfigured until an owned key is provisioned.
        }
    }

    externalNativeBuild {
        ndkBuild {
            path = file("src/debug/jni/Android.mk")
        }
    }
    packaging {
        jniLibs {
            // AGP adds this GPU development layer with NDK debug builds.
            // The archive primitive has no Vulkan dependency.
            excludes += "**/libVkLayer_khronos_validation.so"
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

dependencies {
    // Native experimental capture only; not admitted into release yet.
    debugImplementation("androidx.camera:camera-camera2:1.6.2")
    debugImplementation("androidx.camera:camera-lifecycle:1.6.2")
    debugImplementation("androidx.camera:camera-view:1.6.2")
}
