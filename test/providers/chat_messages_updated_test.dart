import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:palink/api/conversation_api.dart';
import 'package:palink/models/conversation.dart';
import 'package:palink/models/message.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/providers/chat_providers.dart';
import 'package:palink/realtime/realtime_event.dart';

// 就地替换的用例：钉 ChatMessagesController.applyUpdated 本身（不依赖桥的装配）——
// 整份 content 换掉那一条、长度不变、不重取整页，以及"这一页没有它"的那一支。

/// 只数调用次数的假接口：断言"就地替换没有触发重取"要靠它。
class _CountingApi implements ConversationApi {
  _CountingApi(this.page);

  final List<Message> page;
  int messagesCalls = 0;

  @override
  Future<List<Conversation>> listAll() async => const [];

  @override
  Future<Conversation> open(int agentId) => throw UnimplementedError();

  @override
  Future<List<Message>> messages(
    String conversationId, {
    int? sinceSeq,
    int? beforeSeq,
    int limit = 50,
  }) async {
    messagesCalls++;
    return page;
  }

  @override
  Future<Message> send(String conversationId, {required String content}) =>
      throw UnimplementedError();

  @override
  Future<void> markRead(String conversationId, int seq) async {}
}

void main() {
  Future<ProviderContainer> seed(ConversationApi api) async {
    final container = ProviderContainer(
      overrides: [conversationApiProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    await container.read(chatMessagesProvider('c1').future);
    return container;
  }

  Message pendingCard() => Message.fromJson({
    'id': 'm1',
    'conversationId': 'c1',
    'seq': 8,
    'senderType': 'AGENT',
    'type': 'AUTHORIZATION',
    'status': 'FINAL',
    'content':
        '{"toolCallId":"call-1","status":"PENDING","title":"t",'
        '"toolName":"agent_update_persona","fields":['
        '{"key":"age","label":"年纪","oldValue":"25","newValue":"33"}]}',
  });

  test('applyUpdated 换掉那一条，长度不变、不重取整页', () async {
    final api = _CountingApi([pendingCard()]);
    final container = await seed(api);
    final callsBefore = api.messagesCalls;

    final applied = container
        .read(chatMessagesProvider('c1').notifier)
        .applyUpdated(
          const MessageUpdatedEvent(
            conversationId: 'c1',
            messageId: 'm1',
            seq: 8,
            type: 'AUTHORIZATION',
            content:
                '{"toolCallId":"call-1","status":"ALLOWED","title":"t",'
                '"toolName":"agent_update_persona","fields":[]}',
            updatedAt: 1,
          ),
        );

    final page = container.read(chatMessagesProvider('c1')).requireValue;
    expect(applied, isTrue);
    expect(page, hasLength(1));
    expect((page.single.payload as AuthorizationPayload).status, 'ALLOWED');
    expect(api.messagesCalls, callsBefore, reason: '就地替换不该触发重取');
  });

  test('这一页没有那条消息时返回 false，让调用方去重取', () async {
    final api = _CountingApi([pendingCard()]);
    final container = await seed(api);

    final applied = container
        .read(chatMessagesProvider('c1').notifier)
        .applyUpdated(
          const MessageUpdatedEvent(
            conversationId: 'c1',
            messageId: 'm-elsewhere',
            seq: 9,
            type: 'AUTHORIZATION',
            content: '{}',
            updatedAt: 1,
          ),
        );

    expect(applied, isFalse);
  });

  test('换的是整份 content：标题与字段按新那份重画，旧的一份不留下', () async {
    final api = _CountingApi([pendingCard()]);
    final container = await seed(api);

    container
        .read(chatMessagesProvider('c1').notifier)
        .applyUpdated(
          const MessageUpdatedEvent(
            conversationId: 'c1',
            messageId: 'm1',
            seq: 8,
            type: 'AUTHORIZATION',
            content:
                '{"toolCallId":"call-1","status":"DENIED","title":"换了个标题",'
                '"toolName":"agent_update_persona","fields":['
                '{"key":"persona","label":"人格描述","oldValue":"稳","newValue":"跳"}]}',
            updatedAt: 1,
          ),
        );

    final payload =
        container.read(chatMessagesProvider('c1')).requireValue.single.payload
            as AuthorizationPayload;
    expect(payload.status, 'DENIED');
    expect(payload.title, '换了个标题');
    expect(payload.actionable, isFalse);
    // 合并语义会留下旧那份的"年纪"行：整份替换必须只剩新那份的一行。
    expect(payload.fields.map((field) => field.label), ['人格描述']);
    // 本仓契约：解码产物里的列表一律不可变——载荷只许整体换掉，不许就地改。
    expect(
      () => payload.fields.add(
        const AuthorizationField(label: '年纪', oldValue: '1', newValue: '2'),
      ),
      throwsUnsupportedError,
    );
  });

  test('新 content 解不开时响亮地抛：不许把"没改成"演成"改好了"', () async {
    final api = _CountingApi([pendingCard()]);
    final container = await seed(api);
    final pageBefore = container.read(chatMessagesProvider('c1')).requireValue;

    final event = const MessageUpdatedEvent(
      conversationId: 'c1',
      messageId: 'm1',
      seq: 8,
      type: 'AUTHORIZATION',
      content: '这一段坏了',
      updatedAt: 1,
    );

    expect(
      () => container
          .read(chatMessagesProvider('c1').notifier)
          .applyUpdated(event),
      throwsFormatException,
    );
    // 抛之前不许已经写过状态：这一页还是原样，调用方重试拿到的仍是那张待确认的卡。
    expect(
      (container.read(chatMessagesProvider('c1')).requireValue.single.payload
              as AuthorizationPayload)
          .status,
      'PENDING',
    );
    expect(container.read(chatMessagesProvider('c1')).requireValue, pageBefore);
  });

  test('列表里的坏卡片按未知类型兜住，整页仍打得开', () async {
    final api = _CountingApi([
      pendingCard(),
      Message.fromJson({
        'id': 'm2',
        'conversationId': 'c1',
        'seq': 9,
        'senderType': 'AGENT',
        'type': 'AUTHORIZATION',
        'content': '这一段坏了',
      }),
    ]);
    final container = await seed(api);

    final page = container.read(chatMessagesProvider('c1')).requireValue;
    expect(page, hasLength(2));
    expect(page.last.payload, isA<UnknownPayload>());
  });
}
