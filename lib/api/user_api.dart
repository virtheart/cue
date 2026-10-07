import '../models/user.dart';
import '../network/http.dart';

/// `/user/profile` 端点：当前登录用户读、改自己的资料。
class UserApi {
  const UserApi(this._http);

  final Http _http;

  /// GET 与 PUT 共用，端点字符串只在这一处。
  static const _profile = '/user/profile';

  /// 身份由后端从会话取，不接受入参。
  Future<User> profile() => _http.get(
    _profile,
    decode: (data) => User.fromJson(data as Map<String, dynamic>),
  );

  /// 换头像：传的是 `POST /file/upload` 拿到的 key，响应是展开好 URL 的最新资料。
  Future<User> updateProfile({required String avatarKey}) => _http.put(
    _profile,
    body: {'avatar': avatarKey},
    decode: (data) => User.fromJson(data as Map<String, dynamic>),
  );
}
