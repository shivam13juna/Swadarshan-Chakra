import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// The Mac app's version and build number, so both apps ship as the same version.
val plist = rootProject.file("../packaging/Info.plist").readText()
fun plistValue(key: String): String =
    Regex("<key>$key</key>\\s*<string>([^<]+)</string>").find(plist)?.groupValues?.get(1)
        ?: error("$key is missing from packaging/Info.plist")

// Release signing stays out of git: config/android-signing.properties names the keystore and its passwords.
val signing: Properties? = rootProject.file("../config/android-signing.properties").takeIf { it.exists() }
    ?.let { file -> Properties().apply { file.inputStream().use { load(it) } } }

android {
    namespace = "com.swadarshan.chakra"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.swadarshan.chakra"
        minSdk = 26
        targetSdk = 36
        versionName = plistValue("CFBundleShortVersionString")
        versionCode = plistValue("CFBundleVersion").toInt()
    }

    signingConfigs {
        if (signing != null) {
            create("release") {
                storeFile = rootProject.file("../" + signing.getProperty("storeFile"))
                storePassword = signing.getProperty("storePassword")
                keyAlias = signing.getProperty("keyAlias")
                keyPassword = signing.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        // Installs beside the released app, whose history it leaves alone.
        debug { applicationIdSuffix = ".debug" }
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets["main"].assets.srcDir(layout.buildDirectory.dir("generated/web"))
}

kotlin {
    compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
}

dependencies {
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("androidx.core:core-ktx:1.13.1")
    // Signing in with a Google account of the phone's; the second serves Android 13 and older.
    implementation("androidx.credentials:credentials:1.6.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.6.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.2.0")
}

// The website as scripts/build-web.mjs builds it, bundled so practice works offline from the first launch.
// account.js has sync-state.js built in; the pictures left out are for links and home screens.
val bundleWebsite by tasks.registering(Sync::class) {
    val site = rootProject.file("../.web-build")
    doFirst {
        check(site.resolve("index.html").isFile) { "Build the website first: node scripts/build-web.mjs" }
    }
    from(site) {
        exclude("404.html", "sync-state.js", "images/social.jpg", "images/apple-touch-icon.png")
    }
    into(layout.buildDirectory.dir("generated/web/www"))
}
tasks.named("preBuild") { dependsOn(bundleWebsite) }
