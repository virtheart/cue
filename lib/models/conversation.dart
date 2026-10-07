/// 一个会话，字段与后端 `ConversationVO` 一致。
///
/// 摘要与未读数都由后端算好：`unread = lastSeq - 已读游标`，客户端不再自己数，
/// 否则两端各数一套，未读数早晚对不上。
class Conversation {
  const Conversation({
    required this.id,
    required this.agentId,
    required this.lastSeq,
    required this.unread,
    this.agentName,
    this.agentAvatar,
    this.lastDigest,
    this.lastType,
    this.lastMessageAt,
  });

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    id: json['id'] as String? ?? '',
    agentId: (json['agentId'] as num?)?.toInt() ?? 0,
    lastSeq: (json['lastSeq'] as num?)?.toInt() ?? 0,
    unread: (json['unread'] as num?)?.toInt() ?? 0,
    agentName: json['agentName'] as String?,
    agentAvatar: json['agentAvatar'] as String?,
    lastDigest: json['lastDigest'] as String?,
    lastType: json['lastType'] as String?,
    lastMessageAt: DateTime.tryParse(json['lastMessageAt'] as String? ?? ''),
  );

  final String id;
  final int agentId;
  final int lastSeq;
  final int unread;
  final String? agentName;
  final String? agentAvatar;
  final String? lastDigest;
  final String? lastType;
  final DateTime? lastMessageAt;
}
