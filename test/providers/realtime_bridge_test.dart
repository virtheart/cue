import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoTextField;
import 'package:flutter/material.dart' show AppLifecycleState, Icons, Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:palink/api/agent_api.dart';
import 'package:palink/api/conversation_api.dart';
import 'package:palink/api/user_api.dart';
import 'package:palink/app.dart';
import 'package:palink/models/agent.dart';
import 'package:palink/models/conversation.dart';
import 'package:palink/models/message.dart';
import 'package:palink/models/user.dart';
import 'package:palink/network/http.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/providers/chat_providers.dart';
import 'package:palink/providers/realtime_providers.dart';
import 'package:palink/realtime/realtime_event.dart';
import 'package:palink/realtime/realtime_service.dart';
import 'package:palink/routes.dart';
import 'package:palink/sound/message_sound.dart';

// 实时接线层的用例：用假服务把 events/connects/unauthorized 三条流捏在手里，
// 走真实链路（桥 → 控制器 → 页面）断言行为；不建真 socket、不碰真接口。

/// `RealtimeService` 的假件：`implements` 而不是继承——真服务的退避/心跳一条都不该跑。
/// 接口面的公开成员只有这五个：events/connects/unauthorized/start/stop。
class _FakeRealtimeService implements RealtimeService {
  final eventsController = StreamController<RealtimeEvent>.broadcast();
  final connectsController = StreamController<int>.broadcast();
  final unauthorizedController = StreamController<void>.broadcast();

  /// `start(token)` 的轨迹：token 生命周期断言吃它。
  final List<String> started = [];
  int stopCalls = 0;

  @override
  Stream<RealtimeEvent> get events => eventsController.stream;

  @override
  Stream<int> get connects => connectsController.stream;

  @override
  Stream<void> get unauthorized => unauthorizedController.stream;

  @override
  void start(String token) => started.add(token);

  @override
  Future<void> stop() async => stopCalls++;

  Future<void> dispose() async {
    await eventsController.close();
    await connectsController.close();
    await unauthorizedController.close();
  }
}

class _FakeAgentApi implements AgentApi {
  @override
  Future<List<Agent>> listAll() async => const [];

  @override
  Future<Agent> detail(int id) async => throw UnsupportedError('桥不碰详情');
}

/// 提示音假件：只数响了几声。真件要过平台通道（SoundPool），widget 测试里没有插件注册；
/// 继承而不是 implements——那几个配置字段（音源路径/时长/冷却）不该由假件重新交代一遍。
class _FakeMessageSound extends MessageSound {
  int plays = 0;

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> dispose() async {}
}

class _FakeUserApi implements UserApi {
  @override
  Future<User> profile() async => const User(id: 19, username: 'tester');

  @override
  Future<User> updateProfile({required String avatarKey}) =>
      throw UnimplementedError();
}

/// 会话接口替身：列表/开聊/消息/发送都是可控的本地账本。
class _FakeConversationApi implements ConversationApi {
  _FakeConversationApi({required this.records, required this.room});

  List<Conversation> records;
  final List<Message> room;

  int listAllCalls = 0;

  /// 置 true 后 `messages()` 一律抛 `Failure`——事件/对齐撞上 REST 抖动的注入点。
  bool failMessages = false;

  /// 每次 `messages()` 的 sinceSeq（null = 取最近一页）。
  /// "事件增量"与"兜底轮询"是否真的发生过、用哪个游标，都从这条轨迹读。
  final List<int?> sinceSeqs = [];

  @override
  Future<List<Conversation>> listAll() async {
    listAllCalls++;
    return records;
  }

  @override
  Future<Conversation> open(int agentId) async =>
      records.firstWhere((conversation) => conversation.agentId == agentId);

  @override
  Future<List<Message>> messages(
    String conversationId, {
    int? sinceSeq,
    int? beforeSeq,
    int limit = 50,
  }) async {
    sinceSeqs.add(sinceSeq);
    if (failMessages) {
      throw const Failure.local(FailureKind.timeout);
    }
    return [
      for (final message in room)
        if (sinceSeq == null || message.seq > sinceSeq) message,
    ];
  }

  @override
  Future<Message> send(String conversationId, {required String content}) async {
    final seq = room.isEmpty ? 1 : room.last.seq + 1;
    final sent = _message(
      id: 'sent-$seq',
      seq: seq,
      senderType: 'USER',
      text: content,
    );
    room.add(sent);
    return sent;
  }

