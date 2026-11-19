import java.util.Base64
import java.security.MessageDigest
import groovy.json.JsonSlurper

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


val indexPilotValues = project.findProperty("dart-defines")?.toString()
    ?.split(',')?.filter { it.isNotBlank() }?.map {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
    }?.filter { it.startsWith("DOCSAFE_PERSISTENT_INDEX_PILOT=") }.orEmpty()
check(indexPilotValues.size <= 1 && indexPilotValues.all {
    it == "DOCSAFE_PERSISTENT_INDEX_PILOT=true" || it == "DOCSAFE_PERSISTENT_INDEX_PILOT=false"
}) { "Invalid persistent index pilot configuration" }
val indexPilotRequested = indexPilotValues.singleOrNull() == "DOCSAFE_PERSISTENT_INDEX_PILOT=true"
check(!indexPilotRequested || gradle.startParameter.taskNames.none {
    it.contains("release", ignoreCase = true) || it.contains("profile", ignoreCase = true)
}) { "Persistent index pilot is debug-only" }

val pagedPilotValues = project.findProperty("dart-defines")?.toString()
    ?.split(',')?.filter { it.isNotBlank() }?.map {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
    }?.filter { it.startsWith("DOCSAFE_PAGED_STORAGE_PILOT=") }.orEmpty()
check(pagedPilotValues.size <= 1 && pagedPilotValues.all {
    it == "DOCSAFE_PAGED_STORAGE_PILOT=true" || it == "DOCSAFE_PAGED_STORAGE_PILOT=false"
}) { "Invalid paged storage pilot configuration" }
val pagedPilotRequested = pagedPilotValues.singleOrNull() == "DOCSAFE_PAGED_STORAGE_PILOT=true"
check(!pagedPilotRequested || gradle.startParameter.taskNames.none {
    it.contains("release", ignoreCase = true) || it.contains("profile", ignoreCase = true)
}) { "Paged storage pilot is debug-only" }

// Aggregate tasks (assemble/build) can include release/profile variants even
// when the requested task name does not. Refuse the resolved graph before IO.
gradle.taskGraph.whenReady {
    val nonDebugVariant = allTasks.any {
        it.project == project && (it.name.contains("release", ignoreCase = true) ||
            it.name.contains("profile", ignoreCase = true))
    }
    check(!pagedPilotRequested || !nonDebugVariant) { "Paged storage pilot is debug-only" }
    check(!indexPilotRequested || !nonDebugVariant) { "Persistent index pilot is debug-only" }
}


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
        buildConfigField("boolean", "DOCSAFE_PAGED_STORAGE_PILOT", "false")
        buildConfigField("boolean", "DOCSAFE_PERSISTENT_INDEX_PILOT", "false")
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
            check(!pagedPilotRequested || (generatedWallet && sourcePilotRequested)) {
                "Paged storage pilot requires the explicit source-pilot wallet target"
            }
            buildConfigField("boolean", "DOCSAFE_PAGED_STORAGE_PILOT", pagedPilotRequested.toString())
            check(!indexPilotRequested || (generatedWallet && sourcePilotRequested)) {
                "Persistent index pilot requires the explicit source-pilot wallet target"
            }
            buildConfigField("boolean", "DOCSAFE_PERSISTENT_INDEX_PILOT", indexPilotRequested.toString())
            if (indexPilotRequested) ndk { abiFilters += "arm64-v8a" }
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
    if (indexPilotRequested) {
        sourceSets.getByName("debug").jniLibs.srcDir(layout.buildDirectory.dir("index-native-libs").get().asFile)
    }
    packaging {
        jniLibs {
            // AGP adds this GPU development layer with NDK debug builds.
            // The archive primitive has no Vulkan dependency.
            excludes += "**/libVkLayer_khronos_validation.so"
            if (indexPilotRequested) keepDebugSymbols += setOf("**/libdocsafe_index.so", "**/libsodium.so")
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


if (indexPilotRequested) {
    val verifyIndex = tasks.register("verifyExperimentalIndex") {
        doLast {
            val repo = rootProject.projectDir.resolve("../../..").canonicalFile
            val staged = layout.buildDirectory.file("index-native-libs/arm64-v8a/libdocsafe_index.so").get().asFile
            val receipt = layout.buildDirectory.file("index-native-receipt.json").get().asFile
            check(receipt.isFile && receipt.length() <= 65536) { "Stage verified index artifacts first" }
            val data = JsonSlurper().parse(receipt) as Map<*, *>
            check(data["status"] == "STAGED_GENERATED_RUNTIME_PILOT_ONLY")
            fun digest(file: java.io.File) = MessageDigest.getInstance("SHA-256")
                .digest(file.readBytes()).joinToString("") { "%02x".format(it.toInt() and 255) }
            check(staged.isFile && staged.length() <= 40000000 && digest(staged) == data["index_sha256"]) {
                "Staged index artifact differs"
            }
            val inputs = data["inputs"] as Map<*, *>
            check(inputs.isNotEmpty())
            inputs.forEach { (name, hash) ->
                val file = repo.resolve(name as String).canonicalFile
                check(file.toPath().startsWith(repo.toPath()) && file.isFile && digest(file) == hash) {
                    "Index source/evidence changed; stage a fresh verified artifact"
                }
            }
        }
    }
    tasks.matching { it.name == "preDebugBuild" }.configureEach { dependsOn(verifyIndex) }
    val verifyMergedIndex = tasks.register("verifyExperimentalIndexMerged") {
        dependsOn("mergeDebugNativeLibs")
        doLast {
            val data = JsonSlurper().parse(layout.buildDirectory.file("index-native-receipt.json").get().asFile) as Map<*, *>
            val merged = layout.buildDirectory.dir("intermediates/merged_native_libs/debug/mergeDebugNativeLibs/out/lib").get().asFile
            val expected = mapOf("libdocsafe_index.so" to data["index_sha256"], "libsodium.so" to data["sodium_sha256"])
            expected.forEach { (name, hash) ->
                val file = merged.resolve("arm64-v8a/$name")
                check(file.isFile && file.length() <= 40000000 && MessageDigest.getInstance("SHA-256")
                    .digest(file.readBytes()).joinToString("") { "%02x".format(it.toInt() and 255) } == hash) {
                    "Merged native index/dependency differs from verified runtime"
                }
            }
        }
    }
    tasks.matching { it.name == "packageDebug" }.configureEach { dependsOn(verifyMergedIndex) }
}
