import '../models/login_vo.dart';
import '../network/http.dart';

/// `/auth/*` 端点。
class AuthApi {
  const AuthApi(this._http);

  final Http _http;

  /// 登录并换取会话 token。账号或密码不对时后端返回非 200，由 [Http] 转成 [Failure]。
  Future<LoginVo> login({required String username, required String password}) =>
      _http.post(
        '/auth/login',
        body: {'username': username, 'password': password},
        decode: LoginVo.fromJson,
      );
}
