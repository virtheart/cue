import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app.dart';
import 'config/env.dart';
import 'providers/app_providers.dart';
import 'providers/settings_providers.dart';
import 'push/getui.dart';
import 'routes.dart';
import 'storage/settings_storage.dart';
import 'storage/token_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先读 .env，再预热玻璃着色器，避免首帧白闪。
  await Env.load();
  await LiquidGlassWidgets.initialize();

  // 先读回上次的 token，再决定首屏是首页还是登录页。
  // 偏好（主题档 + 语言）是另一次读盘，但同样要在第一帧之前定下来：晚一步界面就会先按默认档
  // 画一帧，再跳成用户实际选的那档。
  final storedToken = await TokenStorage.read();
  final storedSettings = await SettingsStorage.read();

  // 个推通道：注册是异步的（CID 要等 SDK 跟服务端握完），不该挡第一帧，所以不 await。
  // 拿没拿到 CID 看日志里那句「个推 CID=」。
  unawaited(AppPush.start());

  runApp(
    ProviderScope(
      overrides: [
        storedTokenProvider.overrideWithValue(storedToken),
        storedSettingsProvider.overrideWithValue(storedSettings),
      ],
      child: LiquidGlassWidgets.wrap(
        brightnessResolver: Theme.maybeBrightnessOf,
        child: PalinkApp(
          router: createAppRouter(
            initialLocation: storedToken == null
                ? RoutePath.login
                : RoutePath.agents,
          ),
        ),
      ),
    ),
  );
}
