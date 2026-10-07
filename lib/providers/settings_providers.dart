import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/settings_storage.dart';

/// 启动时从本地读到的偏好，由 `main.dart` 覆盖。没覆盖时取默认（深色 + 中文）。
///
/// 形状照 `storedTokenProvider`：偏好必须在第一帧之前就定下来，
/// 所以是"main() 先读盘、再把结果注进来"，而不是让 provider 自己去 await 存储——
/// 后者会让界面先按默认档画一帧，再跳成用户实际选的那档。
final storedSettingsProvider = Provider<Settings?>((ref) => null);

/// 主题档。默认深色：PA联界 的主视觉就是暖黑底。
///
/// "没选过"这一档由**存储层**定成深色（见 `SettingsStorage._theme`），不是这里：
/// `main.dart` 每次启动都注一份非 null 的 `Settings` 进来，所以真机上永远走的是
/// 读回来的那个值。下面那句 `?? ThemeMode.dark` 只在没人覆盖 `storedSettingsProvider`
/// 时生效（测试容器、或忘记注的兜底），它保证的是"这条链断掉也还是深色"。
///
/// "跟随系统"仍然是一个可选项，而且是**被选中**才写盘的值：选了它存下 `'system'`、
/// 读回来还是 `ThemeMode.system`；没选过存的是空、读回来是深色。两者分得开，
/// 用户的选择才不会被静默改回去。
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() =>
      ref.read(storedSettingsProvider)?.themeMode ?? ThemeMode.dark;

  /// 切档即落盘：这一档是设备偏好，不该只活在内存里到进程结束。
  void select(ThemeMode mode) {
    state = mode;
    // 故意不等：界面已经切过去了，一次本机写盘不该挡在那前面。
    unawaited(SettingsStorage.saveTheme(mode));
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// 界面语言。原先只在内存里、重启回 zh，现在与主题一样持久化。
///
/// 它原来自己占一个 provider 文件：两边都是"设备偏好"，读写同一份存储、同一套启动预读，
/// 拆成两个文件只会让"加一项偏好要改几处"变成一个长期问题。
class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() =>
      ref.read(storedSettingsProvider)?.locale ?? const Locale('zh');

  void select(Locale locale) {
    state = locale;
    unawaited(SettingsStorage.saveLocale(locale));
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);
