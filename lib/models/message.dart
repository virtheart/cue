import 'dart:convert';

/// 消息的展示类型。后端 `cue_message.type` 的取值与此一一对应。
///
/// 加一种展示（例如未来的支付凭证、行程卡）= 这里加一个值 + 后端存同名字符串 +
/// `message_bubble.dart` 的 switch 加一个分支；消息表和接口都不动。
enum MessageType { text, image, file, order, unknown }

MessageType messageTypeFromCode(String? code) => switch (code) {
  'TEXT' => MessageType.text,
  'IMAGE' => MessageType.image,
  'FILE' => MessageType.file,
  'ORDER' => MessageType.order,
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
      MessageType.text ||
      MessageType.unknown => UnknownPayload(code: code, raw: raw),
    };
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
}
