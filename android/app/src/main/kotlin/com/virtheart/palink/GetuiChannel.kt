package com.virtheart.palink

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.igexin.sdk.PushManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 个推 ↔ Flutter 的那根线（我们自己写的通道，不用 getuiflut，理由见 `app/build.gradle.kts`）。
 *
 * 引擎句柄允许为空：`GetuiIntentService` 的回调可能来得比第一帧还早（冷启动首推），
 * 那时 Dart 侧还没有接收者。这时候不丢事件——每条都先落 Logcat，
 * `adb logcat -s PalinkGetui` 里始终看得见 CID 和每一条推送。
 */
object GetuiChannel {
    private const val TAG = "PalinkGetui"
    private const val NAME = "com.virtheart.palink/getui"

    private val mainHandler = Handler(Looper.getMainLooper())

    private var channel: MethodChannel? = null

    /** 引擎建好时接上。存的是 applicationContext：这个句柄的寿命比 Activity 长。 */
    fun attach(messenger: BinaryMessenger, context: Context) {
        val appContext = context.applicationContext
        channel = MethodChannel(messenger, NAME).also {
            it.setMethodCallHandler(GetuiCallHandler(appContext))
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /**
     * SDK 事件转给 Dart。
     *
     * 回调跑在 `GTIntentService`（一个 IntentService）的工作线程上，
     * 而 MethodChannel 只认平台主线程，所以这里必须 post 过去。
     */
    fun emit(method: String, payload: Map<String, Any?>) {
        Log.i(TAG, "$method $payload")
        val sink = channel ?: return
        mainHandler.post { sink.invokeMethod(method, payload) }
    }
}

private class GetuiCallHandler(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val push = PushManager.getInstance()
        when (call.method) {
            // 注意是 getClientid（小写 d），个推的 Java 签名就是这样。
            "getClientId" -> result.success(push.getClientid(context))
            "sdkVersion" -> result.success(push.getVersion(context))
            else -> result.notImplemented()
        }
    }
}
