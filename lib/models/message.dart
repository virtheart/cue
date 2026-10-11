import 'dart:convert';

/// 消息的展示类型。后端 `cue_message.type` 的取值与此一一对应。
///
/// 加一种展示（例如未来的支付凭证、行程卡）= 这里加一个值 + 后端存同名字符串 +
/// `message_bubble.dart` 的 switch 加一个分支；消息表和接口都不动。
enum MessageType { text, image, file, order, authorization, unknown }

MessageType messageTypeFromCode(String? code) => switch (code) {
  'TEXT' => MessageType.text,
  'IMAGE' => MessageType.image,
  'FILE' => MessageType.file,
  'ORDER' => MessageType.order,
  'AUTHORIZATION' => MessageType.authorization,
  _ => MessageType.unknown,
};

/// 一条消息的载荷。`content` 是一段 JSON 时解析成对应的子类型，解析不出来落 [UnknownPayload]。
///
/// 用 sealed class 而不是"一个 Map 到处取值"：渲染层 switch 到哪个分支就确定有哪些字段，
/// 少写一个分支编译器会提醒，而不是运行时白屏。
sealed class MessagePayload {
  const MessagePayload();
}

final class TextPayload extends MessagePayload {
  const TextPayload(this.text);

  final String text;
}

/// 图文：一个资源地址加一段配文。
///
/// [url] 是后端出口现签的直链（每次响应都不一样，只用来显示）；[key] 是 content 里存的那份
/// 对象 key，稳定，交给 `AppImage` 当磁盘缓存的键——只拿 URL 当键的话每条图片消息每次都重下。
final class MediaPayload extends MessagePayload {
  const MediaPayload({
    required this.kind,
    required this.url,
    required this.key,
    required this.caption,
  });

  final MessageType kind;
  final String url;

  /// 对象 key（`users/1/202610/abc.png`）；老消息 content 里没有就是空串。
  final String key;

  final String caption;
}

final class FilePayload extends MessagePayload {
  const FilePayload({
    required this.url,
    required this.key,
    required this.name,
    required this.size,
  });

  final String url;

  /// 同 [MediaPayload.key]：库里存的是这个，[url] 是出口现签的。
  final String key;

  final String name;
  final int? size;
}

final class OrderItem {
  const OrderItem({required this.name, required this.price});

  final String name;
  final String price;
}

/// 卡片类消息：Agent 做完一件事（比如下单）后在会话里留下的可操作结果。
final class OrderPayload extends MessagePayload {
  const OrderPayload({
    required this.title,
    required this.status,
    required this.amount,
    required this.items,
  });

  final String title;
  final String status;
  final String amount;
  final List<OrderItem> items;
}

/// 授权卡上的一行改动：旧值 → 新值。
final class AuthorizationField {
  const AuthorizationField({
    required this.label,
    required this.oldValue,
    required this.newValue,
  });

  final String label;
  final String oldValue;
  final String newValue;
}

/// 未决授权：Agent 想改自己的设定，等用户点头。
///
/// [status] 是 PENDING / ALLOWED / DENIED / EXPIRED。别的值一律按"已作废"渲染——
/// 后端加第五种状态时，端上宁可少一对按钮，也不能让用户去点一次已经作废的确认。
final class AuthorizationPayload extends MessagePayload {
  const AuthorizationPayload({
    required this.toolCallId,
    required this.toolName,
    required this.title,
    required this.status,
    required this.fields,
  });

  final String toolCallId;
  final String toolName;
  final String title;
  final String status;
  final List<AuthorizationField> fields;

  bool get actionable => status == 'PENDING';
}

/// 类型不认识或 JSON 解析失败时的兜底：保住"这条消息存在"这件事，再显示原始内容。
final class UnknownPayload extends MessagePayload {
  const UnknownPayload({required this.code, required this.raw});

  final String? code;
  final String raw;
}

