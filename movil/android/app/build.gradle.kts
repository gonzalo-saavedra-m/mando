plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "local.mando"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig {
        applicationId = "local.mando"
        minSdk = 29
        targetSdk = 36
        versionCode = 2
        versionName = "0.2"
    }
    buildFeatures { compose = true }
    // La OFL de Geist exige que su texto viaje con cada copia de las fuentes, también dentro del APK.
    sourceSets["main"].assets.srcDir("../../../LICENSES")
    // La llave de los releases públicos la pasa publicar.sh; sin ella, release firma con la de debug.
    val keystore = System.getenv("MANDO_KEYSTORE")
    signingConfigs {
        if (keystore != null) create("publica") {
            storeFile = file(keystore)
            storePassword = System.getenv("MANDO_KEYSTORE_PASSWORD")
            keyAlias = "mando"
            keyPassword = System.getenv("MANDO_KEYSTORE_PASSWORD")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = signingConfigs.getByName(if (keystore != null) "publica" else "debug")
        }
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.11.01"))
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    testImplementation("junit:junit:4.13.2")
}
