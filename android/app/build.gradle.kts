plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.proto.photoedit"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.memad.photostudio"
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

        ndk {
            abiFilters += ((project.findProperty("abis") as String?) ?: "arm64-v8a").split(",")
        }
    }

    packagingOptions {
        jniLibs {
            useLegacyPackaging = true
            excludes += setOf(
                "**/libtensorflowlite_gpu_jni.so",
                "lib/armeabi-v7a/**",
            )
            // Only the ABI being built goes in. The engine and app libs follow
            // -Pabis, but the prebuilt jni libs are packaged for every ABI unless
            // the others are excluded here, which is how an "x86_64" APK ended up
            // carrying arm64 libs and failing to start on the emulator.
            val wanted = ((project.findProperty("abis") as String?) ?: "arm64-v8a").split(",")
            if (!wanted.contains("x86_64")) excludes += "lib/x86_64/**"
            if (!wanted.contains("arm64-v8a")) excludes += "lib/arm64-v8a/**"
        }
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    signingConfigs {
        create("photoRelease") {
            val dir = "/home/sandbox/.photoapp-signing"
            if (File("$dir/photoapp-release.jks").exists()) {
                storeFile = file("$dir/photoapp-release.jks")
                storePassword = File("$dir/store.pass").readText().trim()
                keyAlias = "photoapp"
                keyPassword = File("$dir/store.pass").readText().trim()
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = if (File("/home/sandbox/.photoapp-signing/photoapp-release.jks").exists()) signingConfigs.getByName("photoRelease") else signingConfigs.getByName("debug")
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
