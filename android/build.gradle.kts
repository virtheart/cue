allprojects {
    repositories {
        google()
        mavenCentral()
        // 个推的 Android 构件只发在它自己的仓库（com.getui:gtsdk / gtc），Maven Central 上没有。
        // 这是一条出网依赖：这个仓库不可达时构建会挂在解析阶段，见 docs/brand-palink.md 的个推小节。
        maven { url = uri("https://mvn.getui.com/nexus/content/repositories/releases/") }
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
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
