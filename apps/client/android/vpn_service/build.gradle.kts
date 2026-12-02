// ydcway vpn_service — Android 系统层（ADR-002：Kotlin 以 Gradle 子工程挂在 Flutter 工程内）
// Stage 0 只做 VpnService 生命周期验证（NW-005），不做引擎集成。
plugins {
    id("com.android.library")
}

android {
    namespace = "com.aiydc.ydcway.vpn"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // NW-009：mihomo 内嵌库（gomobile bind 产物，GPL-3.0）。
    // 库模块只做编译引用；AAR 的类与 .so 由 app 模块打包进 APK
    // （AGP 不允许 library 模块直接打包本地 .aar）。
    compileOnly(files("libs/ydcway_core.aar"))
}
