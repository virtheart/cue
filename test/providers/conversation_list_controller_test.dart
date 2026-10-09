import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:palink/api/conversation_api.dart';
import 'package:palink/models/conversation.dart';
import 'package:palink/models/user.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/providers/chat_providers.dart';
import 'package:palink/providers/realtime_providers.dart';
import 'package:palink/realtime/realtime_event.dart';

/// 列表控制器只吃 `listAll`；别的端点本文件碰不到，给响亮失败而不是假成功。
class _FakeConversationApi implements ConversationApi {
  _FakeConversationApi(this.records);

  /// 后端此刻会给的那份列表。用例中途换掉它 = 换账号/服务端口径变化。
  List<Conversation> records;
  int listAllCalls = 0;

  /// 下一次（且仅下一次）`listAll` 抛错；模拟刷新失败。
  bool failNextListAll = false;

  @override
  Future<List<Conversation>> listAll() async {
    listAllCalls++;
    if (failNextListAll) {
      failNextListAll = false;
      throw StateError('后端挂了');
    }
    return records;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('本用例不该调 ${invocation.memberName}');
}

final DateTime _t0900 = DateTime(2026, 10, 9, 9);
final DateTime _t0930 = DateTime(2026, 10, 9, 9, 30);
final DateTime _t1000 = DateTime(2026, 10, 9, 10);
final DateTime _t1100 = DateTime(2026, 10, 9, 11);

Conversation _c1({int unread = 2, DateTime? at}) => Conversation(
  id: 'c1',
  agentId: 16,
  lastSeq: 4,
  unread: unread,
  agentName: '行前助理',
  agentAvatar: 'assets/images/agent_1.png',
  agentAvatarKey: 'images/agent_1.png',
  lastDigest: '旧摘要',
  lastType: 'TEXT',
  lastMessageAt: at ?? _t0900,
);

Conversation _c2({int unread = 0}) => Conversation(
  id: 'c2',
  agentId: 15,
  lastSeq: 2,
  unread: unread,
  agentName: 'Researcher',
  agentAvatar: 'assets/images/agent_2.png',
  agentAvatarKey: 'images/agent_2.png',
  lastDigest: '另一条的摘要',
  lastType: 'TEXT',
  lastMessageAt: _t1000,
);

MessageCreatedEvent _created({
  required String conversationId,
  required int seq,
  String senderType = 'AGENT',
  String digest = '新到的消息',
  String type = 'TEXT',
  DateTime? at,
}) => MessageCreatedEvent(
  conversationId: conversationId,
  seq: seq,
  agentId: 16,
  senderType: senderType,
  type: type,
  digest: digest,
  lastMessageAt: (at ?? _t1100).millisecondsSinceEpoch,
);

ProviderContainer _container(_FakeConversationApi api, {String? token}) =>
    ProviderContainer.test(
      overrides: [
        conversationApiProvider.overrideWithValue(api),
        if (token != null) storedTokenProvider.overrideWithValue(token),
      ],
    );

void main() {
  // `clear()` 要碰 TokenStorage（SharedPreferences）与平台绑定：先起绑定、塞假盘。
  TestWidgetsFlutterBinding.ensureInitialized();

  test('首次读取就拉整份列表', () async {
    final api = _FakeConversationApi([_c1(), _c2()]);
    final container = _container(api);

    final conversations = await container.read(conversationListProvider.future);

    expect(conversations.map((c) => c.id), ['c1', 'c2']);
    expect(api.listAllCalls, 1);
  });

  test('refresh() 重取整份列表并落进 state（下拉刷新走这条）', () async {
    final api = _FakeConversationApi([_c1()]);
    final container = _container(api);
    await container.read(conversationListProvider.future);
    expect(api.listAllCalls, 1);

    // 服务端口径变化：别端把未读清零了、还多了一条会话。
    api.records = [_c1(unread: 0), _c2()];
    await container.read(conversationListProvider.notifier).refresh();

    expect(api.listAllCalls, 2);
    final state = container.read(conversationListProvider).value!;
    expect(state.map((c) => c.id), ['c1', 'c2']);
    expect(state.first.unread, 0);
  });

  test('refresh() 失败时保留已有数据，不把看得到的列表换成错误页', () async {
    final api = _FakeConversationApi([_c1()]);
    final container = _container(api);
    await container.read(conversationListProvider.future);

    api.failNextListAll = true;
    await container.read(conversationListProvider.notifier).refresh();

    final state = container.read(conversationListProvider);
    expect(state.value!.map((c) => c.id), ['c1']);
    expect(state.hasError, isFalse);
  });

  test('token 变化（换号/登出）自动重取，不残留上个账号的列表', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeConversationApi([_c1()]);
    final container = _container(api, token: 'token-account-a');
    await container.read(conversationListProvider.future);
    expect(api.listAllCalls, 1);

    // 后端现在给的是另一个人名下的那份列表。
    api.records = [_c2()];
    await container.read(sessionProvider.notifier).clear(); // token -> null

    final next = await container.read(conversationListProvider.future);
    expect(api.listAllCalls, 2);
    expect(next.map((c) => c.id), ['c2']);
    expect(container.read(conversationListProvider).value!.map((c) => c.id), [
      'c2',
    ]);
  });

  test('token 不变时（loadProfile 改写 user）不重取整份列表', () async {
    final api = _FakeConversationApi([_c1()]);
    final container = _container(api, token: 't');
    await container.read(conversationListProvider.future);

    container
        .read(sessionProvider.notifier)
        .replaceUser(const User(id: 19, username: 'tester'));
    await Future<void>.delayed(Duration.zero);

    expect(api.listAllCalls, 1);
  });

