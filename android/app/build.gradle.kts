import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 构建期要进 manifest 的配置只落一份：项目根 `.env`（运行时 Dart 侧 `Env` 读的是同一份文件）。
// 在这里再写一遍字面量的话，换应用要改两处，漏一处就是"manifest 与运行时各拿一个值"，
// 而 SDK 只照 manifest 注册——症状是 CID 静默归属到另一个应用，最难查。
val buildEnv: Map<String, String> = run {
    val file = rootProject.file("../.env")
    if (!file.exists()) return@run emptyMap()
    file.readLines().mapNotNull { line ->
        val text = line.trim()
        if (text.isEmpty() || text.startsWith("#")) return@mapNotNull null
        val split = text.indexOf('=')
        if (split <= 0) return@mapNotNull null
        text.substring(0, split).trim() to text.substring(split + 1).trim()
    }.toMap()
}

fun env(key: String): String = buildEnv[key].orEmpty()

val getuiAppId: String = env("GETUI_APP_ID").ifEmpty {
    error("cue/.env 里没有 GETUI_APP_ID，AndroidManifest 的 GETUI_APPID 占位无处可取")
}

// release 的签名密钥不入库：`android/key.properties` 只在 owner 本机（已在 .gitignore 里）。
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.virtheart.palink"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.virtheart.palink"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // 个推 SDK 从 manifest 读这些占位。GETUI_APPID / GETUI_APP_ID 两个键都要给：
        // gtsdk 与 gtc 各引一个，少一个会在运行期报 appid 为空。
        manifestPlaceholders.putAll(
            mapOf(
                "GETUI_APPID" to getuiAppId,
                "GETUI_APP_ID" to getuiAppId,
                // 小米通道的两个键来自小米开放平台（注册应用后才有）。留空时 xmp 那层
                // 只是拿不到凭据、注册不上小米通道，个推自有通道照旧可用。
                "XIAOMI_APP_ID" to env("XIAOMI_APP_ID"),
                "XIAOMI_APP_KEY" to env("XIAOMI_APP_KEY"),
                // 其余厂商通道同一条规则：键名先占好，值等各家开放平台注册完写进 .env，
                // 没有对应通道包时这些占位不会被引用。
                "HUAWEI_APP_ID" to env("HUAWEI_APP_ID"),
                "MEIZU_APP_ID" to env("MEIZU_APP_ID"),
                "MEIZU_APP_KEY" to env("MEIZU_APP_KEY"),
                "OPPO_APP_KEY" to env("OPPO_APP_KEY"),
                "OPPO_APP_SECRET" to env("OPPO_APP_SECRET"),
                "VIVO_APP_ID" to env("VIVO_APP_ID"),
                "VIVO_APP_KEY" to env("VIVO_APP_KEY"),
            ),
        )
    }

    signingConfigs {
        // 一把钥匙管两个变体：小米/个推后台认应用认的是"包名 + 签名"，debug 与 release
        // 用同一把，debug 包才收得到厂商通道的推送，测完不必再出一次 release。
        create("palink") {
            // 没有 key.properties 时这里什么都不设，打包会被 AGP 拦下并报
            // SigningConfig "palink" is missing required property "storeFile"。这比悄悄拿
            // 默认 debug 钥匙签出一个"小米后台认不到"的包好。
            if (keystoreProperties.getProperty("storeFile") != null) {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("palink")
        }
        release {
            signingConfig = signingConfigs.getByName("palink")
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

// 不用 getuiflut 那个包装层：它最新只到 0.2.41（4 个月前），android/build.gradle 里还在调
// Gradle 9 已删除的 jcenter()，加上就整棵 Android 构建编不过。个推的 SDK 本体（下面这两个构件）
// 是支持新工具链的，落后的只是那个 Flutter 插件，所以通道自己写：见 GetuiChannel.kt。
// 版本照个推官方 Android Studio 接入文档，且已在 mvn.getui.com 上核对存在（3.3.16.0 / 3.3.3.0）。
dependencies {
    implementation("com.getui:gtsdk:3.3.16.0") // 个推 SDK
    implementation("com.getui:gtc:3.3.3.0") // 个推核心组件
    // 小米（HyperOS）通道：App 被杀掉后靠它收通知。它的 Gradle 元数据里零外部依赖
    // （小米的类打在 AAR 内），所以不需要再引一家仓库。凭据是上面那两个 XIAOMI_* 占位，
    // 没填之前这层只是注册不上小米通道，个推自有通道照旧。
    implementation("com.getui.opt:xmp:3.3.8")
}
