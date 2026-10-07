import 'dart:ui';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

/// 本机偏好：主题档 + 界面语言。与 `token_storage.dart` 分开——一个是账号态，一个是设备偏好。
///
/// 分开不是为了好看：退出登录该清的是 token，不该把人选了很久的主题一起抹掉。
abstract final class SettingsStorage {
  static const _themeKey = 'theme_mode';
  static const _localeKey = 'locale';

  static Future<Settings> read() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      themeMode: _theme(prefs.getString(_themeKey)),
      locale: _locale(prefs.getString(_localeKey)),
    );
  }

  static Future<void> saveTheme(ThemeMode mode) async =>
      (await SharedPreferences.getInstance()).setString(_themeKey, mode.name);

  static Future<void> saveLocale(Locale locale) async =>
      (await SharedPreferences.getInstance()).setString(
        _localeKey,
        locale.languageCode,
      );

  /// 认不出来的值一律回**产品默认档（深色）**，不给界面留"半设置"状态。
  ///
  /// 存坏一个 key（手工改过本机数据、版本回退、将来加第四档）时，
  /// 与其让界面挂着一个既不亮也不暗的未知档，不如回落到用户没选过时本来就会看到的那一档。
  ///
  /// "没存过"和"选了跟随系统"必须是两个值，所以这里分两支写清楚：
  /// - `'system'` 是用户在设置页**选中**的一个档位，读回来还是 `ThemeMode.system`；
  /// - `null`（从来没选过）回的是默认档 `dark`，不是 `system`。
  ///
  /// 默认档为什么落在存储层而不是 provider：`main.dart` 每次启动都注一份**非 null** 的
  /// `Settings` 进来，provider 那句 `?? ThemeMode.dark` 在生产里根本不参与决策——
  /// 只写在那里的话，全新安装会跟着系统走，浅色手机上第一屏就是米白，正好和
  /// 「PA联界 的主视觉就是暖黑底」相反。
  static ThemeMode _theme(String? name) => switch (name) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };

  /// 语言同理：只认支持表里有的那两个码，其余（包括空串和 `zh_CN` 这种带区域的写法）回中文。
  static Locale _locale(String? code) =>
      code == 'en' ? const Locale('en') : const Locale('zh');
}

typedef Settings = ({ThemeMode themeMode, Locale locale});
