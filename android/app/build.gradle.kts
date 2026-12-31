plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val meshField5 = providers.gradleProperty("meshField5").isPresent
val directPreview = meshField5 && providers.gradleProperty("meshDirectPreview").isPresent
val meshField = meshField5 || providers.gradleProperty("meshField").isPresent

android {
    buildFeatures { buildConfig = true }
    namespace = "io.github.muxumuscode.bugoutmux"
    compileSdk = 35
    ndkVersion = "27.2.12479018"
    defaultConfig {
        applicationId = "io.github.muxumuscode.bugoutmux"
        if (meshField) applicationIdSuffix = if (directPreview) ".field5direct2" else if (meshField5) ".field5" else ".field4"
        manifestPlaceholders["kitLabel"] = if (directPreview) "Bugout Direct 2" else if (meshField5) "Bugout Field 5" else if (meshField) "Bugout Field 4" else "Bugout Kit"
        buildConfigField("boolean", "MESH_FIELD", meshField.toString())
        buildConfigField("boolean", "MESH_FIELD5", meshField5.toString())
        buildConfigField("boolean", "MESH_DIRECT", (meshField5 && providers.gradleProperty("meshDirectPreview").isPresent).toString())
        minSdk = 30
        targetSdk = 35
        versionCode = 20270104
        versionName = "2027.1.4"   // same as the PC app: updates compare it with the GitHub release tag
        ndk { abiFilters += "arm64-v8a" }
    }
    buildTypes {
        release { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("debug") }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    // Engines run as programs, so they must be unpacked on the phone (lib*.so in nativeLibraryDir).
    testOptions { unitTests.isIncludeAndroidResources = true }
    packaging {
        jniLibs { useLegacyPackaging = true }
        if (meshField) dex { useLegacyPackaging = true }
    }
    if (!meshField) sourceSets["main"].jniLibs.srcDir("../engines/jniLibs")          // filled by get-engines.ps1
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

// The isolated prototype is compiled only for the Field 5 experiment.
if (meshField5) {
    dependencies { implementation("com.nimbusds:nimbus-jose-jwt:10.11.1") }
    val sealedSources = layout.buildDirectory.dir("generated/meshSealed")
    val prepareSealed by tasks.registering(Copy::class) {
        from("../../tools/mesh/sealed") {
            include("MeshSealedMessage.kt")
            into("main")
        }
        from("../../tools/mesh/sealed") {
            include("MeshSealedMessageTest.kt")
            into("test")
        }
        into(sealedSources)
    }
    android.sourceSets["main"].java.srcDir(sealedSources.map { it.dir("main") })
    android.sourceSets["test"].java.srcDir(sealedSources.map { it.dir("test") })
    tasks.named("preBuild") { dependsOn(prepareSealed) }
}
