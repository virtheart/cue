/// 一次用量聚合结果，字段与后端 `UsageTokensVO` 一致（`GET /usage/tokens`）。
///
/// 所有合计都是非负整数：库里 token 列可以为空（"没报"与"报了 0"是两回事），
/// 后端出口一律把空折成 0，客户端不再拿 null 当占位画。
class UsageStats {
  const UsageStats({
    required this.total,
    required this.input,
    required this.output,
    required this.cached,
    required this.calls,
    required this.agents,
  });

  factory UsageStats.fromJson(Map<String, dynamic> json) => UsageStats(
    total: (json['total'] as num?)?.toInt() ?? 0,
    input: (json['input'] as num?)?.toInt() ?? 0,
    output: (json['output'] as num?)?.toInt() ?? 0,
    cached: (json['cached'] as num?)?.toInt() ?? 0,
    calls: (json['calls'] as num?)?.toInt() ?? 0,
    agents: (json['agents'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(UsageAgentStat.fromJson)
        .toList(),
  );

  /// 总 token：SUM(total_tokens)，不从 input + output 重算——个别行 total 为空而
  /// input/output 有值时两者会不等，这里与账一致，不与算式一致。
  final int total;

  final int input;

  final int output;

  /// 命中缓存的输入 token：是 input 的子集，不参与相加。
  final int cached;

  /// 模型调用次数。
  final int calls;

  /// 按智能体拆分，顺序即后端给的 total 降序，客户端不自己排。
  final List<UsageAgentStat> agents;
}

/// 按智能体拆分的用量行，字段与后端 `UsageAgentVO` 一致。名字与头像由后端补齐。
class UsageAgentStat {
  const UsageAgentStat({
    required this.agentId,
    this.name,
    this.avatar,
    this.avatarKey,
    required this.total,
    required this.input,
    required this.output,
    required this.calls,
  });

  factory UsageAgentStat.fromJson(Map<String, dynamic> json) => UsageAgentStat(
    agentId: (json['agentId'] as num?)?.toInt() ?? 0,
    name: json['name'] as String?,
    avatar: json['avatar'] as String?,
    avatarKey: json['avatarKey'] as String?,
    total: (json['total'] as num?)?.toInt() ?? 0,
    input: (json['input'] as num?)?.toInt() ?? 0,
    output: (json['output'] as num?)?.toInt() ?? 0,
    calls: (json['calls'] as num?)?.toInt() ?? 0,
  );

  final int agentId;
  final String? name;

  /// 带时效的签名直链，与 [avatarKey] 成对——只画不缓存时也得把 key 一起传下去。
  final String? avatar;

  /// 头像的对象 key：磁盘缓存的键（见 `AppImage`）。
  final String? avatarKey;
  final int total;
  final int input;
  final int output;
  final int calls;
}

/// 统计范围：wire 值就是 `/usage/tokens` 的 `range` 参数，端上不另设一套编码。
enum UsageRange {
  today('today'),
  sevenDays('7d'),
  all('all');

  const UsageRange(this.wire);

  final String wire;
}
