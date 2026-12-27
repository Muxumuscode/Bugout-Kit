plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "io.github.muxumuscode.bugoutmux"
    compileSdk = 35
    ndkVersion = "27.2.12479018"
    defaultConfig {
        applicationId = "io.github.muxumuscode.bugoutmux"
        minSdk = 30
        targetSdk = 35
        versionCode = 20261231
        versionName = "2026.12.31"   // same as the PC app: updates compare it with the GitHub release tag
        ndk { abiFilters += "arm64-v8a" }
    }
    buildTypes {
        release { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("debug") }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    // Engines run as programs, so they must be unpacked on the phone (lib*.so in nativeLibraryDir).
    testOptions { unitTests.isIncludeAndroidResources = true }
    packaging { jniLibs { useLegacyPackaging = true } }
    sourceSets["main"].jniLibs.srcDir("../engines/jniLibs")          // filled by get-engines.ps1
    sourceSets["main"].assets.srcDir(layout.buildDirectory.dir("muxassets"))
}

// Tests only (nothing of this is in the app): gradle testReleaseUnitTest. With BUGOUT_NET=1 they also download two small books.
dependencies { testImplementation("junit:junit:4.13.2"); testImplementation("org.robolectric:robolectric:4.14.1") }

// The phone app shows the exact same screen as the PC: copy it from ../../mux/web at build time.
val copyMuxWeb by tasks.registering(Copy::class) {
    from("../../mux/web")
    from("../../drive/AI/webui/kb.md")
    into(layout.buildDirectory.dir("muxassets/web"))
}
tasks.named("preBuild") { dependsOn(copyMuxWeb) }
