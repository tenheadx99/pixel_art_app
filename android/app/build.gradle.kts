import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

// Load signing credentials from android/key.properties (git-ignored). Absent on
// CI / fresh checkouts — in that case the release build falls back to debug
// signing so the build still completes (do not distribute such an artifact).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.europosit.pixel_art_app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildFeatures {
        resValues = true
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.tenhead.pixelyart"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        getByName("profile") {
            initWith(getByName("debug"))
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        release {
            // Use the real upload key when key.properties is present; otherwise
            // fall back to debug signing so the build still completes locally/CI.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    flavorDimensions += "app"
    productFlavors {
        // Each flavor is its own Play app, so each needs its own AdMob app
        // registration; admobAppId feeds com.google.android.gms.ads
        // .APPLICATION_ID in the manifest. Until the per-flavor AdMob apps
        // are created in the AdMob console, they fall back to the original
        // app's ID — replace these before scaling ad traffic on a flavor.
        // Ad *unit* IDs are per-flavor via Remote Config
        // (<flavor>_banner_ad_unit_id etc.).
        create("original") {
            dimension = "app"
            applicationId = "com.tenhead.pixelyart"
            versionCode = 30
            versionName = "2.2.1"
            resValue("string", "app_name", "Pixely")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~6638258557"
        }
        // "Bhakti Rang" — Indian god & goddess devotional flavor.
        create("devotional") {
            dimension = "app"
            applicationId = "com.tenhead.divinepixels"
            versionCode = 15
            versionName = "1.3.1"
            resValue("string", "app_name", "Bhakti Rang: Color by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~3225607674"
        }
        // "Anime Pixels" — anime/manga fan flavor.
        create("anime") {
            dimension = "app"
            applicationId = "com.tenhead.animepixels"
            versionCode = 15
            versionName = "1.4.1"
            resValue("string", "app_name", "Anime Pixels")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~9417209994"
        }
        // "PixelCalm" — mindfulness / stress-relief flavor.
        create("pixelcalm") {
            dimension = "app"
            applicationId = "com.tenhead.pixelcalm"
            versionCode = 25
            versionName = "2.5.1"
            resValue("string", "app_name", "PixelCalm")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~8454188516"
        }
        // "Gem Art" — diamond-painting flavor (gem-rendered cells).
        create("diamond") {
            dimension = "app"
            applicationId = "com.tenhead.gemart"
            versionCode = 28
            versionName = "2.6.1"
            resValue("string", "app_name", "Gem Art")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~7951340229"
        }
        // "Bible Pixels" — Bible & Christian art flavor.
        create("bible") {
            dimension = "app"
            applicationId = "com.tenhead.bible"
            versionCode = 28
            versionName = "1.7.1"
            resValue("string", "app_name", "Daily Bible")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~1329082397"
        }
        // "Cross Stitch" — cross-stitch craft flavor.
        create("crossStitch") {
            dimension = "app"
            applicationId = "com.tenhead.craftcolor"
            versionCode = 8
            versionName = "1.8.1"
            resValue("string", "app_name", "Cross Stitch")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~3461430873"
        }
        // "Bead Art" — fuse bead craft flavor.
        create("bead") {
            dimension = "app"
            applicationId = "com.tenhead.beadart"
            versionCode = 5
            versionName = "1.9.2"
            resValue("string", "app_name", "Bead Art: Color by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~5626514468"
        }
        // "Brick Art" — plastic brick building craft flavor.
        create("brick") {
            dimension = "app"
            applicationId = "com.tenhead.brickart"
            versionCode = 5
            versionName = "1.10.0"
            resValue("string", "app_name", "Brick Art: Build by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~2046362100"
        }
        // "Knit Art" — cozy yarn knitting craft flavor.
        create("knit") {
            dimension = "app"
            applicationId = "com.tenhead.knitart"
            versionCode = 5
            versionName = "1.11.0"
            resValue("string", "app_name", "Knit Art: Stitch by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~9182616097"
        }
        // "Mosaic Art" — ceramic & glass tile craft flavor.
        create("mosaic") {
            dimension = "app"
            applicationId = "com.tenhead.mosaicart"
            versionCode = 5
            versionName = "1.12.0"
            resValue("string", "app_name", "Mosaic Art: Tile by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~6230195873"
        }
        // "Glow Art" — Lite-Brite neon light pegs craft flavor.
        create("glow") {
            dimension = "app"
            applicationId = "com.tenhead.glowart"
            versionCode = 5
            versionName = "1.13.0"
            resValue("string", "app_name", "Glow Art: Light by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~4725542518"
        }
        // "Sticker Art" — vinyl die-cut stickers & badges flavor.
        create("sticker") {
            dimension = "app"
            applicationId = "com.tenhead.stickerart"
            versionCode = 5
            versionName = "1.14.0"
            resValue("string", "app_name", "Sticker Art: Stick by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~9071981631"
        }
        // "Quilt Art" — patchwork fabric & quilting flavor.
        create("quilt") {
            dimension = "app"
            applicationId = "com.tenhead.quiltart"
            versionCode = 4
            versionName = "1.15.0"
            resValue("string", "app_name", "Quilt Art: Sew by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~3819654950"
        }
        // "Voxel Art" — 3D isometric voxel blocks flavor.
        create("voxel") {
            dimension = "app"
            applicationId = "com.tenhead.voxelart"
            versionCode = 4
            versionName = "1.16.0"
            resValue("string", "app_name", "Voxel Art: 3D Color by Number")
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-7469053965996793~1112554386"
        }
    }

    lint {
        checkReleaseBuilds = true
        abortOnError = true
        // Translations are intentionally single-locale for now.
        disable += "MissingTranslation"
    }
}

flutter {
    source = "../.."
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.ads.mediation:unity:4.21.0.0")
}