  @override
  Future<void> markRead(String conversationId, int seq) async {}
}

final Conversation _c1 = Conversation(
  id: 'c1',
  agentId: 16,
  lastSeq: 2,
  unread: 0,
  agentName: '行前助理',
  agentAvatar: 'assets/images/agent_1.png',
  agentAvatarKey: 'images/agent_1.png',
  lastDigest: '旧摘要',
  lastType: 'TEXT',
  lastMessageAt: DateTime(2026, 10, 9, 9),
);

final Conversation _c2 = Conversation(
  id: 'c2',
  agentId: 15,
  lastSeq: 1,
  unread: 0,
  agentName: 'Researcher',
  agentAvatar: 'assets/images/agent_2.png',
  agentAvatarKey: 'images/agent_2.png',
  lastDigest: '另一条的摘要',
  lastType: 'TEXT',
  lastMessageAt: DateTime(2026, 10, 9, 8),
);

Message _message({
  required String id,
  required int seq,
  required String senderType,
  required String text,
}) => Message.fromJson({
  'id': id,
  'conversationId': 'c1',
  'seq': seq,
  'senderType': senderType,
  'type': 'TEXT',
  'content': text,
  'status': 'FINAL',
  'createTime': '2026-10-09T09:00:00.000',
});

/// 授权卡 content 的形状：与后端 `ConfirmService.cardContent` 冻结的那份一一对应。
String _authContent(String status) =>
    '{"toolCallId":"call-1","status":"$status",'
    '"title":"「小联」想更新自己的设定","toolName":"agent_update_persona",'
    '"fields":[{"key":"age","label":"年纪","oldValue":"25","newValue":"33"}]}';

/// 落进这一页的一张授权卡（走真解码，不手工搭载荷）。
Message _authCard({
  required String id,
  required int seq,
  required String status,
}) => Message.fromJson({
  'id': id,
  'conversationId': 'c1',
  'seq': seq,
  'senderType': 'AGENT',
  'type': 'AUTHORIZATION',
  'status': 'FINAL',
  'content': _authContent(status),
  'createTime': '2026-10-09T09:00:00.000',
});

/// 服务端那侧发出来的 `message.updated` 信封（走桥里的真实解析路径）。
/// [content] 是后端契约被破坏的注入点：喂非 JSON 对象的正文。
RealtimeEvent _updated({
  required String conversationId,
  required String messageId,
  required String status,
  int seq = 8,
  String? content,
}) => RealtimeEvent(
  type: MessageUpdatedEvent.eventType,
  data: {
    'conversationId': conversationId,
    'messageId': messageId,
    'seq': seq,
    'type': 'AUTHORIZATION',
    'content': content ?? _authContent(status),
    'updatedAt': 1759999999999,
  },
);

/// 服务端那侧发出来的 `message.created` 信封（走桥里的真实解析路径）。
RealtimeEvent _created({
  required String conversationId,
  required int seq,
  String senderType = 'AGENT',
  String digest = '新消息摘要',
  DateTime? at,
}) => RealtimeEvent(
  type: MessageCreatedEvent.eventType,
  data: {
    'conversationId': conversationId,
    'seq': seq,
    'agentId': 16,
    'senderType': senderType,
    'type': 'TEXT',
    'digest': digest,
    'lastMessageAt': (at ?? DateTime(2026, 10, 9, 12)).millisecondsSinceEpoch,
  },
);

Widget _wrap({
  required _FakeRealtimeService realtime,
  required ConversationApi conversationApi,
}) => ProviderScope(
  overrides: [
    realtimeServiceProvider.overrideWithValue(realtime),
    conversationApiProvider.overrideWithValue(conversationApi),
    agentApiProvider.overrideWithValue(_FakeAgentApi()),
    userApiProvider.overrideWithValue(_FakeUserApi()),
    messageSoundProvider.overrideWithValue(_FakeMessageSound()),
    storedTokenProvider.overrideWithValue('t'),
  ],
  child: PalinkApp(router: createAppRouter()),
);

ProviderContainer _containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(PalinkApp)));

/// 本轮提示音响了几声（假件只记账）。
int _plays(ProviderContainer container) =>
    (container.read(messageSoundProvider) as _FakeMessageSound).plays;

