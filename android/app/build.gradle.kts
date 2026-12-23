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
}

// The website as scripts/build-web.mjs builds it, bundled so practice works offline from the first launch.
// Account sync stays off until Android sign-in is set up, so its configuration and code are left out.
val bundleWebsite by tasks.registering(Sync::class) {
    val site = rootProject.file("../.web-build")
    doFirst {
        check(site.resolve("index.html").isFile) { "Build the website first: node scripts/build-web.mjs" }
    }
    from(site) {
        exclude("404.html", "auth-config.json", "account.js", "sync-state.js",
            "images/social.jpg", "images/google-sign-in.png", "images/apple-touch-icon.png")
    }
    from("web")
    into(layout.buildDirectory.dir("generated/web/www"))
}
tasks.named("preBuild") { dependsOn(bundleWebsite) }