  test('applyCreated 命中：字段就地补上、按 lastMessageAt 前移、未读 +1', () async {
    final api = _FakeConversationApi([_c2(), _c1()]); // c2 在前（10:00 > 09:00）
    final container = _container(api);
    await container.read(conversationListProvider.future);

    container
        .read(conversationListProvider.notifier)
        .applyCreated(
          _created(
            conversationId: 'c1',
            seq: 5,
            senderType: 'AGENT',
            digest: '新到的图',
            type: 'IMAGE',
            at: _t1100,
          ),
        );

    final list = container.read(conversationListProvider).value!;
    expect(list.map((c) => c.id), ['c1', 'c2']); // 前移到头部
    final patched = list.first;
    expect(patched.lastSeq, 5);
    expect(patched.lastDigest, '新到的图');
    expect(patched.lastType, 'IMAGE');
    expect(patched.lastMessageAt, _t1100);
    expect(patched.unread, 3); // 2 + 1
    // 没动的字段原样活着
    expect(patched.agentName, '行前助理');
    expect(patched.agentAvatar, 'assets/images/agent_1.png');
    // 头像是成对的两份数据：patch 出来的那份只抄 URL 不抄 key，
    // 这一行重新画出来就是一次新下载（签名串每次响应都在变）。
    expect(patched.agentAvatarKey, 'images/agent_1.png');
    // 乐观更新：一个请求都没发
    expect(api.listAllCalls, 1);
  });

  test('applyCreated 命中的是正在看的会话：未读不动', () async {
    final api = _FakeConversationApi([_c2(), _c1()]);
    final container = _container(api);
    await container.read(conversationListProvider.future);
    container.read(activeConversationIdProvider.notifier).state = 'c1';

    container
        .read(conversationListProvider.notifier)
        .applyCreated(_created(conversationId: 'c1', seq: 5));

    final list = container.read(conversationListProvider).value!;
    expect(list.first.id, 'c1');
    expect(list.first.unread, 2); // 原样
    expect(list.first.lastSeq, 5); // 字段照补
  });

  test('applyCreated 重复 seq（重连补发把同一事件又唤醒一次）：未读与字段都不动', () async {
    final api = _FakeConversationApi([_c2(), _c1()]); // c1 的 lastSeq = 4
    final container = _container(api);
    await container.read(conversationListProvider.future);

    container
        .read(conversationListProvider.notifier)
        // 与 c1 的 lastSeq 相同：没有新消息，只是同一个事件又到了一次。
        .applyCreated(
          _created(conversationId: 'c1', seq: 4, digest: '重复叫醒的摘要'),
        );

    final list = container.read(conversationListProvider).value!;
    expect(list.map((c) => c.id), ['c2', 'c1']); // 排序不动（11:00 本来会把它顶到最前）
    final row = list.last;
    expect(row.unread, 2); // 不许 +2
    expect(row.lastSeq, 4); // 游标原地
    expect(row.lastDigest, '旧摘要'); // 摘要不许被重复事件盖掉
    expect(row.lastMessageAt, _t0900); // 时间不许被推后
    expect(api.listAllCalls, 1); // 幂等守卫不触发重拉
  });

  test('applyCreated 乱序到达的更旧 seq：游标与摘要都不回退', () async {
    final api = _FakeConversationApi([_c2(), _c1()]); // c1 的 lastSeq = 4
    final container = _container(api);
    await container.read(conversationListProvider.future);

    container
        .read(conversationListProvider.notifier)
        // seq 3 < 4：迟到事件（重连补发乱序）不许把列表退回旧状态。
        .applyCreated(
          _created(conversationId: 'c1', seq: 3, digest: '更旧的摘要', at: _t0930),
        );

    final list = container.read(conversationListProvider).value!;
    expect(list.map((c) => c.id), ['c2', 'c1']);
    final row = list.last;
    expect(row.unread, 2); // 不许 +1
    expect(row.lastSeq, 4); // 游标不许回退到 3
    expect(row.lastDigest, '旧摘要');
    expect(row.lastMessageAt, _t0900);
  });

  test('applyCreated 带旧时间戳（乱序/补发）时按 lastMessageAt 落位，不乱序', () async {
    final api = _FakeConversationApi([_c2(), _c1()]);
    final container = _container(api);
    await container.read(conversationListProvider.future);

    container
        .read(conversationListProvider.notifier)
        // 09:30 早于 c2 的 10:00：补的是字段，不是"无脑置顶"。
        .applyCreated(_created(conversationId: 'c1', seq: 5, at: _t0930));

    final list = container.read(conversationListProvider).value!;
    expect(list.map((c) => c.id), ['c2', 'c1']);
    expect(list.last.lastSeq, 5);
    expect(list.last.lastMessageAt, _t0930);
  });

  test('applyCreated 在列表里找不到该会话：整体重拉', () async {
    final api = _FakeConversationApi([_c2()]);
    final container = _container(api);
    await container.read(conversationListProvider.future);
    expect(api.listAllCalls, 1);

    // 服务端其实有这条会话（本地列表旧了）：重拉之后它应该出现。
    api.records = [_c1(), _c2()];
    container
        .read(conversationListProvider.notifier)
        .applyCreated(_created(conversationId: 'c1', seq: 5));
    await Future<void>.delayed(Duration.zero); // 放行 refresh 的异步链

    expect(api.listAllCalls, 2);
    expect(container.read(conversationListProvider).value!.map((c) => c.id), [
      'c1',
      'c2',
    ]);
  });
}
