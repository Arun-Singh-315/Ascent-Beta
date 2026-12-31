plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.arun.ascent"

    // API 36 required for new Play Store submissions from August 31, 2026 onward.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Enable desugaring so java.time APIs work on older Android versions
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.arun.ascent"
        minSdk = 24          // Android 7.0 — ~99%+ device coverage
        targetSdk = 36       // Required as of August 31, 2026
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Enable multidex (needed when dependency count is high)
        multiDexEnabled = true
    }

    buildTypes {
        release {
            // Minification + resource shrinking for release builds
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // TODO: Replace debug signing with a proper release keystore before Play Store upload.
            // Use Play App Signing (enroll at first upload to Play Console).
            signingConfig = signingConfigs.getByName("debug")
        }
        debug {
            // Device QA must never replace the user's debug installation.
            applicationIdSuffix = if (providers.gradleProperty("ascentDeviceQa").orNull == "true") ".qa" else ".debug"
            versionNameSuffix = "-debug"
        }
        // Profile: compiled ahead of time (smooth like release) but still
        // debuggable, with the same package and key as debug, so it
        // replaces the phone's install in place and keeps its data.
        maybeCreate("profile").apply {
            applicationIdSuffix = if (providers.gradleProperty("ascentDeviceQa").orNull == "true") ".qa" else ".debug"
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    // Ensure 64-bit support (Flutter default already produces this; explicitly state it)
    splits {
        abi {
            isEnable = false // Build universal AAB, not split APKs
        }
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Required for java.time API desugaring on Android < 26
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.multidex:multidex:2.0.1")
    // Health Connect (steps, sleep, water); used only when turned on.
    implementation("androidx.health.connect:connect-client:1.1.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3")
    // Exact native PDF text extraction for digital ticket PDFs (IRCTC, MMT, IndiGo, RedBus).
    // Falls back to ML Kit OCR only when a PDF is a scanned image.
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
}

flutter {
    source = "../.."
}