/// 会话里的一条消息，字段与后端 `MessageVO` 一致。
class Message {
  const Message({
    required this.id,
    required this.conversationId,
    required this.seq,
    required this.senderType,
    required this.type,
    required this.payload,
    required this.status,
    this.senderId,
    this.time,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    final code = json['type'] as String?;
    final type = messageTypeFromCode(code);
    final raw = json['content'] as String? ?? '';
    return Message(
      id: json['id'] as String? ?? '',
      conversationId: json['conversationId'] as String? ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      senderType: json['senderType'] as String? ?? 'USER',
      senderId: (json['senderId'] as num?)?.toInt(),
      type: type,
      payload: _decode(type, code, raw),
      status: json['status'] as String? ?? 'FINAL',
      time: DateTime.tryParse(json['createTime'] as String? ?? ''),
    );
  }

  /// 用整份新 content 重建那一条授权卡（`message.updated` 的唯一入口，Task 7 不给差量）。
  ///
  /// 与 [Message.fromJson] 的差别只有一处、而且是故意的：解不开就抛。改一条消息时
  /// 这份 content 就是新真相，悄悄落回 unknown 等于把"没改成"演成"改好了"，
  /// 用户面前还是一对能点的按钮。列表那条路（[Message.fromJson]）仍按 unknown 兜——
  /// 一条坏消息不该让整页打不开。
  factory Message.replaceAuthContent(
    Message before, {
    required String type,
    required String content,
  }) => Message(
    id: before.id,
    conversationId: before.conversationId,
    seq: before.seq,
    senderType: before.senderType,
    senderId: before.senderId,
    type: messageTypeFromCode(type),
    payload: _authorization(_asObjectStrict(content), type),
    status: before.status,
    time: before.time,
  );

  final String id;
  final String conversationId;

  /// 会话内单调序号：排序、判连续性、当已读游标都用它。
  final int seq;
  final String senderType;
  final int? senderId;
  final MessageType type;
  final MessagePayload payload;

  /// STREAMING 表示 Agent 还在往里写，同一条会被反复覆盖。
  final String status;
  final DateTime? time;

  bool get fromMe => senderType == 'USER';

  bool get isStreaming => status == 'STREAMING';

  static MessagePayload _decode(MessageType type, String? code, String raw) {
    if (type == MessageType.text) {
      return TextPayload(raw);
    }
    if (type == MessageType.unknown) {
      return UnknownPayload(code: code, raw: raw);
    }
    final object = _asObject(raw);
    if (object == null) {
      return UnknownPayload(code: code, raw: raw);
    }
    return switch (type) {
      MessageType.image => MediaPayload(
        kind: type,
        // 库里 IMAGE 的 content 只存 key，url 是后端出口现签补进来的：显示用 url、缓存用 key。
        url: object['url'] as String? ?? '',
        key: object['key'] as String? ?? '',
        caption: object['text'] as String? ?? '',
      ),
      MessageType.file => FilePayload(
        url: object['url'] as String? ?? '',
        key: object['key'] as String? ?? '',
        name: object['name'] as String? ?? '',
        size: (object['size'] as num?)?.toInt(),
      ),
      MessageType.order => OrderPayload(
        title: object['title'] as String? ?? '',
        status: object['status'] as String? ?? '',
        amount: object['amount'] as String? ?? '',
        items: [
          for (final item in (object['items'] as List? ?? const []))
            if (item is Map)
              OrderItem(
                name: '${item['name'] ?? ''}',
                price: '${item['price'] ?? ''}',
              ),
        ],
      ),
      MessageType.authorization => _authorization(object, code),
      MessageType.text ||
      MessageType.unknown => UnknownPayload(code: code, raw: raw),
    };
  }

  /// 解不出 toolCallId 就按 unknown 收：一张点不动的卡比一张没有的卡更容易骗人。
  static MessagePayload _authorization(
    Map<String, dynamic> object,
    String? code,
  ) {
    final toolCallId = object['toolCallId'] as String? ?? '';
    if (toolCallId.isEmpty) {
      return UnknownPayload(code: code, raw: '${object['title'] ?? ''}');
    }
    return AuthorizationPayload(
      toolCallId: toolCallId,
      toolName: object['toolName'] as String? ?? '',
      title: object['title'] as String? ?? '',
      status: object['status'] as String? ?? 'PENDING',
      // 不可变：本仓契约是解码产物里的列表一律不可变，载荷只许整体换掉、不许就地改。
      fields: List.unmodifiable([
        for (final field in (object['fields'] as List? ?? const []))
          if (field is Map)
            AuthorizationField(
              label: '${field['label'] ?? ''}',
              oldValue: '${field['oldValue'] ?? ''}',
              newValue: '${field['newValue'] ?? ''}',
            ),
      ]),
    );
  }

  static Map<String, dynamic>? _asObject(String raw) {
    if (raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// [Message.replaceAuthContent] 专用：解不开就抛，不返回 null 让调用方自己猜。
  static Map<String, dynamic> _asObjectStrict(String raw) {
    final object = _asObject(raw);
    if (object == null) {
      throw const FormatException('授权卡的 content 不是 JSON 对象');
    }
    return object;
  }
}
