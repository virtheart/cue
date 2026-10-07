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
    required this.status,
    this.systemPrompt,
    this.createTime,
    this.updateTime,
  });

  factory Agent.fromJson(Map<String, dynamic> json) {
    final avatar = json['avatar'] as String?;
    return Agent(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      // 单智能体只有一个头像；群组接口上线后这里换成成员头像集合。
      avatars: avatar == null || avatar.isEmpty ? const [] : [avatar],
      systemPrompt: json['systemPrompt'] as String?,
      status: json['status'] as String? ?? 'CREATED',
      createTime: _time(json['createTime']),
      updateTime: _time(json['updateTime']),
    );
  }

  final int id;
  final String name;

  /// 头像资源（后端给的是 RustFS 公网直链）。一个 = 单个智能体；多个 = 群组会话。
  final List<String> avatars;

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
