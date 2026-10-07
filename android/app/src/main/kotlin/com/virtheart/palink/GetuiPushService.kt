package com.virtheart.palink

import com.igexin.sdk.PushService

/**
 * 个推要求的后台承载服务。清单里必须带 `android:process=":pushservice"`，
 * 少了这一条 SDK 的保活进程就不成立（它跑在自己的进程里，不占界面那侧）。
 */
class GetuiPushService : PushService()
