package com.virtheart.palink

import android.os.Bundle
import android.util.Log
import com.igexin.sdk.PushManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 个推文档要求首个 Activity 也调一次 preInit（幂等，进程里已经调过就是空转）。
        PushManager.getInstance().preInit(this)
        checkGetuiManifest()
    }

    /**
     * 让 SDK 自己检查清单配置。它配了个会抛异常的自检：清单里少一个 meta-data 或 service，
     * 这里就直接点名说缺什么，而不是让人对着"CID 怎么一直不来"猜半天。
     * 只在启动时打一次，不拦界面——配置错了推送就是不通，没什么可"重试"的。
     */
    private fun checkGetuiManifest() {
        try {
            PushManager.getInstance().checkManifest(this)
        } catch (e: Exception) {
            Log.e("PalinkGetui", "个推清单自检未通过：${e.message}", e)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        GetuiChannel.attach(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    override fun onDestroy() {
        GetuiChannel.detach()
        super.onDestroy()
    }
}
