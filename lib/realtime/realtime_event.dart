import 'dart:convert';

/// 实时通道事件信封 `{"v":1,"type":…,"data":{…}}` 里除 `v` 之外的两段。
///
/// 解析层不做 type 筛选：未知 type 也照出，由消费方忽略——后端加新事件时老客户端不炸。
class RealtimeEvent {
  const RealtimeEvent({required this.type, required this.data});

  final String type;
  final Map<String, dynamic> data;

  /// `message.created` 的七字段视图；其它 type 拿不到（null）。
  MessageCreatedEvent? get messageCreated =>
      type == MessageCreatedEvent.eventType
      ? MessageCreatedEvent.fromData(data)
      : null;

  /// `message.updated` 的视图；`messageId` 缺或为空时返回 null——改不到东西的事件不该往下传。
  ///
  /// 事件本身照出（解析层不按 type 筛）：这里给 null 只是"这一支没人消费"，不是把信封丢掉。
  MessageUpdatedEvent? get messageUpdated =>
      type == MessageUpdatedEvent.eventType &&
          (data['messageId'] as String?)?.isNotEmpty == true
      ? MessageUpdatedEvent.fromData(data)
      : null;
}

/// `message.created` 的载荷：只叫醒，不承载正文——消费方拿 `conversationId`/`seq` 去 REST 拉增量。
///
/// 字段名与后端冻结契约一一对应；`agentId` 显式 null 时保持 null，其余字段缺省按空值收下。
class MessageCreatedEvent {
  const MessageCreatedEvent({
    required this.conversationId,
    required this.seq,
    required this.agentId,
    required this.senderType,
    required this.type,
    required this.digest,
    required this.lastMessageAt,
  });

  factory MessageCreatedEvent.fromData(Map<String, dynamic> data) =>
      MessageCreatedEvent(
        conversationId: data['conversationId'] as String? ?? '',
        seq: (data['seq'] as num?)?.toInt() ?? 0,
        agentId: (data['agentId'] as num?)?.toInt(),
        senderType: data['senderType'] as String? ?? 'USER',
        type: data['type'] as String? ?? '',
        digest: data['digest'] as String? ?? '',
        lastMessageAt: (data['lastMessageAt'] as num?)?.toInt() ?? 0,
      );

  /// 信封上的事件名；[RealtimeEvent.messageCreated] 用它分派。
  static const eventType = 'message.created';

  final String conversationId;

  /// 会话内单调序号：消费方拿它当 `sinceSeq` 拉增量。
  final int seq;

  /// 消息归属的 Agent；系统消息可能没有。
  final int? agentId;
  final String senderType;

  /// 消息展示类型（TEXT/IMAGE/…），不是信封的 type。
  final String type;
  final String digest;

  /// epoch 毫秒，无时区歧义。
  final int lastMessageAt;
}

/// `message.updated`：一条已存在的消息内容换了（②的授权卡点完之后）。
///
/// 带**整份新 content**，消费方按 [messageId] 整体替换那一条，不做字段合并
/// （后端 `MessageWriter.updateAndPublish` 就是整份覆盖，没有差量可合）。
class MessageUpdatedEvent {
  const MessageUpdatedEvent({
    required this.conversationId,
    required this.messageId,
    required this.seq,
    required this.type,
    required this.content,
    required this.updatedAt,
  });

  factory MessageUpdatedEvent.fromData(Map<String, dynamic> data) =>
      MessageUpdatedEvent(
        conversationId: data['conversationId'] as String? ?? '',
        messageId: data['messageId'] as String? ?? '',
        seq: (data['seq'] as num?)?.toInt() ?? 0,
        type: data['type'] as String? ?? '',
        content: data['content'] as String? ?? '',
        updatedAt: (data['updatedAt'] as num?)?.toInt() ?? 0,
      );

  /// 信封上的事件名；[RealtimeEvent.messageUpdated] 用它分派。
  static const eventType = 'message.updated';

  final String conversationId;
  final String messageId;

  /// 那条消息的 seq：契约镜像（对齐后端冻结字段），端上暂未消费——
  /// 重取判据用的是页面本地最大 seq（见 realtime_providers.dart 的 _appendSince）。
  final int seq;

  /// 消息展示类型，与创建时同一个值。
  final String type;

  /// 与库里 `content` 同形的一段 JSON 文本（二次解析归消费方，本层不碰）。
  final String content;

  /// epoch 毫秒。
  final int updatedAt;
}

/// JSON 文本 → 事件；不是 JSON / 顶层不是对象 / 没有（或不是）字符串 type / data 在但不是对象 → null。
///
/// `data` 缺省或为 null 按空对象收下：`pong` 的字面量就没有 data。
RealtimeEvent? parseRealtimeEvent(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) {
    return null;
  }
  final type = decoded['type'];
  final data = decoded['data'];
  if (type is! String || (data != null && data is! Map<String, dynamic>)) {
    return null;
  }
  return RealtimeEvent(
    type: type,
    data: data as Map<String, dynamic>? ?? const {},
  );
}

/// `Env.apiBaseUrl` 派生 `/ws` 地址：http→ws、https→wss，尾部斜杠规范化后拼 `/ws`。
///
/// 地址配错（不是 http(s) 开头）时抛 [ArgumentError]：静默去连一个不存在的地址，
/// 问题只会拖到运行期才暴露。
String realtimeUrlFrom(String apiBaseUrl) {
  final base = apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;
  if (base.startsWith('https://')) {
    return 'wss://${base.substring('https://'.length)}/ws';
  }
  if (base.startsWith('http://')) {
    return 'ws://${base.substring('http://'.length)}/ws';
  }
  throw ArgumentError.value(
    apiBaseUrl,
    'apiBaseUrl',
    '只支持 http:// 或 https:// 开头',
  );
}
