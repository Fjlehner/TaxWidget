plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.flehnerz.cotaxwidget"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    buildToolsVersion = "36.0.0"
    ndkVersion = "30.0.16248370"
    defaultConfig {
        // Permanent: with another ID, phones would treat it as a different app.
        applicationId = "com.flehnerz.cotaxwidget"
        minSdk = 28
        targetSdk = 36
        // Raise both for every release. Phones only install an update with a higher versionCode.
        versionCode = 6
        versionName = "0.1.5"
        ndk { abiFilters += "arm64-v8a" }
    }
    buildTypes {
        // For trying changes. It installs beside the real app and keeps its own receipts.
        debug {
            applicationIdSuffix = ".enginetest"
            manifestPlaceholders += mapOf("appName" to "TaxWidget Test", "shareName" to "Read tax receipt (test)")
        }
        // Comes out unsigned, because the signing key isn't part of the project.
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "keep.pro")
            manifestPlaceholders += mapOf("appName" to "TaxWidget", "shareName" to "Read tax receipt")
        }
    }
    // Leaves out a list of libraries that only Google can read.
    dependenciesInfo { includeInApk = false; includeInBundle = false }
    // Compressed, because the file is downloaded directly rather than through a store.
    packaging { jniLibs.useLegacyPackaging = true }
    // The same rules file the iPhone app uses, not a copy.
    sourceSets["main"].assets.srcDir("../../TaxEngine/Sources/TaxEngine/Resources")
    sourceSets["main"].jniLibs.srcDir("../build/jniLibs")
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.1")
    // Reads text inside the app, with its model packed in, so it doesn't need Google Play services.
    implementation("com.google.mlkit:text-recognition:16.0.1")
}
