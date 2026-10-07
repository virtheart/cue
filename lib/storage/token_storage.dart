import 'package:shared_preferences/shared_preferences.dart';

/// 会话 token 的本地读写。碰存储的只有两处：这里管 token（账号态），
/// `settings_storage.dart` 管主题与语言（设备偏好）——退出登录清的是前者。
///
/// 当前介质是 shared_preferences（明文）；要换加密存储只改这个文件。
abstract final class TokenStorage {
  static const _key = 'sa_token';

  static Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  static Future<void> save(String token) async =>
      (await SharedPreferences.getInstance()).setString(_key, token);

  static Future<void> delete() async =>
      (await SharedPreferences.getInstance()).remove(_key);
}
