import 'package:flutter/foundation.dart' show kReleaseMode, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;

/// 运行期环境。值来自项目根的 `.env`（打进包内资源），不在启动命令里传，也不在源码里落第二份。
abstract final class Env {
  static const _file = '.env';
  static Map<String, String> _values = const {};

  /// 启动时读一次，`main.dart` 在 runApp 前 await。
  static Future<void> load() async =>
      _values = _parse(await rootBundle.loadString(_file));

  /// 后端根地址，**按构建模式选键**：release 用 `API_BASE_URL_RELEASE`（正式域名），
  /// debug/profile 用 `API_BASE_URL`（本机/局域网地址，Android 模拟器里 localhost 指向模拟器自身，
  /// 所以那一档要填 `http://10.0.2.2:9999`，真机填局域网 IP）。两个键都在同一个 `.env` 里——
  /// 不进启动命令、不落第二份源码，选哪份由这里这唯一一行决定。
  static String get apiBaseUrl =>
      apiBaseUrlFrom(_values, release: kReleaseMode);

  /// 选择逻辑抽出来是为了能测：`kReleaseMode` 是编译期常量，单测里永远为 false，
  /// 不把这段抽出来，release 那半就永远没人钉——而它恰恰是发版日最不能错的一行。
  ///
  /// @param values `.env` 解析结果
  /// @param release 是否 release 构建
  /// @return 对应档位的根地址；缺键抛 [StateError]（与其余键同一口径）
  @visibleForTesting
  static String apiBaseUrlFrom(
    Map<String, String> values, {
    required bool release,
  }) => _requireFrom(values, release ? 'API_BASE_URL_RELEASE' : 'API_BASE_URL');

  /// 请求超时（PRD §7.6：移动端 5s）。
  static const requestTimeout = Duration(seconds: 5);

  // 个推的三个客户端标识：随包发布，不是秘密；Master Secret 只活在服务端。
  static String get getuiAppId => _require('GETUI_APP_ID');

  static String get getuiAppKey => _require('GETUI_APP_KEY');

  static String get getuiAppSecret => _require('GETUI_APP_SECRET');

  static String _require(String key) => _requireFrom(_values, key);

  static String _requireFrom(Map<String, String> values, String key) {
    final value = values[key];
    if (value == null || value.isEmpty) {
      throw StateError('$_file 里缺少 $key');
    }
    return value;
  }

  /// `KEY=VALUE`，一行一条；空行与 `#` 开头的注释行忽略。
  static Map<String, String> _parse(String source) {
    final result = <String, String>{};
    for (final line in source.split('\n')) {
      final text = line.trim();
      if (text.isEmpty || text.startsWith('#')) continue;
      final split = text.indexOf('=');
      if (split <= 0) continue;
      result[text.substring(0, split).trim()] = text
          .substring(split + 1)
          .trim();
    }
    return result;
  }
}
