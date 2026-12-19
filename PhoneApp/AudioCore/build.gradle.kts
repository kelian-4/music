import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework

plugins {
    kotlin("multiplatform") version "2.4.10"
    kotlin("plugin.serialization") version "2.4.10"
}

kotlin {
    val framework = XCFramework("AmberAudioCore")
    listOf(iosArm64(), iosSimulatorArm64()).forEach { target ->
        target.binaries.framework {
            baseName = "AmberAudioCore"
            isStatic = true
            framework.add(this)
        }
    }
    sourceSets {
        commonMain.dependencies {

            implementation("com.github.MetrolistGroup.innertubex:innertubex:v0.7.0")

            implementation("io.github.dokar3:quickjs-kt:1.0.16")
            implementation("io.ktor:ktor-client-darwin:3.5.2")
            implementation("io.ktor:ktor-client-content-negotiation:3.5.2")
            implementation("io.ktor:ktor-serialization-kotlinx-json:3.5.2")
            implementation("com.squareup.okio:okio:3.17.0")
        }
    }
}
