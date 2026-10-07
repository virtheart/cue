import 'user.dart';

/// 登录结果，对应后端 `LoginVO{token, user}`。
class LoginVo {
  const LoginVo({required this.token, required this.user});

  factory LoginVo.fromJson(dynamic json) {
    final data = json as Map<String, dynamic>;
    return LoginVo(
      token: data['token'] as String,
      user: User.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  /// Sa-Token 会话令牌，后续请求原样放进 Authorization 头（无 Bearer 前缀）。
  final String token;
  final User user;
}
