import '../models/conversation.dart';
import '../models/message.dart';
import '../network/http.dart';

/// `/conversation` 端点：当前用户与单个 Agent 的一对一会话。
class ConversationApi {
  const ConversationApi(this._http);

  final Http _http;

  /// 与后端 `PageLimit.MAX_SIZE` 同值：一页取满，正常一人名下的会话一次就够。
  static const _pageSize = 100;

  /// 翻页次数保险上限，防止后端 total 异常时把请求打不完。
  static const _maxPages = 20;

  /// 取本人全部会话，顺序即后端 `lastMessageAt` 倒序，客户端不再自己排。
  Future<List<Conversation>> listAll() async {
    final all = <Conversation>[];
    var current = 1;
    while (current <= _maxPages) {
      final page = await _page(current);
      all.addAll(page.records);
      if (page.records.isEmpty || all.length >= page.total) break;
      current++;
    }
    return all;
  }

  Future<_ConversationPage> _page(int current) => _http.get(
    '/conversation/page',
    query: {'current': current, 'size': _pageSize},
    decode: (data) => _ConversationPage(
      records: (data['records'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(Conversation.fromJson)
          .toList(),
      total: (data['total'] as num?)?.toInt() ?? 0,
    ),
  );

  /// 打开单聊。后端幂等：已存在就返回既有会话，所以每次进对话页都可以直接调。
  Future<Conversation> open(int agentId) => _http.post(
    '/conversation',
    body: {'agentId': agentId},
    decode: (data) => Conversation.fromJson(data as Map<String, dynamic>),
  );

  /// 取消息。三种取法互斥：`sinceSeq` 向后补齐、`beforeSeq` 向前翻历史、都不给就是最近一页。
  Future<List<Message>> messages(
    String conversationId, {
    int? sinceSeq,
    int? beforeSeq,
    int limit = 50,
  }) => _http.get(
    '/conversation/$conversationId/messages',
    query: {
      'limit': limit,
      // null 就不带这个参数：后端把"不给游标"当"取最近一页"，传 0 语义不同
      'sinceSeq': ?sinceSeq,
      'beforeSeq': ?beforeSeq,
    },
    decode: (data) => (data as List)
        .map((e) => Message.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  /// 发一条文本消息，返回后端落库后的那条（含分配到的 seq）。
  ///
  /// 用户侧只有文本：`type` 缺省即 TEXT，富类型由 Agent 写入，不走这个入口。
  Future<Message> send(String conversationId, {required String content}) =>
      _http.post(
        '/conversation/$conversationId/messages',
        body: {'content': content},
        decode: (data) => Message.fromJson(data as Map<String, dynamic>),
      );

  /// 推进已读游标：后端用 $max 更新，回退无效。
  Future<void> markRead(String conversationId, int seq) => _http.put(
    '/conversation/$conversationId/read',
    body: {'seq': seq},
    decode: (_) {},
  );
}

/// MyBatis-Plus `IPage` 在响应里的两个字段：这一页的内容与总条数。
class _ConversationPage {
  const _ConversationPage({required this.records, required this.total});

  final List<Conversation> records;
  final int total;
}
