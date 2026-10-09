/// 当前用户资料，字段名与后端响应 `UserVO` 一致（`GET /user/profile`）。
///
/// 只建模移动端要显示的字段：响应形状 `UserVO` 里没有 password/deleted（不外露是 VO 的职责，
/// 不靠实体的 `@JsonIgnore`），status/createTime/updateTime 虽然在响应里，界面用不到，
/// 跟着建出来就是永远读不到的死字段。
class User {
  const User({
    required this.id,
    required this.username,
    this.nickname,
    this.avatar,
    this.avatarKey,
    this.email,
    this.phone,
    this.lastLoginTime,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: (json['id'] as num).toInt(),
    username: json['username'] as String? ?? '',
    nickname: json['nickname'] as String?,
    avatar: json['avatar'] as String?,
    avatarKey: json['avatarKey'] as String?,
    email: json['email'] as String?,
    phone: json['phone'] as String?,
    // 后端 LocalDateTime 由 Jackson 序列化成 ISO-8601 字符串。
    lastLoginTime: DateTime.tryParse(json['lastLoginTime'] as String? ?? ''),
  );

  final int id;
  final String username;
  final String? nickname;

  /// 显示用的头像直链：桶是私有的，这是一条带时效的签名地址，**每次响应都不一样**。
  /// 只拿去画图，别存、别当缓存键——稳定的那份是 [avatarKey]。
  final String? avatar;

  /// 头像的对象 key（`users/1/202610/abc.png`）：与 [avatar] 指同一张图，但不随签名变，
  /// 是磁盘缓存的键。没头像时两者一起为空，界面走那块色块。
  final String? avatarKey;

  final String? email;
  final String? phone;
  final DateTime? lastLoginTime;
}
