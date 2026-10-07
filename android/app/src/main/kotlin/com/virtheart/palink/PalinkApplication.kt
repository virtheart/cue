package com.virtheart.palink

import com.igexin.sdk.PushManager
import io.flutter.app.FlutterApplication

/**
 * 应用的进程入口：把个推 SDK 在进程一起来时就拉起来。
 *
 * 用 `FlutterApplication` 而不是裸 `Application` —— Flutter 模板的清单里 `${applicationName}`
 * 指的就是它，换掉会把 Activity 生命周期里的引擎预热一起换没。
 */
class PalinkApplication : FlutterApplication() {
    override fun onCreate() {
        super.onCreate()
        val push = PushManager.getInstance()
        push.preInit(this)
        // 个推的合规口径是"取得隐私政策同意之后再 initialize"。现在只有 owner 自己的设备在用，
        // 先按启动即初始化接；上架前这一句要挪到隐私弹窗之后，否则过不了应用市场的首检。
        push.initialize(this, GetuiPushService::class.java)
    }
}
