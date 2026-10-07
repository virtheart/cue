import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 个推通道的 Dart 侧：把原生那层（`GetuiChannel.kt`）的 CID 与推送事件读出来。
///
/// 这一版只负责"看得见"：CID 到了、通知到了、通知被点了，各打一行日志。
/// 业务分发（点通知跳进哪个会话）等消息侧真的开始发推送时再接进来。
abstract final class AppPush {
  static const MethodChannel _channel = MethodChannel(
    'com.virtheart.palink/getui',
  );

  /// 挂上事件回调并读一次 CID。调用方不等它：注册是异步的，首帧不该压在网络上。
  static Future<void> start() async {
    // iOS 那侧还没接：要引 GTSDK（CocoaPods）并在 Xcode 里开 Push Notifications 能力，
    // 这台机器上没有 Xcode，改了也验不了。不先挡掉的话，iOS 上 invokeMethod 会抛
    // MissingPluginException，把启动流程一起带崩。
    if (!Platform.isAndroid) {
      debugPrint('个推：iOS 尚未接入，跳过');
      return;
    }
    _channel.setMethodCallHandler(_onEvent);
    // 启动这一刻多半还没注册完，拿到空串是正常的；真正的证据是回调里那条 onClientId。
    final clientId = await _channel.invokeMethod<String>('getClientId');
    final sdkVersion = await _channel.invokeMethod<String>('sdkVersion');
    debugPrint('个推 启动时 CID=${clientId ?? ''} SDK=${sdkVersion ?? ''}');
  }

  static Future<void> _onEvent(MethodCall call) async {
    debugPrint('个推 ${call.method} ${call.arguments}');
  }
}