/// 进会话页并等首拉落定。
Future<void> _openChat(WidgetTester tester) async {
  await tester.tap(find.text('行前助理'));
  await tester.pumpAndSettle();
}

/// 在输入条里发一条文本（玻璃输入框内部是 CupertinoTextField）。
Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(CupertinoTextField), text);
  await tester.pump();
  await tester.tap(find.byIcon(Icons.send));
  await tester.pumpAndSettle();
}

/// 退到后台 / 回前台：按真实状态机走中间档。AppLifecycleListener 会校验转移合法性
///（resumed ⇄ paused 不许直跳），跳过中间档就是一个断言异常。
void _toBackground(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void _toForeground(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  testWidgets('服务跟着 token 走：有 token start、清会话 stop', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);

    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    expect(realtime.started, ['t']);

    final container = _containerOf(tester);
    await container.read(sessionProvider.notifier).clear();
    await tester.pumpAndSettle();

    expect(realtime.stopCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('清会话（登出/401）：挂着的横幅当场收掉，不残留给登录页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);

    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    final container = _containerOf(tester);
    // 先弹一条别的会话的横幅（P1 的立足点：不弹就无从断言"收掉"）。
    realtime.eventsController.add(_created(conversationId: 'c2', seq: 2));
    await tester.pumpAndSettle();
    expect(container.read(bannerProvider), isNotNull);

    await container.read(sessionProvider.notifier).clear();
    await tester.pumpAndSettle();

    // 登出/401：横幅必须当场清掉，不许挂着上一条账号的摘要（≤4 秒）盖在登录页上（P1）。
    expect(container.read(bannerProvider), isNull);
  });

  testWidgets('本会话事件：appendSince 把新消息落进页面，不弹横幅', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '你好'),
        _message(id: 'm2', seq: 2, senderType: 'AGENT', text: '第一条回复'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    await _openChat(tester);
    final container = _containerOf(tester);
    expect(container.read(activeConversationIdProvider), 'c1');

    // 服务端先落库再发事件：桥用本地最大 seq（2）拉增量。
    api.room.add(
      _message(id: 'm3', seq: 3, senderType: 'AGENT', text: '第二条回复'),
    );
    realtime.eventsController.add(
      _created(conversationId: 'c1', seq: 3, digest: '第二条回复'),
    );
    await tester.pumpAndSettle();

    expect(api.sinceSeqs, contains(2));
    expect(find.text('第二条回复'), findsOneWidget);
    expect(container.read(bannerProvider), isNull); // 人就在会话里，不弹
    expect(_plays(container), 0); // 也不响

    // 退出会话：当前会话清掉（转场后事件不再被当成"在看"）。
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();
    expect(container.read(activeConversationIdProvider), isNull);
  });

  testWidgets('本会话事件撞上 REST 失败：就地吸收 Failure，不抛未捕获异常、状态不动', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '你好'),
        _message(id: 'm2', seq: 2, senderType: 'AGENT', text: '第一条回复'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);

    final container = _containerOf(tester);
    final before = container.read(chatMessagesProvider('c1')).value;

    // 事件叫醒的增量拉取正好撞上 REST 抖动（超时/离线）：这一拉直接抛 Failure。
    api.failMessages = true;
    realtime.eventsController.add(
      _created(conversationId: 'c1', seq: 3, digest: '这条拉不回来'),
    );
    await tester.pumpAndSettle();

    expect(api.sinceSeqs.last, 2); // 增量确实发出去了（失败在响应处，不是没发）
    // fire-and-forget 的 unawaited(_appendSince(...)) 不许把 Failure 变成未捕获 async 错误。
    expect(tester.takeException(), isNull);
    // 那一轮补齐静默不发生，但状态原样保留：下一个事件/回前台对齐再补（自愈）。
    expect(container.read(chatMessagesProvider('c1')).value, same(before));
    expect(find.text('第一条回复'), findsOneWidget);
  });

  testWidgets('本会话事件落在空会话上：整页重取，第一条消息不丢', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1], room: []); // 一条消息都还没有
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);
    expect(find.text('还没有消息'), findsOneWidget);

    // 第一条消息到达：没有 sinceSeq 游标可给，整页重取。
    api.room.add(
      _message(id: 'm1', seq: 1, senderType: 'AGENT', text: '第一条消息来了'),
    );
    realtime.eventsController.add(
      _created(conversationId: 'c1', seq: 1, digest: '第一条消息来了'),
    );
    await tester.pumpAndSettle();

    expect(find.text('第一条消息来了'), findsOneWidget);
    expect(find.text('还没有消息'), findsNothing);
  });

  testWidgets('别的会话事件：横幅带解析好的内容、列表未读 +1 并前移', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    final container = _containerOf(tester);
    expect(container.read(bannerProvider), isNull);

    realtime.eventsController.add(
      _created(
        conversationId: 'c2',
        seq: 2,
        digest: '来自 c2 的新消息',
        at: DateTime(2026, 10, 9, 10),
      ),
    );
    await tester.pumpAndSettle();

    final banner = container.read(bannerProvider)!;
    expect(banner.conversationId, 'c2');
    expect(banner.agentId, 15);
    expect(banner.title, 'Researcher');
    expect(banner.avatarUrl, 'assets/images/agent_2.png');
    // 桥从会话列表解析横幅，带走的是一对：只带 URL 的话这条头像每次弹出来都重下一遍。
    expect(banner.avatarKey, 'images/agent_2.png');
    expect(banner.digest, '来自 c2 的新消息');

    final list = container.read(conversationListProvider).value!;
    expect(list.map((conversation) => conversation.id), ['c2', 'c1']);
    expect(list.first.unread, 1); // 0 + 1
    expect(list.first.lastSeq, 2);
    expect(_plays(container), 1); // 不在眼前的一条：响一声

    // 自己发的消息不弹横幅，也不换掉当前这条。
    realtime.eventsController.add(
      _created(
        conversationId: 'c2',
        seq: 3,
        senderType: 'USER',
        digest: '我发的',
        at: DateTime(2026, 10, 9, 11),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(bannerProvider)!.digest, '来自 c2 的新消息');
    expect(_plays(container), 1); // 自己发的不该在耳朵上再戳一遍
  });

  testWidgets('新会话的第一条消息：横幅这一轮解析不出，提示音仍要响', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    final container = _containerOf(tester);
    // 列表里还没有这条会话（刚开聊）：控制器的应对是整体重拉，不是猜。
    realtime.eventsController.add(
      _created(conversationId: 'c9', seq: 1, digest: '新会话的头一条'),
    );
    await tester.pumpAndSettle();

    // 横幅要的是头像和名称，这一轮列表还没回来 → 弹不出（有意的：没头没脸的横幅比不弹更糟）。
    expect(container.read(bannerProvider), isNull);
    expect(api.listAllCalls, greaterThan(1));
    // 提示音不吃这些内容，所以它不能跟着横幅一起哑掉——否则"有人找"这件事就没发生。
    expect(_plays(container), 1);
  });

  testWidgets('重连补发的重复 seq：游标没动，横幅与提示音都不该再来一遍', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    final container = _containerOf(tester);
    realtime.eventsController.add(
      _created(conversationId: 'c2', seq: 2, digest: '第一次送到'),
    );
    await tester.pumpAndSettle();
    expect(_plays(container), 1);

    // 断线重连把同一条事件又唤醒一次（seq 相同）。
    realtime.eventsController.add(
      _created(conversationId: 'c2', seq: 2, digest: '补发的同一条'),
    );
    await tester.pumpAndSettle();

    expect(_plays(container), 1);
    expect(container.read(bannerProvider)!.digest, '第一次送到');
    expect(
      container.read(conversationListProvider).value!.first.unread,
      1,
    ); // 未读没被 +2
  });

  testWidgets('不在前台不弹横幅；回前台恢复并顺手对齐列表', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    final container = _containerOf(tester);
    _toBackground(tester);
    realtime.eventsController.add(
      _created(conversationId: 'c2', seq: 2, digest: '后台来的'),
    );
    await tester.pump();
    await tester.pump();
    expect(container.read(bannerProvider), isNull);
    expect(_plays(container), 0); // 人不在前台：叫醒归系统通知（⑤），不归这条通道

    final callsBefore = api.listAllCalls;
    _toForeground(tester);
    await tester.pumpAndSettle();
    expect(api.listAllCalls, callsBefore + 1); // resumed 对齐全量列表

    realtime.eventsController.add(
      _created(conversationId: 'c2', seq: 3, digest: '前台来的'),
    );
    await tester.pumpAndSettle();
    expect(container.read(bannerProvider)!.digest, '前台来的');
    expect(_plays(container), 1); // 到前台了才补上这一声
  });

  testWidgets('重连成功（connects 增长）触发列表对齐；首次不重复拉', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    expect(api.listAllCalls, 1);

    realtime.connectsController.add(1); // 首次连接：首拉已覆盖
    await tester.pumpAndSettle();
    expect(api.listAllCalls, 1);

    realtime.connectsController.add(2); // 重连成功
    await tester.pumpAndSettle();
    expect(api.listAllCalls, 2);
  });

  testWidgets('回前台：列表对齐 + 在 chat 里补增量', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '你好'),
        _message(id: 'm2', seq: 2, senderType: 'AGENT', text: '第一条回复'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);

    final callsBefore = api.listAllCalls;

    _toBackground(tester);
    _toForeground(tester);
    await tester.pumpAndSettle();

    // resumed 的对齐：列表重拉（基准取不精确——进会话那条"已读上报 → 列表
    // 重取"的尾巴会在列表 tab 被盖住时懒落地，可能混进窗口），增量则精确钉住：
    // 事件一条没发，[null, 2] 只可能来自 resync 的 appendSince(2)。
    expect(api.listAllCalls, greaterThanOrEqualTo(callsBefore + 1));
    expect(api.sinceSeqs, [null, 2]);
  });

  testWidgets('握手 401：停服务并走既有登出（会话被清）', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(records: [_c1, _c2], room: []);
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();

    final container = _containerOf(tester);
    expect(container.read(sessionProvider).isLoggedIn, isTrue);

    realtime.unauthorizedController.add(null);
    await tester.pumpAndSettle();

    expect(container.read(sessionProvider).isLoggedIn, isFalse);
    expect(realtime.stopCalls, greaterThanOrEqualTo(1));
  });

  test('chat 页不再有 2 秒周期轮询，兜底是 15 秒', () {
    // 源文件级断言（grep 口径）：2 秒轮询这条路径被删掉、兜底是 15 秒，
    // 钉的是"文件里不许再出现 2 秒周期"这个既成事实。
    final source = File('lib/pages/chat/chat_page.dart').readAsStringSync();
    expect(source, isNot(contains('Duration(seconds: 2)')));
    expect(source, contains('Duration(seconds: 15)'));
    expect(source, contains('Timer.periodic'));
  });

  testWidgets('等待回复：事件到达即结束，15 秒兜底不再响', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '你好'),
        _message(id: 'm2', seq: 2, senderType: 'AGENT', text: '第一条回复'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);

    await _send(tester, '出发吧'); // sent seq = 3 → 等待以 3 为界
    expect(find.text('出发吧'), findsOneWidget);

    // WS 正常：回复由事件叫醒（服务端先落库）。
    api.room.add(
      _message(id: 'm4', seq: 4, senderType: 'AGENT', text: '收到，马上安排'),
    );
    realtime.eventsController.add(
      _created(conversationId: 'c1', seq: 4, digest: '收到，马上安排'),
    );
    await tester.pumpAndSettle();

    expect(find.text('收到，马上安排'), findsOneWidget);
    expect(
      api.sinceSeqs.where((seq) => seq == 3).length,
      1,
    ); // 事件那条 appendSince(3)

    // 再过 16 秒：等待已被事件结束，兜底定时器不许再响——期间一个 messages() 都不许有
    //（数总长而不是数 seq==3：兜底真响的话它会用新的本地最大 seq，数老游标会漏）。
    final callsAfterEvent = api.sinceSeqs.length;
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(api.sinceSeqs.length, callsAfterEvent);
  });

  testWidgets('等待回复：WS 断线时 15 秒兜底补一次增量，回复一到就收', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '你好'),
        _message(id: 'm2', seq: 2, senderType: 'AGENT', text: '第一条回复'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);

    await _send(tester, '出发吧');
    // 事件一直不来（WS 断着），但服务端已经落了回复。
    api.room.add(
      _message(id: 'm4', seq: 4, senderType: 'AGENT', text: '收到，马上安排'),
    );

    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(find.text('收到，马上安排'), findsOneWidget);
    expect(api.sinceSeqs.where((seq) => seq == 3).length, 1); // 兜底把回复拉回来了

    // 回复一到，等待结束：再等一跳也没有第二次兜底（数总长，理由同上）。
    final callsAfterReply = api.sinceSeqs.length;
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(api.sinceSeqs.length, callsAfterReply);
  });

  testWidgets('本会话的 message.updated：整卡就地换掉，一次重取都不发', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '改下我的年纪'),
        _authCard(id: 'card-1', seq: 2, status: 'PENDING'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);

    expect(find.text('同意'), findsOneWidget);
    expect(find.text('等待你的确认'), findsOneWidget);
    final fetchesBefore = api.sinceSeqs.length;

    // 别的会话的改卡事件：这一页一张都不该动，也不许为此重取。
    realtime.eventsController.add(
      _updated(conversationId: 'c2', messageId: 'card-1', status: 'ALLOWED'),
    );
    await tester.pumpAndSettle();
    expect(find.text('同意'), findsOneWidget);
    expect(find.text('已同意'), findsNothing);
    expect(api.sinceSeqs.length, fetchesBefore);

    realtime.eventsController.add(
      _updated(conversationId: 'c1', messageId: 'card-1', status: 'ALLOWED'),
    );
    await tester.pumpAndSettle();

    // 卡自己变成已同意（Task 7 的整份 content 替换），按钮整个不出现。
    expect(find.text('已同意'), findsOneWidget);
    expect(find.text('同意'), findsNothing);
    expect(find.text('拒绝'), findsNothing);
    // 就地替换：不重取整页（事件带的就是新真相）。
    expect(api.sinceSeqs.length, fetchesBefore);
    final page = _containerOf(tester)
        .read(chatMessagesProvider('c1'))
        .requireValue;
    expect(page, hasLength(2));
    expect((page.last.payload as AuthorizationPayload).status, 'ALLOWED');
  });

  testWidgets('改的那条不在这一页：桥去重取增量，而不是悄悄丢掉这次更新', (tester) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '你好'),
        _message(id: 'm2', seq: 2, senderType: 'AGENT', text: '第一条回复'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);
    expect(api.sinceSeqs, [null]); // 只有首拉

    // 卡片是这一页还没翻到的那一条（用户还没滚到 / 首拉时还没落库）。
    realtime.eventsController.add(
      _updated(
        conversationId: 'c1',
        messageId: 'card-9',
        status: 'ALLOWED',
        seq: 9,
      ),
    );
    await tester.pumpAndSettle();

    // applyUpdated 返回 false ⇒ 桥按"需要重取增量"办：本地最大 seq 2 那一拉必须真的发生。
    expect(api.sinceSeqs, [null, 2]);
  });

  testWidgets('坏 content 的 message.updated：桥接住 FormatException，走重取那一支', (
    tester,
  ) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    final api = _FakeConversationApi(
      records: [_c1, _c2],
      room: [
        _message(id: 'm1', seq: 1, senderType: 'USER', text: '改下我的年纪'),
        _authCard(id: 'card-1', seq: 2, status: 'PENDING'),
      ],
    );
    await tester.pumpWidget(_wrap(realtime: realtime, conversationApi: api));
    await tester.pumpAndSettle();
    await _openChat(tester);
    expect(api.sinceSeqs, [null]); // 只有首拉

    // 后端契约被破坏（content 不是 JSON 对象）：replaceAuthContent 严格抛出，
    // 桥必须接住并走与 applied==false 同一支——行为上等于"这一页没变，去拉一次增量"。
    realtime.eventsController.add(
      _updated(
        conversationId: 'c1',
        messageId: 'card-1',
        status: 'ALLOWED',
        content: 'not-a-json-object',
      ),
    );
    await tester.pumpAndSettle();

    // 不许掉进 zone 错误日志（没接住时这里是未捕获的 FormatException）。
    expect(tester.takeException(), isNull);
    // 走的是重取那一支：本地最大 seq 2 那一拉真的发生，且只此一次。
    expect(api.sinceSeqs, [null, 2]);
    // 这一页原样保留：事件带的坏真相没被当成"改好了"。
    expect(find.text('同意'), findsOneWidget);
    expect(find.text('已同意'), findsNothing);
  });
}
