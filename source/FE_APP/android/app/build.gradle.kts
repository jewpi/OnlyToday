import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// 릴리스 서명
//
// 서명 재료를 두 경로에서 찾는다. 어느 쪽도 git 에 들어가지 않는다.
//   1) android/key.properties   개발자 노트북 (.gitignore 처리됨)
//   2) 환경변수                 GitLab CI (Settings > CI/CD > Variables)
//
// 둘 다 없으면 디버그 키로 서명한다. 빌드는 되지만 서명 지문이 달라서
// 카카오/구글 로그인이 거부되므로 경고를 크게 남긴다.
// ---------------------------------------------------------------------------
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun signingValue(propKey: String, envKey: String): String? =
    keystoreProperties.getProperty(propKey) ?: System.getenv(envKey)

val ksPath     = signingValue("storeFile", "ANDROID_KEYSTORE_PATH")
val ksPassword = signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD")
val ksAlias    = signingValue("keyAlias", "ANDROID_KEY_ALIAS")
val ksKeyPass  = signingValue("keyPassword", "ANDROID_KEY_PASSWORD")

val hasReleaseSigning =
    listOf(ksPath, ksPassword, ksAlias, ksKeyPass).all { !it.isNullOrBlank() }

// 디버그 서명 APK가 배포되면 기존 설치본과 서명이 달라져 업데이트가 끊긴다.
// release 작업은 정식 키가 있을 때만 허용한다.
val releaseRequested = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true)
}
if (releaseRequested && !hasReleaseSigning) {
    throw GradleException("릴리스 서명 재료가 없습니다. 키스토어 설정을 확인하세요.")
}

// 카카오 네이티브 앱 키. secrets.json 을 먼저 보고 없으면 환경변수를 본다.
// Flutter 의 --dart-define 은 Dart 코드에만 닿아서, 매니페스트용으로 따로 읽는다.
val secretsFile = rootProject.file("secrets.json")
val kakaoNativeAppKey: String? = run {
    val fromEnv = System.getenv("KAKAO_NATIVE_APP_KEY")
    if (!fromEnv.isNullOrBlank()) return@run fromEnv
    if (!secretsFile.exists()) return@run null

    // JSON 라이브러리를 끌어오지 않으려고 따옴표 사이만 직접 집어낸다.
    // 키가 하나뿐인 작은 파일이라 이 정도면 충분하다.
    val text = secretsFile.readText()
    val marker = "\"KAKAO_NATIVE_APP_KEY\""
    val at = text.indexOf(marker)
    if (at < 0) return@run null
    val colon = text.indexOf(':', at + marker.length)
    if (colon < 0) return@run null
    val open = text.indexOf('"', colon + 1)
    if (open < 0) return@run null
    val close = text.indexOf('"', open + 1)
    if (close < 0) return@run null

    text.substring(open + 1, close).takeIf { it.isNotBlank() }
}

android {
    namespace = "com.ssafy.onlytoday"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // 앱의 영구 신원. 카카오/구글 콘솔 등록이 이 값 + 서명 지문 조합이라
        // 등록한 뒤에는 바꿀 수 없다(바꾸면 전부 재등록).
        applicationId = "com.ssafy.onlytoday"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. CI 는 --build-number 로 덮어쓴다.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // 카카오 리다이렉트 스킴에 쓰는 네이티브 앱 키.
        // 매니페스트에 직접 적지 않고, 서명 재료와 같은 경로로 주입한다.
        //   1) android/secrets.json  개발자 노트북 (.gitignore 처리됨)
        //   2) 환경변수              GitLab CI 변수
        // 없으면 빈 값으로 두고, 앱은 카카오 버튼을 그리지 않는다.
        manifestPlaceholders["KAKAO_NATIVE_APP_KEY"] = kakaoNativeAppKey ?: ""
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                // key.properties 의 상대경로는 android/ 기준으로 해석한다.
                storeFile = rootProject.file(ksPath!!)
                storePassword = ksPassword
                keyAlias = ksAlias
                keyPassword = ksKeyPass
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "\n" +
                    "############################################################\n" +
                    "  릴리스 서명 재료가 없어 디버그 키로 서명합니다.\n" +
                    "  이 APK 로는 카카오/구글 로그인이 동작하지 않습니다.\n" +
                    "  android/key.properties 를 만드세요 (key.properties.example 참고)\n" +
                    "############################################################\n"
                )
                signingConfigs.getByName("debug")
            }

            // R8 은 릴리스에서 기본으로 돈다. 카카오 지도는 네이티브가 자바
            // 클래스를 이름으로 찾아서(JNI), 규칙이 없으면 지워진 클래스를
            // 찾다가 앱이 죽는다. proguard-rules.pro 에서 보존한다.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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
