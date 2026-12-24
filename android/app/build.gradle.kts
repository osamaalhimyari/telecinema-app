import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing — loaded from android/key.properties (git-ignored). In-app
// updates only install over the existing app when every APK is signed with the
// SAME key, so this keystore must be reused for every release. When the file is
// absent (e.g. a fresh checkout) the release build falls back to debug signing.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "net.runasp.telecinema"
    // simple_pip_mode 2.x needs 37 (Flutter's own default is still 36).
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
    }


    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        // Store / Firebase identity (from the site address telecinema.runasp.net).
        applicationId = "net.runasp.telecinema"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release lint (lintVital) crashes when Gradle runs on JDK 17 with AGP 9.x
    // (NoSuchMethodError: List.removeLast). Skip it for release builds.
    lint {
        checkReleaseBuilds = false
    }

    signingConfigs {
        create("release") {
            val storeFilePath = keystoreProperties["storeFile"] as String?
            if (storeFilePath != null) {
                keyAlias = keystoreProperties["keyAlias"] as String?
                keyPassword = keystoreProperties["keyPassword"] as String?
                storeFile = file(storeFilePath)
                storePassword = keystoreProperties["storePassword"] as String?
            }
        }
    }

    // yt-dlp's Python and ffmpeg run as programs from the app's native library
    // folder, so the .so files must be unpacked at install.
    packaging {
        jniLibs {
            useLegacyPackaging = true
            // The two big archives of youtubedl-android (Python ~14 MB, ffmpeg's
            // libraries ~35 MB, per processor type) stay out of the APK: the app
            // fetches them from the library's own files on Maven Central the first
            // time the downloader is used (EnginePack.kt). Remove these two lines
            // to ship them inside again; nothing else changes.
            excludes += "**/libpython.zip.so"
            excludes += "**/libffmpeg.zip.so"
        }
    }

    buildTypes {
        release {
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Use the release keystore when key.properties is present, otherwise
            // fall back to debug signing so a fresh checkout still builds.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// EnginePack.kt pins the archives (place, size, SHA-256) of exactly this
// youtubedl-android release; a new release needs new pins there.
val youtubedlAndroid = "0.18.1"
check(
    file("src/main/kotlin/net/runasp/telecinema/EnginePack.kt").readText()
        .contains("const val VERSION = \"$youtubedlAndroid\"")
) { "EnginePack.kt is pinned to another youtubedl-android version than $youtubedlAndroid: update its VERSION and pins." }

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Moby on the phone (OnDeviceAi.kt): Google ML Kit's Prompt API for the
    // Gemini Nano model built into some newer phones. Android 8+ only; older
    // phones never call it (see the overrideLibrary note in the manifest).
    implementation("com.google.mlkit:genai-prompt:1.0.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    // Downloads from YouTube, Instagram, TikTok… (Downloads page / Share to
    // TeleCinema): yt-dlp run on the phone, with ffmpeg to merge video + audio
    // and make MP3. The fork the open-source Seal app uses.
    implementation("io.github.junkfood02.youtubedl-android:library:$youtubedlAndroid")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:$youtubedlAndroid")
    // Its unzip and its preferences, used by EnginePack.kt (the library brings it anyway).
    implementation("io.github.junkfood02.youtubedl-android:common:$youtubedlAndroid")
    // MP3 on phones where that ffmpeg can't run (16 KB memory pages): LAME's
    // Java port, LGPL 2.1+, used unchanged (Mp3.kt).
    implementation("de.sciss:jump3r:1.0.5")
}

flutter {
    source = "../.."
}
