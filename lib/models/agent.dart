/// 一个智能体，字段名与后端响应 `AgentVO` 一致（来自 `GET /agent/page` 的 records）。
///
/// `userId` 不在响应里：归属是服务层做数据隔离用的内部条件，递到客户端只是多一个
/// 能被拿去填别的请求的参数。`toolsAllow`/`toolsDeny` 界面用不到，按 `user.dart` 的做法
/// 不建模，免得留下永远读不出来的死字段。
class Agent {
  const Agent({
    required this.id,
    required this.name,
    required this.avatars,
    required this.avatarKeys,
    required this.status,
    this.systemPrompt,
    this.createTime,
    this.updateTime,
  });

  factory Agent.fromJson(Map<String, dynamic> json) {
    final avatar = json['avatar'] as String?;
    final hasAvatar = avatar != null && avatar.isNotEmpty;
    return Agent(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      // 单智能体只有一个头像；群组接口上线后这里换成成员头像集合。
      avatars: hasAvatar ? [avatar] : const [],
      // 与 avatars 同长同序：后端只在有头像时才有 key，没给就补一个空串占位，
      // 不然两个列表会错位——下标 i 必须始终指着同一个头像。
      avatarKeys: hasAvatar ? [json['avatarKey'] as String? ?? ''] : const [],
      systemPrompt: json['systemPrompt'] as String?,
      status: json['status'] as String? ?? 'CREATED',
      createTime: _time(json['createTime']),
      updateTime: _time(json['updateTime']),
    );
  }

  final int id;
  final String name;

  /// 头像资源（后端给的是带时效的签名直链，每次响应都不同）。一个 = 单个智能体；多个 = 群组会话。
  final List<String> avatars;

  /// 与 [avatars] 一一对齐的对象 key：画图时当磁盘缓存的键（见 `AppImage`），空串 = 后端没给。
  final List<String> avatarKeys;

  final String status;

  /// 角色设定。会话接口上线前，列表第二行借它当摘要。
  final String? systemPrompt;

  final DateTime? createTime;
  final DateTime? updateTime;

  bool get isGroup => avatars.length > 1;

  /// 列表右侧的时间取最近一次改动；老数据没有 updateTime 时退回创建时间。
  DateTime? get lastActiveAt => updateTime ?? createTime;

  /// 后端 LocalDateTime 序列化成不带时区的 ISO-8601 字符串，按本机时间理解。
  static DateTime? _time(Object? value) =>
      value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;
}
