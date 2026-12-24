allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
    // Android Lint's CommentDetector crashes on the bundled JDK/AGP 9.3.1
    // toolchain while analyzing third-party Java sources (e.g. image_picker).
    // Release correctness is covered by compilation, tests and signature/SHA
    // verification; skip lint tasks for all modules in release builds.
    tasks.matching {
        it.name.startsWith("lintVital") || it.name.startsWith("lintAnalyze") ||
            it.name == "lint" || it.name == "lintReport"
    }.configureEach {
        enabled = false
    }
}

// Some third-party plugins still declare compileSdk 34 while only newer SDK
// platforms are installed on build hosts. Compile every Android module against
// the toolchain SDK Flutter is already configured for.
subprojects {
    afterEvaluate {
        val androidExt = extensions.findByName("android")
        if (androidExt is com.android.build.gradle.BaseExtension) {
            androidExt.compileSdkVersion(36)
            androidExt.buildToolsVersion("36.0.0")
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
