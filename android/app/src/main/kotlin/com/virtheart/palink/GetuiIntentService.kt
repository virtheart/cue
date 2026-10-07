package com.virtheart.palink

import android.content.Context
import com.igexin.sdk.GTIntentService
import com.igexin.sdk.message.GTNotificationMessage
import com.igexin.sdk.message.GTTransmitMessage

/**
 * 个推事件的出口：SDK 的回调都落在这里，再转成 Dart 侧的 `on*` 事件。
 *
 * 这一版只做"看得见"——CID、透传、通知到达/点击各转一条，不做业务分发
 * （点通知该跳进哪个会话，等消息侧真的发推送时再接进来）。
 *
 * 生效要两处配合：清单里注册这个 service，以及 `PalinkApplication` 里那次 `initialize`。
 * 缺任何一处的症状都一样——CID 永远不来，所以先查这两处。
 */
class GetuiIntentService : GTIntentService() {

    override fun onReceiveClientId(context: Context, clientid: String?) {
        GetuiChannel.emit("onClientId", mapOf("clientId" to clientid))
    }

    override fun onReceiveMessageData(context: Context, msg: GTTransmitMessage?) {
        GetuiChannel.emit(
            "onPayload",
            mapOf(
                "taskId" to msg?.taskId,
                "messageId" to msg?.messageId,
                // 透传的正文是字节数组，内容格式由发的那一侧定，这里不猜。
                "payload" to msg?.payload?.let { String(it) },
            ),
        )
    }

    override fun onReceiveOnlineState(context: Context, online: Boolean) {
        GetuiChannel.emit("onOnlineState", mapOf("online" to online))
    }

    override fun onNotificationMessageArrived(
        context: Context,
        message: GTNotificationMessage?,
    ) {
        GetuiChannel.emit("onNotificationArrived", notification(message))
    }

    override fun onNotificationMessageClicked(
        context: Context,
        message: GTNotificationMessage?,
    ) {
        GetuiChannel.emit("onNotificationClicked", notification(message))
    }

    /**
     * `payload` / `intentUri` 在**厂商通道**（小米、华为那几条）来的消息上通常是空的，
     * 只有个推自有通道才有——所以这两条正好是"这条通知到底走的哪条路"的现场证据。
     */
    private fun notification(message: GTNotificationMessage?) = mapOf(
        "taskId" to message?.taskId,
        "messageId" to message?.messageId,
        "title" to message?.title,
        "content" to message?.content,
        "payload" to message?.payload,
        "intentUri" to message?.intentUri,
    )
}
