import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Debug / integration-test tasks must keep x86_64 for the Android emulator.
val isDebugVariant = gradle.startParameter.taskNames.any {
    it.contains("Debug", ignoreCase = true) || it.contains("AndroidTest", ignoreCase = true)
}

// Opt-in, TEST-ONLY ABI override for the real v1.0.0 -> V3 upgrade E2E
// (.github/workflows/v3-upgrade-e2e.yml): `-PazinTestAbis=x86_64` or, when
// invoking through `flutter build`, ORG_GRADLE_PROJECT_azinTestAbis=x86_64.
// Production builds never set it and keep the arm64-v8a-only policy unchanged.
val testAbis: List<String> = (project.findProperty("azinTestAbis") as String?)
    ?.split(',')
    ?.map { it.trim() }
    ?.filter { it in setOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64") }
    ?.distinct()
    .orEmpty()

android {
    namespace = "ir.mohsenfathiai.azin_proforma"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ir.mohsenfathiai.azin_proforma"
        minSdk = 30
        targetSdk = 36
        // Release stays arm64-only; debug/test builds keep x86_64 so the
        // app can run on Android emulators (CI live E2E).
        if (!isDebugVariant) {
            ndk {
                if (testAbis.isEmpty()) {
                    // Production release: unchanged arm64-v8a-only policy.
                    abiFilters += listOf("arm64-v8a")
                } else {
                    // Test-only build: ship exactly the opted-in ABI(s). The
                    // Flutter Gradle plugin populates abiFilters with its
                    // default ABIs during plugin application, so reset it.
                    abiFilters.clear()
                    abiFilters += testAbis
                }
            }
        }
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val keystoreProperties = Properties()
    val keystorePropertiesFile = rootProject.file("key.properties")
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    packaging {
        jniLibs {
            // Arm64-only release (enforced by minSdk 30 + litertlm_dart).
            // Tesseract's AAR ships 32-bit and x86 libraries too; strip them.
            val exclusions = mutableListOf(
                "lib/x86/**",
                "lib/armeabi-v7a/**",
                "lib/armeabi/**",
                "lib/mips/**",
                "lib/mips64/**",
            )
            if (!isDebugVariant && testAbis.isEmpty()) {
                exclusions += "lib/x86_64/**"
            }
            if (!isDebugVariant && testAbis.isNotEmpty()) {
                // Test builds keep exactly the opted-in ABI(s); strip every
                // other ABI that third-party AARs might still contribute.
                listOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64")
                    .filter { it !in testAbis }
                    .forEach { exclusions += "lib/$it/**" }
            }
            excludes += exclusions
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
