import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:palink/app.dart';
import 'package:palink/api/agent_api.dart';
import 'package:palink/api/auth_api.dart';
import 'package:palink/api/conversation_api.dart';
import 'package:palink/api/file_api.dart';
import 'package:palink/api/usage_api.dart';
import 'package:palink/api/user_api.dart';
import 'package:palink/config/theme.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/l10n/app_localizations_en.dart';
import 'package:palink/l10n/app_localizations_zh.dart';
import 'package:palink/models/agent.dart';
import 'package:palink/models/conversation.dart';
import 'package:palink/models/login_vo.dart';
import 'package:palink/models/message.dart';
import 'package:palink/models/usage_stats.dart';
import 'package:palink/models/user.dart';
import 'package:palink/network/http.dart';
import 'package:palink/pages/auth/login_page.dart';
import 'package:palink/pages/contacts/contacts_page.dart';
import 'package:palink/pages/profile/profile_page.dart';
import 'package:palink/pages/shell/home_page.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/providers/chat_providers.dart';
import 'package:palink/providers/settings_providers.dart';
import 'package:palink/routes.dart';
import 'package:palink/storage/settings_storage.dart';
import 'package:palink/utils/avatar_source.dart';
import 'package:palink/widgets/agent_avatars.dart';
import 'package:palink/widgets/app_avatar.dart';
import 'package:palink/widgets/app_image.dart';
import 'package:palink/widgets/message_bubble.dart';

/// 列表接口替身：页面与 provider 都走真实链路，只把 `GET /agent/page` 那一跳换掉。
///
/// [records] 换掉那份列表（空态用例给 `const []`）；[pending] 让请求根本不回来，
/// 用来量"数据还没到"那一帧到底画的是什么。
class _FakeAgentApi implements AgentApi {
  _FakeAgentApi({List<Agent>? records, this.pending = false})
    : records = records ?? fakeAgents;

  final List<Agent> records;
  final bool pending;

  @override
  Future<List<Agent>> listAll() =>
      pending ? Completer<List<Agent>>().future : Future.value(records);

  @override
  Future<Agent> detail(int id) async =>
      records.firstWhere((agent) => agent.id == id);
}

/// 让列表第一次就失败，用来验失败态与"重试"这一行。
class _FailingAgentApi implements AgentApi {
  const _FailingAgentApi();

  @override
  Future<List<Agent>> listAll() async =>
      throw const Failure.local(FailureKind.offline);

  @override
  Future<Agent> detail(int id) async =>
      throw const Failure.local(FailureKind.offline);
}

/// 用量接口替身：Tokens tab 的 tab 用例只路过这一页，给一份零记录即可
/// （页面的三态与数字另有 `test/pages/tokens_stats_page_test.dart` 专管）。
class _FakeUsageApi implements UsageApi {
  const _FakeUsageApi();

  @override
  Future<UsageStats> tokens(UsageRange range) async => const UsageStats(
    total: 0,
    input: 0,
    output: 0,
    cached: 0,
    calls: 0,
    agents: [],
  );
}

/// 登录接口替身：换账号那条用例要走真的 `SessionNotifier.login()`，
/// 所以给一个固定 token 与固定用户，不发那一次 HTTP。
class _FakeAuthApi implements AuthApi {
  const _FakeAuthApi();

  @override
  Future<LoginVo> login({
    required String username,
    required String password,
  }) async => const LoginVo(
    token: 'token-account-b',
    user: User(id: 20, username: 'tester-b'),
  );
}

/// 用户接口替身：换头像那一步发出去的是 key 还是 URL，在这里是一个能读到的数，
/// 不用等界面画出来才知道。返回的 user 是后端展好 URL 的那一份。
/// `wrap()` 没指定 userApi 时给会话兜底的那份资料：只有账号，没有头像。
const User _noAvatarUser = User(id: 19, username: 'tester');

class _FakeUserApi implements UserApi {
  _FakeUserApi(this._user);

  final User _user;
  String? sentAvatarKey;

  /// `profile()` 被调了几次：补齐会话这件事必须"一次就够"，
  /// 挂在 build 里每次重画都去拉一遍资料是另一种坏法。
  int profileCalls = 0;

  @override
  Future<User> profile() async {
    profileCalls++;
    return _user;
  }

  @override
  Future<User> updateProfile({required String avatarKey}) async {
    sentAvatarKey = avatarKey;
    return User(
      id: _user.id,
      username: _user.username,
      nickname: _user.nickname,
      avatar: 'https://oss.example.com/cue/$avatarKey',
      // 真实 UserVO 是两个字段一起回的：avatar 是这次现签的地址，avatarKey 才是稳定的那个。
      // 替身只回 avatar，换完头像那一条聊天页就会拿着新地址配旧 key 画图。
      avatarKey: avatarKey,
      // 换头像只换 avatar，其余字段原样带过去——真实 UserVO 返回的是整份资料，
      // 替身少抄一个字段，界面用例就会把它读成 null，差别只在替身这边。
      email: _user.email,
      phone: _user.phone,
      lastLoginTime: _user.lastLoginTime,
    );
  }
}

/// 会话接口替身：open 幂等返回同一条会话，messages 给出覆盖三种渲染类型的样本。
///
/// [records] 是首页列表要摆的那份（空态给 `const []`）；[failListAll] 让列表第一次就失败；
/// [pending] 让列表永不回来。已读游标按后端那条口径影响下一次 `listAll`，见 [_read]。
class _FakeConversationApi implements ConversationApi {
  _FakeConversationApi({
    this.records = fakeConversations,
    this.failListAll = false,
    this.pending = false,
  });

  static const String cid = 'conv-test-1';

  /// 另一个人账号名下的那份列表：换账号那条用例在重新登录前把 [records] 换成它，
  /// 于是"首页该显示谁的会话"是一个看得见的差别，不是调用次数这种间接证据。
  static const List<Conversation> otherAccount = [
    Conversation(
      id: 'c9',
      agentId: 33,
      lastSeq: 1,
      unread: 1,
      agentName: '换号后的会话',
      agentAvatar: 'assets/images/agent_1.png',
      agentAvatarKey: 'system/avatars/agent-1.png',
      lastDigest: '这条不是上个账号的',
      lastType: 'TEXT',
    ),
  ];

  /// `listAll` 被调了几次。区分"真的重取了"和"界面只是没换"。
  int listAllCalls = 0;

  /// 假数据里没有这个 agent 的会话时（通讯录那几行）的兜底：一条固定会话。
  static const Conversation _fallback = Conversation(
    id: cid,
    agentId: 16,
    lastSeq: 3,
    unread: 0,
    agentName: 'Planner',
    agentAvatar: 'assets/agents/agent-planner.png',
    agentAvatarKey: 'system/avatars/planner.png',
  );

  /// 已读上报过的会话与游标。后端用 `unread = lastSeq - 游标` 算未读，替身照这条规矩改口，
  /// "回首页角标掉没掉"才是一个能被验的事实，而不是界面自己数的数。
  final Map<String, int> _read = {};

  /// 首页那一格要摆的会话。换账号那条用例会把它换成 [otherAccount]，所以不是 final。
  List<Conversation> records;

  /// 让 `listAll` 第一次就失败，用来验会话列表的失败态与"重试"这一行。
  final bool failListAll;

  /// 让 `listAll` 永不回来，用来量"数据还没到"那一帧。
  final bool pending;

  static final List<Message> _room = [
    Message.fromJson({
      'id': 'm1',
      'conversationId': cid,
      'seq': 1,
      'senderType': 'AGENT',
      'senderId': 16,
      'type': 'TEXT',
      'content': '帮你排好了',
      'status': 'FINAL',
      'createTime': '2026-10-05T09:41:00.000',
    }),
    Message.fromJson({
      'id': 'm2',
      'conversationId': cid,
      'seq': 2,
      'senderType': 'USER',
      'senderId': 19,
      'type': 'IMAGE',
      'content': '{"url":"assets/agents/agent-planner.png","key":"users/19/202610/shot.png","text":"看这张"}',
      'status': 'FINAL',
      'createTime': '2026-10-05T09:42:00.000',
    }),
    Message.fromJson({
      'id': 'm3',
      'conversationId': cid,
      'seq': 3,
      'senderType': 'AGENT',
      'senderId': 16,
      'type': 'ORDER',
      'content': '{"title":"东京行前采购","status":"待支付","amount":"¥1,280.00","items":[{"name":"Skyliner 车票 ×2","price":"¥1,200"}]}',
      'status': 'FINAL',
      'createTime': '2026-10-05T09:43:00.000',
    }),
  ];

  /// 报给后端的最大游标：会话页读完消息就该把它推上去。
  int get readCursor => _read.values.fold(0, (a, b) => a > b ? a : b);

  @override
  Future<Conversation> open(int agentId) async {
    // 假数据里有这个 agent 的会话就照那条回：后端也是一个 agent 一条会话，
    // 已读游标与首页角标才落在同一条上。
    for (final conversation in records) {
      if (conversation.agentId == agentId) return conversation;
    }
    return Conversation(
      id: _fallback.id,
      agentId: agentId,
      lastSeq: _fallback.lastSeq,
      unread: _fallback.unread,
      agentName: _fallback.agentName,
      agentAvatar: _fallback.agentAvatar,
      agentAvatarKey: _fallback.agentAvatarKey,
    );
  }

  @override
  Future<List<Message>> messages(
    String conversationId, {
    int? sinceSeq,
    int? beforeSeq,
    int limit = 50,
  }) async => _room.where((m) => sinceSeq == null || m.seq > sinceSeq).toList();

  @override
  Future<Message> send(
    String conversationId, {
    required String content,
  }) async => _room.last;

  @override
  Future<void> markRead(String conversationId, int seq) async {
    final reported = _read[conversationId] ?? 0;
    _read[conversationId] = seq > reported ? seq : reported;
  }

  @override
  Future<List<Conversation>> listAll() async {
    listAllCalls++;
    if (pending) return Completer<List<Conversation>>().future;
    if (failListAll) throw const Failure.local(FailureKind.offline);
    return [for (final conversation in records) _afterRead(conversation)];
  }

  /// 按后端口径把已读游标算进未读：报过游标的会话只剩 `lastSeq - 游标` 条没看。
  Conversation _afterRead(Conversation conversation) {
    final read = _read[conversation.id];
    if (read == null) return conversation;
    final unread = conversation.lastSeq - read;
    return Conversation(
      id: conversation.id,
      agentId: conversation.agentId,
      lastSeq: conversation.lastSeq,
      unread: unread > 0 ? unread : 0,
      agentName: conversation.agentName,
      agentAvatar: conversation.agentAvatar,
      lastDigest: conversation.lastDigest,
      lastType: conversation.lastType,
      lastMessageAt: conversation.lastMessageAt,
    );
  }
}

/// 会话接口的翻页替身：只替掉 `Http` 那一跳，`ConversationApi.listAll` 的翻页逻辑本体照跑。
///
/// 覆盖 `get` 而不是给 dio 塞适配器：不引新依赖，也顺带绕开"有没有网"那次插件调用，
/// 它和这里要验的东西无关。
class _FakeHttp extends Http {
  _FakeHttp(this._pageOf) : super(token: () => null);

  /// 后端 `IPage` 的形状：第几页给哪些记录。
  final Map<String, dynamic> Function(int current) _pageOf;

  /// 请求轨迹，用来断言端点写法与翻页参数。
  final List<String> paths = [];
  final List<Map<String, dynamic>> queries = [];

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic data) decode,
  }) async {
    paths.add(path);
    queries.add(query ?? const {});
    return decode(_pageOf((query?['current'] as int?) ?? 1));
  }
}

/// 只记录上传轨迹的假网络层：证明 multipart 那条通道被正确调用。
class _FakeUploadHttp extends Http {
  _FakeUploadHttp() : super(token: () => null);

  final List<String> paths = [];
  final List<String> filenames = [];
  final List<int> byteLengths = [];

  @override
  Future<T> postFile<T>(
    String path, {
    required List<int> bytes,
    required String filename,
    required T Function(dynamic data) decode,
  }) async {
    paths.add(path);
    filenames.add(filename);
    byteLengths.add(bytes.length);
    // FileVO 没有 url 了：桶是私有的，上传响应给不出能长期用的地址，只回 key。
    return decode(const {
      'key': 'users/19/202610/uuid.png',
      'size': 2892,
      'width': 1024,
      'height': 768,
      'contentType': 'image/png',
    });
  }
}

/// 上传那一步就失败的假网络层：证明失败发生在写接口之前。
class _FailingUploadHttp extends Http {
  _FailingUploadHttp() : super(token: () => null);

  @override
  Future<T> postFile<T>(
    String path, {
    required List<int> bytes,
    required String filename,
    required T Function(dynamic data) decode,
  }) => throw const Failure.local(FailureKind.offline);
}

/// 让上传卡在半路的假网络层：验"上传中再点头像"必须真有一个在跑的流程，
/// 不然两次点击都当场完事，测到的是"点了两下"而不是"重入"。
class _SlowUploadHttp extends Http {
  _SlowUploadHttp() : super(token: () => null);

  final Completer<void> _gate = Completer<void>();

  /// `postFile` 被进来几次。重入保护失效就是 2。
  int postFileCalls = 0;

  /// 放闸：让用例会末能收干净，不留一个永不完成的 Future 过 teardown。
  void release() => _gate.complete();

  @override
  Future<T> postFile<T>(
    String path, {
    required List<int> bytes,
    required String filename,
    required T Function(dynamic data) decode,
  }) async {
    postFileCalls++;
    await _gate.future;
    return decode(const {
      'key': 'users/19/202610/slow.png',
      'url': 'https://oss.example.com/cue/users/19/202610/slow.png',
      'size': 1,
      'width': 0,
      'height': 0,
      'contentType': 'image/png',
    });
  }
}

/// 上传与写接口共用的假网络层：两跳记在同一个 `calls` 里。
///
/// `_FakeUploadHttp` 与 `_FakeUserApi` 各记各的，谁也看不见谁的顺序，
/// "先传后写、各只有一次"只有摆在一条轨迹上才是一句能证伪的话。
/// 这里也让 `GET /user/profile` 走真 `UserApi`：进页面自己拉的那一次得先出现在轨迹上，
/// 否则"只发了一次写接口"会被"页面刷新时又拉了一遍"混过去。
class _SequencedHttp extends Http {
  _SequencedHttp() : super(token: () => null);

  /// 形如 `POST /file/upload` 的调用轨迹，按发生的先后排。
  final List<String> calls = [];

  /// PUT 的 body：证明写上去的是上传响应里那个 key，不是 URL、也不是本地猜的。
  final List<Map<String, dynamic>?> putBodies = [];

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic data) decode,
  }) async {
    calls.add('GET $path');
    // 库里现在挂的还是旧头像：换成功之后界面必须是 PUT 响应那一份。
    return decode(const {
      'id': 19,
      'username': 'tester',
      'avatar': 'https://oss.example.com/cue/users/19/202610/old.png',
      'avatarKey': 'users/19/202610/old.png',
    });
  }

  @override
  Future<T> postFile<T>(
    String path, {
    required List<int> bytes,
    required String filename,
    required T Function(dynamic data) decode,
  }) async {
    calls.add('POST $path');
    // 上传只回 key：私有桶给不出可长期使用的 url，FileVO 里也没有这个字段了。
    return decode(const {
      'key': 'users/19/202610/uuid.png',
      'size': 2892,
      'width': 1024,
      'height': 768,
      'contentType': 'image/png',
    });
  }

  @override
  Future<T> put<T>(
    String path, {
    Map<String, dynamic>? body,
    required T Function(dynamic data) decode,
  }) async {
    calls.add('PUT $path');
    putBodies.add(body);
    return decode(const {
      'id': 19,
      'username': 'tester',
      'avatar': 'https://oss.example.com/cue/users/19/202610/uuid.png',
      'avatarKey': 'users/19/202610/uuid.png',
    });
  }
}

/// 只在写接口那一跳使坏的假网络层：第一次 PUT 必败，之后照 [_SequencedHttp] 放行。
///
/// 头像那条链上唯一会出现的"部分写"状态是图已经落了桶、资料没改成。
/// 这里只替 `put`，GET 与上传都跟基类一模一样，所以界面停在 old.png
/// 是"会话没被盖进去"的可见差别，不是调用次数那种间接证据。
/// 轨迹仍然记进同一条 `calls`，包括失败那一次——"败在哪一步"也得数得出来。
class _FlakyPutHttp extends _SequencedHttp {
  /// 还剩几次 PUT 要抛失败。用例起手设 1，第二次就正常成功。
  int putFailuresRemaining = 1;

  @override
  Future<T> put<T>(
    String path, {
    Map<String, dynamic>? body,
    required T Function(dynamic data) decode,
  }) {
    if (putFailuresRemaining > 0) {
      putFailuresRemaining--;
      // 基类只在放行那一支记账，所以失败这一次得自己补上——败在哪一跳也要数得出来。
      calls.add('PUT $path');
      putBodies.add(body);
      return Future<T>.error(const Failure.local(FailureKind.offline));
    }
    return super.put(path, body: body, decode: decode);
  }
}

/// 假的取图来源：result 为 null 表示用户取消。
class _StubAvatarSource implements AvatarSource {
  const _StubAvatarSource({this.result});

  final PickedImage? result;

  @override
  Future<PickedImage?> fromCamera() async => result;

  @override
  Future<PickedImage?> fromGallery() async => result;
}

/// 记下走了哪个入口的假取图源：两个入口返回的是同一份图，
/// 抽屉里"拍照"和"从相册选择"接反了界面照样绿——只有这条轨迹能发现。
/// 一律返回 null（等于取消），这样它只回答"点了哪一项"，不牵进上传那一段。
class _RecordingAvatarSource implements AvatarSource {
  final List<String> calls = [];

  @override
  Future<PickedImage?> fromCamera() async {
    calls.add('camera');
    return null;
  }

  @override
  Future<PickedImage?> fromGallery() async {
    calls.add('gallery');
    return null;
  }
}

/// 取图那一步真的抛了的假来源：`AvatarSource` 的契约是"取消才返回 null，其它失败直接抛"，
/// 所以这条路径必须有用例。两个方法抛同一个错误，用例里换哪个入口都一样。
class _ThrowingAvatarSource implements AvatarSource {
  const _ThrowingAvatarSource(this.error);

  final Object error;

  @override
  Future<PickedImage?> fromCamera() async => throw error;

  @override
  Future<PickedImage?> fromGallery() async => throw error;
}

/// 只记录 PUT 轨迹的假网络层：证明自助改资料真的走 PUT、端点写法与 body 的字段名。
///
/// `_FakeUserApi` 把整个接口都替掉了，真实 `UserApi.updateProfile` 里那三样
/// （方法、路径、body 的 key）反而没人管——后端 DTO 就叫 `avatar`，写错一个字母是 400。
class _FakeProfileHttp extends Http {
  _FakeProfileHttp() : super(token: () => null);

  final List<String> paths = [];
  final List<Map<String, dynamic>?> bodies = [];

  @override
  Future<T> put<T>(
    String path, {
    Map<String, dynamic>? body,
    required T Function(dynamic data) decode,
  }) async {
    paths.add(path);
    bodies.add(body);
    return decode(const {
      'id': 19,
      'username': 'tester',
      'avatar': 'https://oss.example.com/cue/users/19/202610/n.png',
      'avatarKey': 'users/19/202610/n.png',
    });
  }
}

/// 一条会话记录的后端 JSON。字段名与 `ConversationVO` 一致：头像是本次现签的直链，
/// `agentAvatarKey` 是同一张图的对象 key。
Map<String, dynamic> _conversationRecord(String id) => {
  'id': id,
  'agentId': 16,
  'lastSeq': 3,
  'unread': 1,
  'agentName': 'Planner',
  'agentAvatar':
      'http://rustfs.local/avatar/agent-16.png?X-Amz-Signature=deadbeef',
  'agentAvatarKey': 'system/avatars/agent-16.png',
  'lastDigest': '[图片]',
  'lastType': 'IMAGE',
  'lastMessageAt': '2026-10-05T09:41:00.000',
};

Map<String, dynamic> _conversationPage(
  List<Map<String, dynamic>> records, {
  required int total,
}) => {'records': records, 'total': total};

Agent _agent(
  int id,
  String name,
  String prompt,
  List<String> avatars,
  List<String> avatarKeys,
) => Agent(
  id: id,
  name: name,
  avatars: avatars,
  avatarKeys: avatarKeys,
  status: 'CREATED',
  systemPrompt: prompt,
  updateTime: DateTime(2026, 10, 5, 9, 41),
);

/// 通讯录 Agent tab 的假数据。顺序与头像路径沿用原来的那份：第 7 行仍是群组（4 个头像），
/// 头像取第一个，那条 52×52 的占位断言才量得到同一行。
/// `avatarKeys` 与头像一一对齐——后端就是这两个字段成对给的，替身不许只回一半。
final List<Agent> fakeAgents = [
  _agent(
    1,
    'Planner',
    '已排好本周三趟行程',
    ['assets/agents/agent-planner.png'],
    ['system/avatars/planner.png'],
  ),
  _agent(
    2,
    'Researcher',
    '找到 3 篇相关资料',
    ['assets/agents/agent-researcher.png'],
    ['system/avatars/researcher.png'],
  ),
  _agent(
    3,
    'Coder',
    '构建通过，等你确认',
    ['assets/agents/agent-coder.png'],
    ['system/avatars/coder.png'],
  ),
  _agent(
    4,
    'Designer',
    '更新了首页视觉稿',
    ['assets/agents/agent-designer.png'],
    ['system/avatars/designer.png'],
  ),
  _agent(
    5,
    'Data',
    '导出了上月的用量报表',
    ['assets/agents/agent-data.png'],
    ['system/avatars/data.png'],
  ),
  _agent(
    6,
    'Security',
    '发现 2 处待处理告警',
    ['assets/agents/agent-security.png'],
    ['system/avatars/security.png'],
  ),
  _agent(
    7,
    '东京之行',
    '行程、预算、资料都在同步',
    [
      'assets/agents/agent-planner.png',
      'assets/agents/agent-researcher.png',
      'assets/agents/agent-creative.png',
      'assets/agents/agent-support.png',
    ],
    [
      'system/avatars/planner.png',
      'system/avatars/researcher.png',
      'system/avatars/creative.png',
      'system/avatars/support.png',
    ],
  ),
  _agent(
    8,
    'Creative',
    '生成了 5 条文案备选',
    ['assets/agents/agent-creative.png'],
    ['system/avatars/creative.png'],
  ),
  _agent(
    9,
    'Support',
    '已回复 4 条工单',
    ['assets/agents/agent-support.png'],
    ['system/avatars/support.png'],
  ),
];

/// 首页会话列表的假数据：一条有未读、一条是图片类型（没有 lastDigest，摘要词由界面查）。
/// 顺序即后端 `lastMessageAt` 倒序，客户端不自己排。
const List<Conversation> fakeConversations = [
  Conversation(
    id: 'c1',
    agentId: 16,
    lastSeq: 4,
    unread: 2,
    agentName: '行前助理',
    agentAvatar: 'assets/images/agent_1.png',
    agentAvatarKey: 'system/avatars/agent-1.png',
    lastDigest: '我下周三从上海去东京',
    lastType: 'TEXT',
  ),
  Conversation(
    id: 'c2',
    agentId: 15,
    lastSeq: 2,
    unread: 0,
    agentName: 'Researcher',
    agentAvatar: 'assets/images/agent_2.png',
    agentAvatarKey: 'system/avatars/agent-2.png',
    lastType: 'IMAGE',
  ),
];

/// 默认把列表接口换成成功的那份；要测失败态就传 [agentApi]，测会话列表那一格就传 [conversationApi]。
///
/// [sessionToken] 给会话一个起始 token：`storedTokenProvider` 是 `main.dart` 唯一的注入口，
/// `SessionNotifier.build()` 读它，所以这是"把已登录状态带进测试"的合法姿势。
/// [authApi] 只在真要走一遍登录的用例里传，不传就不碰这个 override（其余用例的登录面保持原样）。
/// [userApi]/[fileApi]/[avatarSource] 是换头像那三步的注入位，同样只在传了的时候才 override：
/// 不传的用例一个相册/相机都不会碰。
/// [container] 给的是"外面已经建好并 override 过的容器"：偏好要在 `build()` 之前就预读好，
/// 而 `ProviderScope` 的 override 只能在建 scope 时给，所以那种用例自己建容器再传进来。
/// 传了 container 就不再套替身 override——这条路是给不碰接口的用例走的，别两边都给。
/// 这不是提醒而是硬约束：函数体开头有条 assert，真传了会被直接拦下，
/// 免得用例看着在自己注入的替身上跑、实际连的是真实接口。
Widget wrap(
  GoRouter router, {
  AgentApi? agentApi,
  ConversationApi? conversationApi,
  UsageApi? usageApi,
  AuthApi? authApi,
  UserApi? userApi,
  FileApi? fileApi,
  AvatarSource? avatarSource,
  String? sessionToken,
  ProviderContainer? container,
}) {
  assert(
    container == null ||
        (agentApi == null &&
            conversationApi == null &&
            usageApi == null &&
            authApi == null &&
            userApi == null &&
            fileApi == null &&
            avatarSource == null &&
            sessionToken == null),
    '传了 container 就别再传注入的 api/会话参数，它们会被忽略',
  );
  final child = PalinkApp(router: router);
  if (container != null) {
    return UncontrolledProviderScope(container: container, child: child);
  }
  return ProviderScope(
    overrides: [
      agentApiProvider.overrideWithValue(agentApi ?? _FakeAgentApi()),
      conversationApiProvider.overrideWithValue(
        conversationApi ?? _FakeConversationApi(),
      ),
      // Tokens tab 的页面一建就往这个接口要数：不 override 的话，
      // "点一下底栏"那些用例会拿着真 Http 去连真后端。
      usageApiProvider.overrideWithValue(usageApi ?? const _FakeUsageApi()),
      if (authApi != null) authApiProvider.overrideWithValue(authApi),
      // 换头像那三步吃的就是这三个注入位：不传时保持现状（走真 provider），
      // 免得别的用例意外连上真实接口去查相册。
      // 应用根现在会在冷启动补一次 /user/profile（`PalinkApp._hydrateSession`），
      // 所以默认也得有个替身：不传就用这份"只有账号名、没有头像"的，
      // 别让任何一个用例真的连出去。
      userApiProvider.overrideWithValue(userApi ?? _FakeUserApi(_noAvatarUser)),
      if (fileApi != null) fileApiProvider.overrideWithValue(fileApi),
      if (avatarSource != null)
        avatarSourceProvider.overrideWithValue(avatarSource),
      if (sessionToken != null)
        storedTokenProvider.overrideWithValue(sessionToken),
    ],
    child: child,
  );
}

/// 头像卡那层可点件的 `onTap`。
///
/// 卡片类是页面私有的（`_AvatarCard`），测试里点不到它的类型，只能从它渲染出来的头像
/// 往上找那层 `InkWell`。这条 helper 只为一件事服务：区分**禁用**（onTap 为空——没水花，
/// 读屏也不会把它报成"可点的按钮"）与**可点但流程里直接 return**（两样都照旧，用户只
/// 觉得界面坏了）。规格 §3.4 要的是前者。
VoidCallback? avatarCardTapHandler(WidgetTester tester) => tester
    .widget<InkWell>(
      find.ancestor(
        of: find.byType(AppAvatar).first,
        matching: find.byType(InkWell),
      ),
    )
    .onTap;

/// 单独渲染一个头像要有主题、MediaQuery 与文字方向，才量得出它在真机上的形状。
///
/// 这里**只装浅色那一份 theme，且不给 darkTheme**：组件级用例量的就是 `brightness`
/// 这一档的 token，和 app 当前的默认档（深色，走 `wrap()` → `themeModeProvider`）解耦。
/// 别把它"顺手"改成跟 app 默认一致——那条耦合会让断言在两个档位之间漂，
/// 看着像过、其实比的是另一套色。要量深色就把 brightness 传成 dark。
Widget _avatarHost(Widget avatar, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildAppTheme(brightness: brightness),
      home: Scaffold(body: Center(child: avatar)),
    );

/// 取 AppAvatar 里的那一类东西（色块占位 / 图片 / 裁切），避免量到脚手架自己的节点。
Finder _insideAvatar(Finder matching) =>
    find.descendant(of: find.byType(AppAvatar), matching: matching);

/// 一条文本消息：气泡的渲染用例只关心"谁发的、正文是什么、写到哪一步"，其余字段照后端契约给全。
Message _textMessage({
  required String senderType,
  required String content,
  String status = 'FINAL',
}) => Message.fromJson({
  'id': 'm-md',
  'conversationId': 'conv-md',
  'seq': 1,
  'senderType': senderType,
  'type': 'TEXT',
  'content': content,
  'status': status,
  'createTime': '2026-10-05T09:41:00.000',
});

/// 某一行的字号，从渲染出来的 span 树上取：`Text` 在建 RichText 之前就把主题样式解到了
/// span 上，所以这里量到的就是真画到屏幕上的数，不必猜渲染器内部用的是哪种部件。
double _fontSizeOf(WidgetTester tester, String label) {
  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    final size = _spanFontSize(paragraph.text, label);
    if (size != null) {
      return size;
    }
  }
  throw StateError('界面上没有含有「$label」的那一行');
}

double? _spanFontSize(InlineSpan span, String label) {
  if (span is! TextSpan) {
    return null;
  }
  if (span.text?.contains(label) ?? false) {
    return span.style?.fontSize;
  }
  for (final child in span.children ?? const <InlineSpan>[]) {
    final size = _spanFontSize(child, label);
    if (size != null) {
      return size;
    }
  }
  return null;
}

/// 组件级气泡宿主：真主题 + 真 l10n（气泡那行相对时间走 gen-l10n 的键），
/// 外面套可滚容器是因为会话里那列本来就滚得动——不把"文档比一屏高"当成溢出。
Widget _bubbleHost(List<Message> messages, {String? senderName}) => MaterialApp(
  theme: buildAppTheme(),
  locale: const Locale('zh'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final message in messages)
            MessageBubble(
              message: message,
              avatarKey: null,
              senderName: senderName,
            ),
        ],
      ),
    ),
  ),
);

/// 列表自己那支转圈。`RefreshIndicator` 还带着一支自己的指示器（在 ListView 之外，
/// 不拖就看不见），别把它当成"数据还没到"的证据。
final Finder _listSpinner = find.descendant(
  of: find.byType(ListView),
  matching: find.byType(CircularProgressIndicator),
);

/// 旧品牌名 `CUE`：只认独立单词，前后不许再粘字母（`cue_message` 这类表名是有意保留的，
/// 也不在文案里；这条是给"用户看得见的那一层"设的界，见 docs/brand-palink.md）。
final RegExp _staleBrand = RegExp(
  r'(?<![A-Za-z])cue(?![A-Za-z])',
  caseSensitive: false,
);

void main() {
  testWidgets('没有 token 时启动落在登录页', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.login)),
    );
    await tester.pumpAndSettle();

    expect(find.text('登录 PA联界'), findsOneWidget);
    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
  });

  testWidgets('登录页会校验输入，密码可切换显隐', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.login)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(find.text('请输入用户名'), findsOneWidget);
    expect(find.text('请输入密码'), findsOneWidget);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'tester');
    await tester.enterText(fields.last, 'secret');
    await tester.pumpAndSettle();
    expect(find.text('请输入用户名'), findsNothing);
    expect(find.text('请输入密码'), findsNothing);
    final passwordInput = find.descendant(
      of: fields.last,
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(passwordInput).obscureText, isTrue);

    await tester.tap(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(passwordInput).obscureText, isFalse);
    expect(find.byTooltip('隐藏密码'), findsOneWidget);
  });

  testWidgets('登录页在窄屏和键盘弹出时仍可滚动到提交按钮', (tester) async {
    tester.view.physicalSize = const Size(960, 1704); // 320×568
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.login)),
    );
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 900); // 300 逻辑像素的键盘
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    final button = find.widgetWithText(FilledButton, '登录');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(button, findsOneWidget);
  });

  // Task 5 记下、Task 8 没收掉的那一条：英文文案在测试默认画布（800×600，短）上把表单那一段
  // 撑溢出二十几像素，而其余登录页用例都跑在手机画布上，等于 CI 里没人渲染过默认画布的英文界面。
  // 表单那一段现在是真的能滚：这一条既钉"没有溢出异常"，也钉"滚得到提交按钮"。
  testWidgets('英文登录页在默认的短画布上不溢出，滚得到提交按钮', (tester) async {
    SharedPreferences.setMockInitialValues({'locale': 'en'});
    final stored = await SettingsStorage.read();
    final container = ProviderContainer(
      overrides: [storedSettingsProvider.overrideWithValue(stored)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.login),
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    final labels = AppLocalizationsEn();
    final button = find.widgetWithText(FilledButton, labels.loginSubmit);
    expect(find.text(labels.loginTitle), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 「能滚」要有个可量的样子：这一段真的比视口高，滚到底才看得见那颗按钮。
    // `.first` 是页面外层那一个 Scrollable——深度优先先碰到它，文本框自己那些都在它下面。
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0.0));

    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(button, findsOneWidget);
    expect(
      tester.getRect(button).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(LoginPage)).bottom),
    );
  });

  testWidgets('深色档下登录页用的是暗色 surface', (tester) async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    final stored = await SettingsStorage.read();
    final container = ProviderContainer(
      overrides: [storedSettingsProvider.overrideWithValue(stored)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.login),
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    final scheme = Theme.of(tester.element(find.byType(LoginPage))).colorScheme;
    expect(
      Theme.of(tester.element(find.byType(LoginPage))).brightness,
      Brightness.dark,
    );
    // 暖黑 #11110F：不是纯黑，也不该是浅色档的米白
    expect(scheme.surface, isNot(same(const Color(0xFFF7F6F2))));
  });

  // 登录页是最后一个还在写死色的界面（Task 8）：两档主题 × 两种语言都在手机画布上真画一遍。
  // 期望色一律从 `buildAppTheme(brightness:)` 现取、期望文案从 `AppLocalizations` 现取：
  // 页面里再冒出一个 `Colors.white`/字面色值，就会在这一格红。
  testWidgets('登录页两档主题、两种语言都画得出来，取色全部来自主题', (tester) async {
    // 手机画布：默认 800×600 是横屏比例，四格矩阵要按真机比例铺；横屏下的英文溢出另有专条钉。
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final ThemeMode mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final String languageCode in ['zh', 'en']) {
        final AppLocalizations labels = languageCode == 'zh'
            ? AppLocalizationsZh()
            : AppLocalizationsEn();
        final String reason = '$mode/$languageCode';
        SharedPreferences.setMockInitialValues({
          'theme_mode': mode.name,
          'locale': languageCode,
        });
        final stored = await SettingsStorage.read();
        final container = ProviderContainer(
          overrides: [storedSettingsProvider.overrideWithValue(stored)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          wrap(
            createAppRouter(initialLocation: RoutePath.login),
            container: container,
          ),
        );
        await tester.pumpAndSettle();

        final context = tester.element(find.byType(LoginPage));
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        expect(
          theme.brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
          reason: reason,
        );
        // 页面/hero 的墨黑底 → surface：这一页自己画的那两块色块（hero 底 + 滚过头时垫在
        // 后面的那块）都得跟着档位走，一个都不许再是写死的墨色。
        final boxes = tester
            .widgetList<ColoredBox>(
              find.descendant(
                of: find.byType(LoginPage),
                matching: find.byType(ColoredBox),
              ),
            )
            .toList();
        expect(boxes.length, greaterThanOrEqualTo(2), reason: reason);
        expect(
          boxes.map((box) => box.color),
          everyElement(scheme.surface),
          reason: reason,
        );
        // hero 上的正文与次级文字 → onSurface / onSurfaceVariant。
        expect(
          tester.widget<Text>(find.text('PA联界')).style?.color,
          scheme.onSurface,
          reason: reason,
        );
        expect(
          tester.widget<Text>(find.text(labels.loginHeroEyebrow)).style?.color,
          scheme.onPrimaryContainer,
          reason: reason,
        );
        expect(
          tester.widget<Text>(find.text(labels.loginHeroSubtitle)).style?.color,
          scheme.onSurfaceVariant,
          reason: reason,
        );
        // 主按钮：填充面吃 `primary`、文字吃 `onPrimary` —— 品牌契约（工作区根的
        // `docs/brand-palink.md`）里 token 表那行把 Primary 落到 `primary` 角色，Logo 三色表
        // 又限定青松绿「只在按钮/选中/状态上出现」；不是 SnackBar/Tooltip 也在用的 inverse 角色。
        // 这一格钉的是"按钮面/字都取自主题、且默认深色档下它仍是品牌绿那颗 CTA"。
        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(
          button.style?.backgroundColor?.resolve(const <WidgetState>{}),
          scheme.primary,
          reason: reason,
        );
        expect(
          button.style?.foregroundColor?.resolve(const <WidgetState>{}),
          scheme.onPrimary,
          reason: reason,
        );
        // 溢出与未捕获异常（英文标签更长，问题一般只在某一格露）：这里一并收掉。
        expect(tester.takeException(), isNull, reason: reason);
      }
    }
  });

  // 品牌契约（工作区根 `docs/brand-palink.md`「名称与标识」）：用户看得见的文案只叫 PA联界，
  // `cue` 只准留在表名/桶名/目录名那一层（同文档「仍然叫 cue 的东西（有意保留）」）。
  // 2026-10-09 真机 release 包里登录页还印着 `CUE · 智能体工作空间` 和 `CUE / 01`——
  // 改名漏的就是这一层。下面两格一格管 arb（文案的唯一来源），一格管页面（防写死的字绕过 arb）。
  test('两份 arb 的文案值里不再出现独立单词 cue', () {
    for (final path in ['lib/l10n/app_zh.arb', 'lib/l10n/app_en.arb']) {
      final entries =
          jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      for (final key in entries.keys.where((name) => !name.startsWith('@'))) {
        final value = entries[key];
        if (value is! String) continue;
        expect(
          _staleBrand.hasMatch(value),
          isFalse,
          reason: '$path 的 $key 还带旧品牌名：$value',
        );
      }
    }
  });

  testWidgets('登录页画出来的每一句文字都不带旧品牌名', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.login)),
    );
    await tester.pumpAndSettle();

    final shown = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(LoginPage),
            matching: find.byType(Text),
          ),
        )
        .map((text) => text.data ?? '')
        .toList();
    // 空清单会让这条断言白过：先确认这一页真的画了字。
    expect(shown.length, greaterThan(5), reason: '登录页没画出预期的文字');
    final stale = shown.where(_staleBrand.hasMatch).toList();
    expect(stale, isEmpty, reason: '登录页还在画旧品牌名：$stale');
  });

  // 首页那一格原来是智能体列表，Task 7 换成会话列表：这里量的是会话行本身。
  // 智能体行与顶部搜索/添加那几条断言搬进了下面的通讯录用例，没有删。
  testWidgets('首页是会话列表：摘要、未读角标与图片类型占位各自渲染', (tester) async {
    await tester.pumpWidget(wrap(createAppRouter()));
    await tester.pumpAndSettle();

    expect(find.text('行前助理'), findsOneWidget);
    expect(find.text('我下周三从上海去东京'), findsOneWidget);
    // 非文本摘要按当前语言渲染，不把原始 JSON 或空串摆上去
    expect(find.text('[图片]'), findsOneWidget);
    // 未读角标只在有未读的那一行出现
    expect(find.text('2'), findsOneWidget);
    // 顶部只剩标题：搜索与添加跟着智能体列表搬去了通讯录
    expect(find.text('会话'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsNothing);
    expect(find.byIcon(Icons.add), findsNothing);
  });

  testWidgets('通讯录顶部两个 tab，Agent tab 列全部智能体，好友只有空态', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    expect(find.text('通讯录'), findsOneWidget);
    // 玻璃件会渲染活动/非活动两层，所以 tab 标签按 findsWidgets 量。
    // 'Agent' 是专业名词（中英同词），从原来的硬编码标题搬到了这个标签里。
    expect(find.text('Agent'), findsWidgets);
    expect(find.text('好友'), findsWidgets);
    // 从首页搬过来的智能体行：名称 + 系统提示词当副标题
    expect(find.text('Planner'), findsOneWidget);
    expect(find.text('已排好本周三趟行程'), findsOneWidget);
    // 顶部搜索/添加那两个玻璃按钮也一起搬到了这一页
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    // 首页那两行会话文案没跟过来
    expect(find.text('行前助理'), findsNothing);

    await tester.tap(find.text('好友').last);
    await tester.pumpAndSettle();
    expect(find.text('好友还没做'), findsOneWidget);
    // 空态不放假联系人；头部那一排按钮两个 tab 都在（菜单内容按 tab 分，见下面那条用例）
    expect(find.text('Planner'), findsNothing);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  // 头部改成一行三件之后，"Tab 不许占满整宽"这条只能量出来：断言三件事在同一排、
  // 且 Tab 条的宽度小于页面宽度。有人把 GlassTabBar 放回 Column 里，宽度就会顶满。
  testWidgets('通讯录头部一行三件：搜索在左、Tab 居中不占满、添加在右', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    final page = tester.getRect(find.byType(ContactsPage));
    final search = tester.getRect(find.byIcon(Icons.search));
    final add = tester.getRect(find.byIcon(Icons.add));
    // 页面子树里的那一个 GlassTabBar 就是头部这条 inline 条（底部导航在 HomeShell 那侧）
    final tabs = tester.getRect(
      find.descendant(
        of: find.byType(ContactsPage),
        matching: find.byType(GlassTabBar),
      ),
    );

    expect(tabs.width, lessThan(page.width));
    // 同一排：三者垂直中心对得上（±8 容差，按钮与条的高度本就不同）
    expect((search.center - tabs.center).dy.abs(), lessThan(8));
    expect((add.center - tabs.center).dy.abs(), lessThan(8));
    // 左右关系：搜索 | Tab | 添加
    expect(search.right, lessThanOrEqualTo(tabs.left));
    expect(tabs.right, lessThanOrEqualTo(add.left));
  });

  // 两个 tab 共用这一排按钮；差别只在加号菜单的内容——好友那侧给"添加好友"，
  // 不该再把"新建智能体/扫码创建/群组会话"摆到好友 tab 上。
  testWidgets('好友 tab 也有搜索与添加，加号菜单给的是添加好友', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('好友').last);
    await tester.pumpAndSettle();

    expect(find.text('好友还没做'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    expect(find.text('添加好友'), findsOneWidget);
    expect(find.text('新建智能体'), findsNothing);
    expect(find.text('扫码创建'), findsNothing);
    expect(find.text('群组会话'), findsNothing);
  });

  // 玻璃导航栏是浮在内容上的（GlassScaffold.extendBody 默认 true），所以列表必须自己
  // 让出栏的高度；这条断言盯的就是"最后一行永远被压住"那个现象。
  testWidgets('通讯录滚到底，最后一行落在玻璃导航栏之上', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    await tester.fling(find.byType(ListView), const Offset(0, -600), 1200);
    await tester.pumpAndSettle();

    // 底部导航栏占位 = barHeight 64 + verticalPadding 20×2（GlassTabBar.bottom 的 preferredSize），
    // 测试画布安全区为 0，所以栏的上沿在 800 - 104 = 696。
    final last = tester.getRect(find.text('Support').last);
    expect(last.bottom, lessThanOrEqualTo(696));
  });

  // branch 顺序必须还和 routes.dart 里 branch 的顺序对齐（云电脑整条已随产品移除，底栏四格）。
  // 插错一格只会让两个 tab 互换，页面都还在，不点下去根本看不出来。
  testWidgets('底部导航四个 tab 各就各位，点哪一格进哪一页', (tester) async {
    await tester.pumpWidget(wrap(createAppRouter()));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.smart_toy_outlined), findsWidgets);
    expect(find.byIcon(Icons.contacts_outlined), findsWidgets);
    expect(find.byIcon(Icons.donut_small_outlined), findsWidgets);
    expect(find.byIcon(Icons.person_outline), findsWidgets);
    // 四个 tab 只显示图标：不给 label，所以底栏不渲染文案；semanticLabel 四个都得在，读屏靠它念出这一格。
    // 原来这两行是拿 navAgents/navContacts 的字面值去找文本，那个 key 已随首页改版删掉，
    // 现在直接读底栏的配置：标签在不在、顺序对不对（顺序即 routes.dart 的 branch 顺序）、有没有被画成文字。
    final tabBar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
    expect(tabBar.tabs.map((tab) => tab.semanticLabel).toList(), const [
      '会话',
      '通讯录',
      'Tokens',
      '我的',
    ]);
    expect(tabBar.tabs.every((tab) => tab.label == null), isTrue);
    // 挑两个"首屏不该出现"的标签名来验底栏没把文案画出来：'会话' 不能用，它是首页大标题。
    expect(find.text('通讯录'), findsNothing);
    expect(find.text('我的'), findsNothing);
    // 云电脑整条移除后，底栏不该再有任何一格还指向它
    expect(find.text('云电脑'), findsNothing);
    expect(find.byIcon(Icons.desktop_windows_outlined), findsNothing);

    await tester.tap(find.byIcon(Icons.contacts_outlined).last);
    await tester.pumpAndSettle();
    expect(find.text('通讯录'), findsOneWidget);
    expect(find.text('Planner'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.donut_small_outlined).last);
    await tester.pumpAndSettle();
    // 页头标题就是「Tokens」：旧占位的「Tokens 统计」已随页面重做撤掉。
    expect(find.text('Tokens'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.person_outline).last);
    await tester.pumpAndSettle();
    // 「我的」页不再自带语言下拉：语言归设置页管（Task 8 收掉的重复控件）。
    expect(find.text('我的'), findsOneWidget);
    expect(find.byType(DropdownButton<Locale>), findsNothing);
  });

  // 两个新页面各有一条异步数据源，三态都得真的画出来：只验 happy path 的话，
  // 刷新时闪一下空态、或者失败时摆个大白板，都发现不了。
  testWidgets('会话列表拉不到时显示原因并提供重试', (tester) async {
    await tester.pumpWidget(
      wrap(
        createAppRouter(),
        conversationApi: _FakeConversationApi(failListAll: true),
      ),
    );
    await tester.pumpAndSettle();

    // 失败类别按当前语言渲染，不显示后端没有文案时的空白
    expect(find.text('设备当前无网络，请检查网络连接'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('行前助理'), findsNothing);
    expect(find.text('还没有会话'), findsNothing);
  });

  testWidgets('通讯录拉不到时显示原因并提供重试', (tester) async {
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.contacts),
        agentApi: const _FailingAgentApi(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('设备当前无网络，请检查网络连接'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('Planner'), findsNothing);
  });

  testWidgets('会话列表空态一句文案加一个去通讯录的按钮，点了真能过去', (tester) async {
    await tester.pumpWidget(
      wrap(
        createAppRouter(),
        conversationApi: _FakeConversationApi(records: const []),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有会话'), findsOneWidget);
    // 那句"去通讯录"是按钮的标签，不是一行摆着不能点的字。
    final toContacts = find.widgetWithText(FilledButton, '去通讯录找一个 Agent 聊聊');
    expect(toContacts, findsOneWidget);

    await tester.tap(toContacts);
    await tester.pumpAndSettle();
    expect(find.text('通讯录'), findsOneWidget);
    expect(find.text('Planner'), findsOneWidget);
  });

  testWidgets('通讯录空态只有一句文案，不放假智能体', (tester) async {
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.contacts),
        agentApi: _FakeAgentApi(records: const []),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有智能体'), findsOneWidget);
    expect(find.text('Planner'), findsNothing);
  });

  testWidgets('两个列表页数据没回来时只转圈，不闪空态', (tester) async {
    // 让请求根本不回来：这时候能验的就是"那一帧画了什么"，而不是等结果。
    await tester.pumpWidget(
      wrap(
        createAppRouter(),
        conversationApi: _FakeConversationApi(pending: true),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_listSpinner, findsOneWidget);
    expect(find.text('还没有会话'), findsNothing);
    expect(find.text('行前助理'), findsNothing);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.contacts),
        agentApi: _FakeAgentApi(pending: true),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_listSpinner, findsOneWidget);
    expect(find.text('还没有智能体'), findsNothing);
    expect(find.text('Planner'), findsNothing);
  });

  testWidgets('点加号弹出 75% 屏高的圆角抽屉', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    // 第一步：只出选择菜单，不直接弹抽屉
    expect(find.text('新建智能体'), findsOneWidget);
    expect(find.text('扫码创建'), findsOneWidget);
    expect(find.text('群组会话'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);

    await tester.tap(find.text('新建智能体'));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);

    final material = find.descendant(
      of: sheet,
      matching: find.byType(Material),
    );
    // 宽度撑满 360、高度 = 800 的 75%。只给 height 的 SizedBox 会把宽度塌成 0，抽屉看着就是没弹出来。
    expect(tester.getSize(material.first), const Size(360, 600));

    final shape =
        tester.widget<Material>(material.first).shape as RoundedRectangleBorder;
    final radius = shape.borderRadius as BorderRadius;
    expect(radius.topLeft.x, 24);
    expect(radius.topRight.x, 24);
    expect(radius.bottomLeft.x, 0);
    expect(radius.bottomRight.x, 0);

    // 抽屉必须在根 Navigator 上：挂在 tab 分支里会被 GlassScaffold 的 bottomBar 盖住。
    expect(
      find.ancestor(of: sheet, matching: find.byType(HomeShell)),
      findsNothing,
      reason: '抽屉不应挂在 HomeShell（tab 分支）里，否则会被底部导航遮住',
    );
  });

  testWidgets('其余 tab 的页面可直达', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.tokens)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tokens'), findsOneWidget);
  });

  // 会话页现在只收 agentId：会话由页面自己 open，名称与头像都取后端算好的会话字段。
  testWidgets('点智能体进入会话页，三种消息类型各自渲染，返回能回列表', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();

    // 顶部：返回 + 会话对象的名字 + 更多；底部：输入框。
    expect(find.byIcon(Icons.arrow_back_ios_new), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    // 名字三处：顶部那一行 + 对方两条气泡各带一行（谁说的写在每条上，不靠上下文猜）。
    expect(find.text('Planner'), findsNWidgets(3));
    expect(
      find.ancestor(
        of: find.text('Planner'),
        matching: find.byType(MessageBubble),
      ),
      findsNWidgets(2),
    );
    expect(find.text('消息'), findsOneWidget);

    // switch 分派：文本气泡、图文的配文、订单卡的标题与合计都各在自己那块渲染里
    expect(find.text('帮你排好了'), findsOneWidget);
    expect(find.text('看这张'), findsOneWidget);
    expect(find.text('东京行前采购'), findsOneWidget);
    expect(find.text('合计'), findsOneWidget);
    expect(find.text('¥1,280.00'), findsOneWidget);
    // 订单卡的明细行也真的画出来了
    expect(find.text('Skyliner 车票 ×2'), findsOneWidget);
    // 两侧的消息都画头像（各画哪个由下面那条头像用例钉住）
    expect(find.byType(MessageBubble), findsNWidgets(3));

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();
    expect(find.text('Planner'), findsOneWidget);
    expect(find.text('消息'), findsNothing);
  });

  // 自己那一侧的头像取的是会话里那份资料，不是再开一条取图路径：
  // 换完头像 replaceUser 就地改了 sessionProvider，聊天页该立刻跟着变。
  testWidgets('自己发的消息也显示头像，用的是会话里我的那份', (tester) async {
    final container = ProviderContainer(
      overrides: [
        agentApiProvider.overrideWithValue(_FakeAgentApi()),
        conversationApiProvider.overrideWithValue(_FakeConversationApi()),
        storedTokenProvider.overrideWithValue('t'),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(sessionProvider.notifier)
        .replaceUser(
          const User(
            id: 19,
            username: 'tester',
            avatar: 'https://oss.example.com/cue/users/19/me.png',
            avatarKey: 'users/19/me.png',
          ),
        );

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.contacts),
        container: container,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();

    // 替身里 m2「看这张」是 senderType=USER 的那条
    final mine = find.ancestor(
      of: find.text('看这张'),
      matching: find.byType(MessageBubble),
    );
    final myAvatar = find.descendant(
      of: mine,
      matching: find.byType(AppAvatar),
    );

    expect(myAvatar, findsOneWidget);
    expect(
      tester.widget<AppAvatar>(myAvatar).url,
      'https://oss.example.com/cue/users/19/me.png',
    );
    // 自己这侧的 key 也是从会话里那份资料取的：只把 avatar 一路传下去的话，
    // 聊天页里我的头像每次都按新签名重下一遍。
    expect(tester.widget<AppAvatar>(myAvatar).cacheKey, 'users/19/me.png');
    // 尺寸与对方那侧一致：两侧不对称会一眼看出来
    expect(tester.getSize(myAvatar), const Size(28, 28));
    // 自己这侧也带一行名字：昵称没填就回用户名（规则与我的页同一处，见 utils/labels.dart）。
    expect(
      find.descendant(of: mine, matching: find.text('tester')),
      findsOneWidget,
    );
  });

  // 冷启动只把 token 读回来，会话里没有"我是谁"。不补齐这一份，聊天页自己那侧的头像
  // 就得等用户先走进「我的」页才拿得到——他报的就是这个：我的页有、聊天页没有。
  testWidgets('冷启动只带 token 也补齐会话资料，聊天页因此自己那侧有头像', (tester) async {
    final userApi = _FakeUserApi(
      const User(
        id: 19,
        username: 'tester',
        avatar: 'https://oss.example.com/cue/users/19/me.png',
        avatarKey: 'users/19/me.png',
      ),
    );
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.contacts),
        userApi: userApi,
        sessionToken: 't',
      ),
    );
    await tester.pumpAndSettle();
    expect(userApi.profileCalls, 1);

    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();

    final myAvatar = find.descendant(
      of: find.ancestor(
        of: find.text('看这张'),
        matching: find.byType(MessageBubble),
      ),
      matching: find.byType(AppAvatar),
    );
    expect(
      tester.widget<AppAvatar>(myAvatar).url,
      'https://oss.example.com/cue/users/19/me.png',
    );
    // 进过一次聊天页不该又拉一遍资料：补齐是会话级的一次性动作
    expect(userApi.profileCalls, 1);
  });

  // Task 7 Step 4：conversationListProvider 不是 autoDispose，没人 invalidate 就永远不重取。
  // 后端按 `unread = lastSeq - 已读游标` 重算，所以角标该从 2 掉成 1，而不是界面自己抹成 0。
  testWidgets('读完消息回首页，未读角标按后端重算的数掉下去', (tester) async {
    final api = _FakeConversationApi();
    await tester.pumpWidget(wrap(createAppRouter(), conversationApi: api));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.text('行前助理'));
    await tester.pumpAndSettle();
    // 会话由 agentId(16) open 出来，正是列表里那条 c1：读到 seq 3。
    // 名字三处 = 顶部那一行 + 对方两条气泡各一行。
    expect(find.text('行前助理'), findsNWidgets(3));
    expect(api.readCursor, 3);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();

    expect(find.text('2'), findsNothing);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('行前助理'), findsOneWidget);
  });

  // 换账号是"同一个进程里换了个人"：conversationListProvider 不跟着会话重建的话，重新登录后首页会接着
  // 画上个账号的会话，而 lastDigest 是真消息内容，看着就像新数据，只有手动下拉才翻新。
  // 走真链路：带 token 进首页 → 401 那条 clear() → 在登录页以另一个账号登录回首页，全程没有一次下拉。
  testWidgets('会话变化后首页自动重取，不残留上个账号的会话', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = _FakeConversationApi();
    await tester.pumpWidget(
      wrap(
        createAppRouter(),
        conversationApi: api,
        authApi: const _FakeAuthApi(),
        sessionToken: 'token-account-a',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('行前助理'), findsOneWidget);
    expect(api.listAllCalls, 1);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PalinkApp)),
    );
    // 换成另一个人名下的那份列表：重新登录后后端给的就是它
    api.records = _FakeConversationApi.otherAccount;
    // http.dart 的 onUnauthorized 走的就是这同一个 clear()，这里不经界面直接把它触发
    await container.read(sessionProvider.notifier).clear();
    await tester.pumpAndSettle();

    // 会话失效由 app.dart 接回登录页，从这里起就是真实的用户动作（表单 + 提交）
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'tester-b');
    await tester.enterText(fields.last, 'secret');
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();

    // 首页回到台上时列表是自己重取的（没等人下拉），剩下的只有新账号那一条
    expect(api.listAllCalls, greaterThan(1));
    expect(find.text('行前助理'), findsNothing);
    expect(find.text('换号后的会话'), findsOneWidget);
  });

  // —— 消息气泡的文本口径：Agent 发回来的是 Markdown 文档，必须按 md 排；
  //    用户手打的是纯文本，井号星号都该照原样出现 ——

  testWidgets('Agent 的文本消息交给 Markdown 渲染器，自己发的那条仍是纯文本', (tester) async {
    await tester.pumpWidget(
      _bubbleHost([
        _textMessage(senderType: 'AGENT', content: '## 行前清单\n先看 **航班**'),
        _textMessage(senderType: 'USER', content: '## 我也打了两个井号'),
      ]),
    );

    // 只有对方那条进渲染器，而且拿到的是原文（不是界面自己拆出来的碎片）。
    final markdown = find.byType(GptMarkdown);
    expect(markdown, findsOneWidget);
    expect(tester.widget<GptMarkdown>(markdown).data, '## 行前清单\n先看 **航班**');
    // 基础字号跟着气泡走：不传 style 就掉成渲染器自己的默认档，气泡会一眼看出偏小。
    expect(
      tester.widget<GptMarkdown>(markdown).style,
      Theme.of(tester.element(markdown)).textTheme.bodyLarge,
    );
    // Markdown 语法被吃掉：界面上不该再有 `##`、`**` 这些字面量。
    expect(find.textContaining('## 行前清单'), findsNothing);
    expect(find.textContaining('**航班**'), findsNothing);
    // 自己那条一个渲染器都不许有——把用户输入当文档排，井号就成了他打的井号。
    expect(find.text('## 我也打了两个井号'), findsOneWidget);
  });

  testWidgets('Agent 的长文档（标题·列表·代码块·表格）在手机上排得下、不溢出', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _bubbleHost([
        _textMessage(
          senderType: 'AGENT',
          content: '''
### 行前清单

1. 护照
2. IC 卡

| 项目 | 金额 |
| --- | --- |
| Skyliner 车票 | ¥1,200 |

```dart
final total = items.fold(0, (a, b) => a + b);
```
''',
        ),
      ]),
    );
    await tester.pumpAndSettle();

    // 溢出与越界在这类用例里是以异常的形式冒出来的，这里要的就是"没有"。
    expect(tester.takeException(), isNull);
    // 文档语法被吃掉：这段是 Agent 产出的文档，不该把 `###` 和竖线当正文摆出来。
    expect(find.textContaining('###'), findsNothing);
    expect(find.textContaining('| 项目 |'), findsNothing);
    // 四类块各自真落地了：标题、有序列表项、表格单元格、代码正文。
    expect(find.textContaining('行前清单', findRichText: true), findsOneWidget);
    expect(find.textContaining('IC 卡', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('Skyliner 车票', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('items.fold', findRichText: true),
      findsOneWidget,
    );
  });

  // Agent 的回话是同一条 STREAMING 消息被反复覆盖，"半截文档"才是常态：
  // 还没闭合的代码块也要按 Markdown 排下去，而不是等定稿才换成另一副样子。
  testWidgets('Agent 写到一半（代码块没闭合）仍按 Markdown 排且不炸', (tester) async {
    await tester.pumpWidget(
      _bubbleHost([
        _textMessage(
          senderType: 'AGENT',
          status: 'STREAMING',
          content: '先看这段\n```dart\nfinal total = ',
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // 写到一半仍要让人看见它在动：光标跟在正文末尾。
    expect(find.textContaining('▍', findRichText: true), findsOneWidget);
    // 代码块没闭合也不该把三个反引号原样摆到界面上。
    expect(find.textContaining('```'), findsNothing);
  });

  // 渲染器不自带标题字号，它吃主题里的 headlineLarge/Medium/Small（32 / 28 / 24）——
  // 那是网页文档的尺度，摆在手机上的一句话气泡里就是两张大标题压住一行正文。
  // 阶梯钉在 config/theme.dart 的一处常量上，这里钉住它不许回跑到网页尺度。
  testWidgets('Markdown 标题收在正文上下四档内，不沿用网页的 headline 尺度', (tester) async {
    await tester.pumpWidget(
      _bubbleHost([
        _textMessage(
          senderType: 'AGENT',
          content: '# 一级标题\n\n## 二级标题\n\n### 三级标题\n\n#### 四级标题\n\n正文一段',
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(_fontSizeOf(tester, '一级标题'), 20);
    expect(_fontSizeOf(tester, '二级标题'), 18);
    expect(_fontSizeOf(tester, '三级标题'), 17);
    // h4 往下一律与正文同大小，只靠字重分层：手机宽度再降字号就看不出层级了。
    expect(_fontSizeOf(tester, '四级标题'), 16);
    expect(_fontSizeOf(tester, '正文一段'), 16);
  });

  // 每一行本来占整宽：左右各剪掉一个头像列（28+8），中间内容列默认撑满。
  // 不撑满的话，Agent 的一段文档会按字数缩成窄窄一条，宽表格与正文里的图也没地方放。
  testWidgets('消息内容列剪掉两侧头像列宽并撑满', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _bubbleHost([_textMessage(senderType: 'AGENT', content: '短')]),
    );
    await tester.pumpAndSettle();

    // 这一行里唯一带 BoxDecoration 的 Container 就是气泡本体。
    final bubble = find.byWidgetPredicate(
      (widget) => widget is Container && widget.decoration is BoxDecoration,
    );
    // 360 − 行内左右 padding 24 − 两侧各一个头像列 36 = 264（头像只有 28+8，剪它是减法不是量）
    expect(tester.getSize(bubble).width, 264);
  });

  // 正文里嵌的图不许用渲染器自己的取图：交回 AppImage，宽占满内容列、高按原图比例，
  // 解码宽度也收在显示边长上——与全站取图并到同一处。
  testWidgets('Markdown 正文里的图走 AppImage 并限在内容列宽内', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _bubbleHost([
        _textMessage(
          senderType: 'AGENT',
          content: '![航班图](https://oss.example.com/cue/flights.png)',
        ),
      ]),
    );
    await tester.pumpAndSettle();

    final image = find.descendant(
      of: find.byType(GptMarkdown),
      matching: find.byType(AppImage),
    );
    expect(image, findsOneWidget);
    expect(
      tester.widget<AppImage>(image).url,
      'https://oss.example.com/cue/flights.png',
    );
    // 高不写死：正文里的图按原图比例走，别裁成方块。
    expect(tester.widget<AppImage>(image).height, isNull);
    // 画出来就是内容列的净宽（264 − 气泡左右 padding 24），不再按原图尺寸顶破气泡。
    expect(tester.getSize(image).width, 240);
  });

  // 参考图那一条：头像与名称是同一行（都在顶上），内容列排在它们下面。
  // 头像继续底对齐的话，一条长文档会把头像拽到气泡底下，名称就成了没人陪的一行。
  testWidgets('头像与名称同一行，内容列排在它们下面', (tester) async {
    await tester.pumpWidget(
      _bubbleHost([
        _textMessage(senderType: 'AGENT', content: '第一行\n\n第二行\n\n第三行\n\n第四行'),
      ], senderName: '行前助理'),
    );
    await tester.pumpAndSettle();

    final name = find.text('行前助理');
    expect(
      tester.getTopLeft(find.byType(AppAvatar)).dy,
      tester.getTopLeft(name).dy,
    );
    final bubble = find.byWidgetPredicate(
      (widget) => widget is Container && widget.decoration is BoxDecoration,
    );
    expect(
      tester.getTopLeft(bubble).dy,
      greaterThan(tester.getBottomRight(name).dy),
    );
  });

  // 会话页顶部换成单个 AppAvatar 之后，叠放头像这条几何只剩 AgentAvatars 自己还在管
  // （群组会话是 models/agent.dart 里写明的将来态），所以直接在组件级量它，覆盖不丢。
  testWidgets('AgentAvatars 多个头像时叠放：最多露 3 个，簇宽正好包住', (tester) async {
    await tester.pumpWidget(
      _avatarHost(
        const AgentAvatars(
          avatars: [
            'assets/agents/agent-planner.png',
            'assets/agents/agent-researcher.png',
            'assets/agents/agent-creative.png',
            'assets/agents/agent-support.png',
          ],
          avatarKeys: [
            'agents/planner.png',
            'agents/researcher.png',
            'agents/creative.png',
            'agents/support.png',
          ],
          size: 28,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 量三个头像的实际包围盒，而不是头像组件的盒子：盒子永远居中，溢出到右边的簇只有这样才能发现。
    final faces = find.descendant(
      of: find.byType(AgentAvatars),
      matching: find.byType(Image),
    );
    expect(faces, findsNWidgets(3));
    // key 与头像同序：叠放只露前 3 个，两个列表错开一位这里就红——群组接口真接上时
    // 后端给的是一对列表，谁都可能把它们各排各的。
    expect(
      [
        for (final element
            in find
                .descendant(
                  of: find.byType(AgentAvatars),
                  matching: find.byType(AppAvatar),
                )
                .evaluate())
          (element.widget as AppAvatar).cacheKey,
      ],
      ['agents/planner.png', 'agents/researcher.png', 'agents/creative.png'],
    );
    final edges = [
      for (var i = 0; i < faces.evaluate().length; i++)
        tester.getRect(faces.at(i)),
    ];
    final left = edges.map((r) => r.left).reduce((a, b) => a < b ? a : b);
    final right = edges.map((r) => r.right).reduce((a, b) => a > b ? a : b);
    expect((left + right) / 2, closeTo(400, 0.5));
    // 一个头像时就是平铺的一个 AppAvatar，不再叠
    await tester.pumpWidget(
      _avatarHost(
        const AgentAvatars(
          avatars: ['assets/agents/agent-planner.png'],
          avatarKeys: ['agents/planner.png'],
          size: 28,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final single = find.descendant(
      of: find.byType(AgentAvatars),
      matching: find.byType(AppAvatar),
    );
    expect(single, findsOneWidget);
    expect(tester.getSize(single), const Size(28, 28));

    // square 模式（列表行那一格）：叠放后仍收在 size×size 里，占位与单头像 1:1
    await tester.pumpWidget(
      _avatarHost(
        const AgentAvatars(
          avatars: [
            'assets/agents/agent-planner.png',
            'assets/agents/agent-researcher.png',
            'assets/agents/agent-creative.png',
            'assets/agents/agent-support.png',
          ],
          avatarKeys: [
            'agents/planner.png',
            'agents/researcher.png',
            'agents/creative.png',
            'agents/support.png',
          ],
          size: 52,
          square: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AgentAvatars)), const Size(52, 52));
  });

  // 手机画布下量几何：智能体行的分割线让开头像跨过时间列；会话行的分割线走满整行；
  // 群组那行换成单个 AppAvatar 之后占位仍是 52×52。
  testWidgets('列表行的分割线与头像占位', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();

    // 行宽 360 - 左右各 16 = 328，分割线让开头像 52 + 间距 16 → 260；粗细取自 theme 的 dividerTheme
    expect(tester.getSize(find.byType(Divider).first), const Size(260, 0.5));
    // 第 7 行是群组（原本叠 4 个头像），现在取第一个头像，占位仍与单头像一致
    expect(tester.getSize(find.byType(AppAvatar).at(6)), const Size(52, 52));

    // 首页的会话行：分割线由 ListView.separated 给，走满整行宽度
    await tester.pumpWidget(wrap(createAppRouter()));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Divider).first), const Size(360, 0.5));
    expect(tester.getSize(find.byType(AppAvatar).first), const Size(52, 52));
  });

  // 回归：GlassScaffold 不给 Material 祖先，tab 体里的可点件（InkWell）不包一层就直接断言失败。
  // 原来这一条量的是"我的"页的语言下拉，那个控件已随重复入口删掉（语言归设置页），
  // 断言对象换成这一页现在真的在用的 InkWell，回归意图不变。
  testWidgets('我的页在玻璃 tab 里渲染可点件（需要 Material 祖先）', (tester) async {
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.profile)),
    );
    await tester.pumpAndSettle();

    expect(find.text('未登录'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProfilePage),
        matching: find.byType(InkWell),
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });

  // —— 我的页头像卡与换头像流程（Task 6）——
  testWidgets('点头像走相册→上传→写会话，界面换成新头像', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final uploadHttp = _FakeUploadHttp();
    final userApi = _FakeUserApi(
      const User(
        id: 19,
        username: 'tester',
        avatar: 'https://old/a.png',
        avatarKey: 'users/19/old.png',
      ),
    );
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(uploadHttp),
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1, 2, 3], filename: 'shot.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(uploadHttp.paths, ['/file/upload']);
    expect(userApi.sentAvatarKey, 'users/19/202610/uuid.png');
    expect(
      tester.widget<AppAvatar>(find.byType(AppAvatar).first).url,
      'https://oss.example.com/cue/users/19/202610/uuid.png',
    );
    // 界面上那张贴着的头像也得带上 key：只换 URL 的话下一次重画就是又一次下载。
    expect(
      tester.widget<AppAvatar>(find.byType(AppAvatar).first).cacheKey,
      'users/19/202610/uuid.png',
    );
  });

  // 三步链路的顺序与次数只有记在同一条轨迹上才说得清：两个各记各的假件
  // 都能给出"上传一次、写一次"，却答不出"上传完了才写"。
  // 最后那条 URL 断言同时也是"没有乐观更新"：GET 给的是 old.png，
  // 只有 PUT 响应里才是 uuid.png，少调一次 replaceUser 就还挂在 old.png 上。
  testWidgets('换头像的请求顺序：拉资料→上传→写接口，后两跳各只有一次', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final http = _SequencedHttp();
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: UserApi(http),
        fileApi: FileApi(http),
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1, 2, 3], filename: 'shot.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(http.calls, ['GET /user/profile']);

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(http.calls, [
      'GET /user/profile',
      'POST /file/upload',
      'PUT /user/profile',
    ]);
    // 写上去的是上传响应里的 key：库里存 key 不存 URL，也不是本地临时文件名
    expect(http.putBodies.single, {'avatar': 'users/19/202610/uuid.png'});
    expect(
      tester.widget<AppAvatar>(find.byType(AppAvatar).first).url,
      'https://oss.example.com/cue/users/19/202610/uuid.png',
    );
  });

  testWidgets('上传失败时不发写接口，界面给出可重试的句子', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(_FailingUploadHttp()),
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1], filename: 'x.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(userApi.sentAvatarKey, isNull); // 没发出写请求
    expect(find.text('头像没换上，点击重试'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing); // 上传态已收
  });

  // 上传落了桶、写接口没成：这是这条链上唯一会出现的"部分写"状态，规格 §3.4 点名要它。
  // 今天的行为是对的（不写会话、旧头像还在、转环收掉、可以再点），但上一条只覆盖到
  // "上传就失败"，PUT 那一跳后面发生了什么一直没人钉。
  // 用 _SequencedHttp 的子类而不是 _FakeUserApi：old.png 由真的 GET 解出来，
  // "界面还停在旧头像"才是看得见的差别。
  // 最后两行同时钉住失败槽是整槽清的——成功重试之后原因那句和可重试那句都不许留。
  testWidgets('上传成功但写接口失败：旧头像不动，重试成功后两句失败话都收掉', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final http = _FlakyPutHttp();
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: UserApi(http),
        fileApi: FileApi(http),
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1, 2, 3], filename: 'shot.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final zh = AppLocalizationsZh();
    // 界面上那张头像此刻吃的是哪个地址：三次都要比，抽成一格读得清楚。
    String? shownAvatarUrl() =>
        tester.widget<AppAvatar>(find.byType(AppAvatar).first).url;
    expect(
      shownAvatarUrl(),
      'https://oss.example.com/cue/users/19/202610/old.png',
    );

    // 第一次：上传成、PUT 败。
    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(http.calls, [
      'GET /user/profile',
      'POST /file/upload',
      'PUT /user/profile',
    ]);
    // 服务器没改成，会话就不该被盖：界面继续吃 GET 那一份。
    expect(
      shownAvatarUrl(),
      'https://oss.example.com/cue/users/19/202610/old.png',
    );
    expect(find.text(zh.failureOffline), findsOneWidget);
    expect(find.text(zh.profileAvatarFailed), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 第二次：那句「点击重试」真能一路重试到底。
    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(http.calls, [
      'GET /user/profile',
      'POST /file/upload',
      'PUT /user/profile',
      'POST /file/upload',
      'PUT /user/profile',
    ]);
    expect(
      shownAvatarUrl(),
      'https://oss.example.com/cue/users/19/202610/uuid.png',
    );
    expect(find.text(zh.failureOffline), findsNothing);
    expect(find.text(zh.profileAvatarFailed), findsNothing);
  });

  /// 取消选图不算失败：假 source 返回 null 时既不该上传也不该报错。
  testWidgets('取消选图时不发任何请求、不报错', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final uploadHttp = _FakeUploadHttp();
    final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(uploadHttp),
        avatarSource: const _StubAvatarSource(result: null),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('拍照'));
    await tester.pumpAndSettle();

    expect(uploadHttp.paths, isEmpty);
    expect(userApi.sentAvatarKey, isNull);
    expect(find.text('头像没换上，点击重试'), findsNothing);
  });

  // 上一条只覆盖了"选完图又反悔"（`_StubAvatarSource(result: null)`，取图那一步返回 null）。
  // 用户最常用的取消方式其实是把抽屉点没：点遮罩或下滑关掉时 `showModalBottomSheet` 回的是
  // null，走的就是 `if (fromAlbum == null) return null;` 那一支——在它之前没有任何用例覆盖。
  // 少这一条，那一支离崩一次只差一次编辑：把守卫改成只挡 false、或整句删掉让 null 落到
  // 下面那行三元表达式上，抽屉收掉之后才炸（两种改法的实测红与影响面记在 task-6-report
  // 的 Fix round 1 §R1）。
  // 取图源用的是 [_RecordingAvatarSource]：两个入口它都记，"没被碰过"是没往下走的最直接证据。
  testWidgets('点遮罩关掉抽屉算取消：不取图、不上传、不报错', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final uploadHttp = _FakeUploadHttp();
    final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));
    final source = _RecordingAvatarSource();

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(uploadHttp),
        avatarSource: source,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    expect(find.text('从相册选择'), findsOneWidget);

    // 抽屉左上角之外的那一格只有遮罩：点它就是把抽屉关掉，谁都不选。
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(source.calls, isEmpty);
    expect(uploadHttp.paths, isEmpty);
    expect(userApi.sentAvatarKey, isNull);
    expect(find.text('头像没换上，点击重试'), findsNothing);
    // null 不许漏到那行三元表达式里去（漏了是一条没人接的 TypeError）。
    expect(tester.takeException(), isNull);
  });

  // 取图插件报错不等于用户取消：得停手（一个请求都不发），但界面要有交代，
  // 而且交代的绝不能是插件那串内部话。
  // `UnimplementedError` 是 `Error` 不是 `Exception`，`on Exception` 收不到它——
  // 少了单独那一支，这条用例是以"未捕获异常"红掉的，正好就是它要防的事。
  testWidgets('取图插件报错时不发任何请求，只给那句可重试的话', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final Object error in [
      PlatformException(
        code: 'no_available_camera',
        message: 'no available cameras',
      ),
      UnimplementedError(),
    ]) {
      final uploadHttp = _FakeUploadHttp();
      final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));
      await tester.pumpWidget(
        wrap(
          createAppRouter(initialLocation: RoutePath.profile),
          sessionToken: 't0kEN',
          userApi: userApi,
          fileApi: FileApi(uploadHttp),
          avatarSource: _ThrowingAvatarSource(error),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(AppAvatar).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('从相册选择'));
      await tester.pumpAndSettle();

      expect(uploadHttp.paths, isEmpty, reason: '$error');
      expect(userApi.sentAvatarKey, isNull, reason: '$error');
      expect(find.text('头像没换上，点击重试'), findsOneWidget, reason: '$error');
      // 插件原文一个字都不许上界面，异常也不许裸抛到框架去（那会红一整屏）
      expect(find.textContaining('no available cameras'), findsNothing);
      expect(tester.takeException(), isNull, reason: '$error');
    }
  });

  // 抽屉里两项接反（拍照走了相册）在这种"两个入口给同一份图"的替身上是测不出来的，
  // 只能靠记下走了哪一路。
  testWidgets('抽屉两项分别接相册与相机', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final source = _RecordingAvatarSource();
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: _FakeUserApi(const User(id: 19, username: 'tester')),
        fileApi: FileApi(_FakeUploadHttp()),
        avatarSource: source,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();
    expect(source.calls, ['gallery']);

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('拍照'));
    await tester.pumpAndSettle();
    expect(source.calls, ['gallery', 'camera']);
  });

  // 连点两下头像：钉的是用户看得见的那一条——只出现一层抽屉、只传一张图。
  // 别把这条当成重入保护的证据：实测第二下已经落在第一层抽屉的遮罩上，
  // 把 `_changeAvatar` 开头的守卫删掉这条也照样绿。真在跑的流程由下一条盯。
  testWidgets('连点两次头像只开一层抽屉', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final uploadHttp = _FakeUploadHttp();
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: _FakeUserApi(const User(id: 19, username: 'tester')),
        fileApi: FileApi(uploadHttp),
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1], filename: 'x.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.tap(find.byType(AppAvatar).first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('从相册选择'), findsOneWidget);

    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();
    expect(uploadHttp.paths, ['/file/upload']);
  });

  // 上传在路上时再点头像：这一条要的是"真有一个在跑的流程"，所以闸不给开。
  // 用 pumpAndSettle 会等到超时——转圈自己一直在排帧，所以这里手动推几帧。
  testWidgets('上传没回来时再点头像不会起重跑', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final http = _SlowUploadHttp();
    final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(http),
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1], filename: 'x.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(http.postFileCalls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // 上传中这张卡是「禁用」，不是「点了没反应」：规格 §3.4 要的是按钮禁用防重复提交。
    // onTap 为空才同时收掉水花和读屏里那句"这是可点的按钮"。
    expect(avatarCardTapHandler(tester), isNull, reason: '上传中应禁用，而不是静默 no-op');

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pump();
    expect(find.byType(BottomSheet), findsNothing);
    expect(http.postFileCalls, 1);
    expect(userApi.sentAvatarKey, isNull);

    http.release();
    await tester.pumpAndSettle();
    expect(http.postFileCalls, 1);
    expect(userApi.sentAvatarKey, 'users/19/202610/slow.png');
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // 禁用只在这一次流程里有效：传完之后卡片必须重新可点，不然失败一次就永久锁死。
    expect(avatarCardTapHandler(tester), isNotNull);
  });

  // —— 上传前的本地预检（小米/华为/三星"高效格式"与 50MP 直出）——
  // 这两条要的都不只是那句文案，而是"一个请求都没发出去"：
  // 后端那两句回话（"不支持的文件类型：heic" / multipart 超限）用户读不懂，
  // 而拦在本地就不产生那次必败的上传。
  testWidgets('HEIC 之类格式在本地就被拦下，不产生上传请求', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final uploadHttp = _FakeUploadHttp();
    final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(uploadHttp),
        // 大写后缀：高效格式给的文件名是 `IMG_2026.HEIC`，判据得忽略大小写
        avatarSource: const _StubAvatarSource(
          result: (bytes: [1, 2, 3], filename: 'IMG_2026.HEIC'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(uploadHttp.paths, isEmpty);
    expect(userApi.sentAvatarKey, isNull);
    final zh = AppLocalizationsZh();
    expect(find.text(zh.profileAvatarUnsupportedType), findsOneWidget);
    expect(find.text('头像没换上，点击重试'), findsOneWidget);
    // 拦在进上传态之前，所以不该有转圈
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('超过 10MB 的图在本地就被拦下，不产生上传请求', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final uploadHttp = _FakeUploadHttp();
    final userApi = _FakeUserApi(const User(id: 19, username: 'tester'));
    // 类型合法、只超后端 max-file-size：卡的就是字节数那一条
    final bytes = Uint8List(10 * 1024 * 1024 + 1);
    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.profile),
        sessionToken: 't0kEN',
        userApi: userApi,
        fileApi: FileApi(uploadHttp),
        avatarSource: _StubAvatarSource(
          result: (bytes: bytes, filename: 'big.jpg'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    expect(uploadHttp.paths, isEmpty);
    expect(uploadHttp.byteLengths, isEmpty);
    expect(userApi.sentAvatarKey, isNull);
    final zh = AppLocalizationsZh();
    expect(find.text(zh.profileAvatarTooLarge), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  // 两种语言的换头像文案：界面用例只吃得到 zh 那几句被点名的，
  // en 少写一个 key 要到用户切英文才暴露，先在这里钉住。
  test('换头像的文案两种语言都给全', () {
    final zh = AppLocalizationsZh();
    expect(zh.profileAvatar, '头像');
    expect(zh.profileAvatarFromGallery, '从相册选择');
    expect(zh.profileAvatarFromCamera, '拍照');
    expect(zh.profileAvatarUploading, '上传中');
    expect(zh.profileAvatarFailed, '头像没换上，点击重试');
    expect(zh.profileAvatarUnsupportedType, contains('HEIC'));
    expect(zh.profileAvatarTooLarge, contains('10MB'));
    expect(zh.profileSettings, '设置');

    final en = AppLocalizationsEn();
    expect(en.profileAvatar, 'Avatar');
    expect(en.profileAvatarFromGallery, 'Choose from gallery');
    expect(en.profileAvatarFromCamera, 'Take a photo');
    expect(en.profileAvatarUploading, 'Uploading');
    expect(en.profileAvatarFailed, 'Avatar not updated. Tap to retry.');
    expect(en.profileAvatarUnsupportedType, contains('HEIC'));
    expect(en.profileAvatarTooLarge, contains('10MB'));
    expect(en.profileSettings, 'Settings');
  });

  // —— AppAvatar：全站唯一取图入口，Task 7 的会话列表与 Task 8 的通讯录都靠它 ——
  testWidgets('AppAvatar 没有头像地址时给主题色块，不发请求', (tester) async {
    // 点名浅色档：_avatarHost 装的就是那份 theme，而 app 现在的默认档是深色。
    // 拿 `buildAppTheme()` 的默认参数去比，等于赌"脚手架跟我想到一块去了"——
    // 它一旦跟着默认档走，这条断言就会拿浅色 token 比深色像素，红了也说不清是谁变了。
    final placeholderColor = buildAppTheme(brightness: Brightness.light)
        .colorScheme
        .surfaceContainerHighest;

    for (final String? url in [null, '']) {
      // 没头像就是两个字段一起空：后端 avatar 给空时 avatarKey 也没有内容可言。
      await tester.pumpWidget(
        _avatarHost(AppAvatar(url: url, cacheKey: null, size: 44)),
      );
      await tester.pumpAndSettle();

      // 后端对老数据（NULL/''）就是回 null，这是"没头像"而不是"图坏了"；
      // 拿它去请求一次只会多一个必败的 URL。
      expect(
        _insideAvatar(find.byType(Image)),
        findsNothing,
        reason: 'url=$url',
      );
      final block = _insideAvatar(find.byType(Container));
      expect(block, findsOneWidget);
      expect(tester.getSize(block), const Size(44, 44));
      expect(tester.widget<Container>(block).color, placeholderColor);
    }
  });

  testWidgets('AppAvatar 包内资源能加载出来并按显示边长铺满', (tester) async {
    await tester.pumpWidget(
      _avatarHost(
        const AppAvatar(
          url: 'assets/agents/agent-planner.png',
          cacheKey: 'agents/planner.png',
          size: 52,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final image = _insideAvatar(find.byType(Image));
    expect(image, findsOneWidget);
    expect(tester.getSize(image), const Size(52, 52));
    expect(tester.widget<Image>(image).fit, BoxFit.cover);
  });

  testWidgets('AppAvatar 包内资源取不到时回落色块，不在解码处抛异常', (tester) async {
    // 会话列表的假数据用的就是没打进包的 key（后端老行也可能留着一个已删除的资源路径）：
    // 取不到只是一张没头像的头像，不该把整行连页面一起抛掉。
    await tester.pumpWidget(
      _avatarHost(
        const AppAvatar(
          url: 'assets/images/not_in_bundle.png',
          cacheKey: 'images/not_in_bundle.png',
          size: 44,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final image = _insideAvatar(find.byType(Image));
    expect(image, findsOneWidget);
    expect(tester.widget<Image>(image).image, isA<AssetImage>());
    final block = _insideAvatar(find.byType(Container));
    expect(block, findsOneWidget);
    expect(tester.getSize(block), const Size(44, 44));
  });

  testWidgets('AppAvatar 默认圆形，square 时方图圆角 12', (tester) async {
    Widget host({bool square = false}) => _avatarHost(
      AppAvatar(
        url: 'assets/agents/agent-planner.png',
        cacheKey: 'agents/planner.png',
        size: 52,
        square: square,
      ),
    );

    await tester.pumpWidget(host());
    expect(
      tester
          .widget<ClipRRect>(_insideAvatar(find.byType(ClipRRect)))
          .borderRadius,
      BorderRadius.circular(26),
    );

    await tester.pumpWidget(host(square: true));
    expect(
      tester
          .widget<ClipRRect>(_insideAvatar(find.byType(ClipRRect)))
          .borderRadius,
      BorderRadius.circular(12),
    );
  });

  testWidgets('AppAvatar 网络地址按显示边长解码，取不到时回落色块', (tester) async {
    await tester.pumpWidget(
      _avatarHost(
        const AppAvatar(
          url: 'http://legacy.example.com/avatar/9.png',
          cacheKey: null,
          size: 44,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cached = _insideAvatar(find.byType(CachedNetworkImage));
    expect(cached, findsOneWidget);
    final widget = tester.widget<CachedNetworkImage>(cached);
    expect(widget.imageUrl, 'http://legacy.example.com/avatar/9.png');
    // 没有 key 就留 null，别传空串：空串会让所有图共用一个键，比按 URL 存还糟。
    expect(widget.cacheKey, isNull);
    // 头像原图是压缩后的方图，但解码宽度仍要收在显示边长 × 像素比上，否则长列表滚动会吃内存。
    // 磁盘缓存解决"重复下载"，这一条解决的是"解码占内存"，两件事都要做。
    expect(widget.memCacheWidth, (44 * tester.view.devicePixelRatio).round());
    // 测试环境把所有网络请求都答 400，正好当"legacy 外链 403"那一支：
    // 回落成色块而不是断图，也不把整行抛异常。
    expect(tester.takeException(), isNull);
    final block = _insideAvatar(find.byType(Container));
    expect(block, findsOneWidget);
    expect(tester.getSize(block), const Size(44, 44));
  });

  // 桶是私有的，avatar 是带时效的签名直链，每次响应都换一串；flutter_cache_manager 的落盘键
  // 就是这个串。这一条钉两件事：① 键里用的是对象 key 而不是 URL（传错了界面照常显示、一行报错
  // 都没有，只是每次冷启动把每个头像重下一遍）；② 键里要带上链接上的处理档——同一个对象 key
  // 会被取成两档（头像 216、聊天图 1280），只按 key 存的话全屏看图会读出列表存的那张小图。
  testWidgets('AppAvatar 缓存键=对象 key+处理档，换签名不变、换档要变', (tester) async {
    const fop = 'imageView2%2F2%2Fw%2F216%2Fformat%2Fwebp';
    Widget host(String signedUrl) => _avatarHost(
      AppAvatar(url: signedUrl, cacheKey: 'system/avatars/coder.png', size: 44),
    );

    await tester.pumpWidget(
      host(
        'https://oss.example.com/system/avatars/coder.png?$fop&e=1790000000&token=AK:sigAAA',
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.widget<CachedNetworkImage>(
      _insideAvatar(find.byType(CachedNetworkImage)),
    );
    expect(first.imageUrl, contains('token=AK:sigAAA'));
    expect(first.cacheKey, 'system/avatars/coder.png|$fop');

    // 换一次响应=换一把签名，键必须原样不动。
    await tester.pumpWidget(
      host(
        'https://oss.example.com/system/avatars/coder.png?$fop&e=1790009999&token=AK:sigBBB',
      ),
    );
    await tester.pumpAndSettle();
    final second = tester.widget<CachedNetworkImage>(
      _insideAvatar(find.byType(CachedNetworkImage)),
    );
    expect(second.imageUrl, contains('token=AK:sigBBB'));
    expect(second.cacheKey, first.cacheKey);

    // 换了尺寸档就是另一张图：键必须跟着变，否则 1280 的原图会命中 216 的旧缓存。
    const bigger = 'imageView2%2F2%2Fw%2F1280%2Fformat%2Fwebp';
    await tester.pumpWidget(
      host(
        'https://oss.example.com/system/avatars/coder.png?$bigger&e=1790009999&token=AK:sigBBB',
      ),
    );
    await tester.pumpAndSettle();
    final third = tester.widget<CachedNetworkImage>(
      _insideAvatar(find.byType(CachedNetworkImage)),
    );
    expect(third.cacheKey, 'system/avatars/coder.png|$bigger');
  });

  testWidgets('文档类链接没有处理档时缓存键就只有对象 key', (tester) async {
    await tester.pumpWidget(
      _avatarHost(
        AppAvatar(
          url:
              'https://oss.example.com/users/1/a.pdf?e=1790000000&token=AK:sig',
          cacheKey: 'users/1/a.pdf',
          size: 44,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final image = tester.widget<CachedNetworkImage>(
      _insideAvatar(find.byType(CachedNetworkImage)),
    );
    expect(image.cacheKey, 'users/1/a.pdf');
  });

  testWidgets('会话行、通讯录行与消息气泡的头像都由 AppAvatar 渲染', (tester) async {
    await tester.pumpWidget(wrap(createAppRouter()));
    await tester.pumpAndSettle();

    // 首页两行会话各一个 52 的方形头像：单个头像直接交 AppAvatar，不再经一遍头像组
    final inChatRows = find.byType(AppAvatar);
    expect(inChatRows, findsNWidgets(2));
    expect(tester.getSize(inChatRows.first), const Size(52, 52));
    // 每一行都成对拿到 key：页面只把 avatar 递下去的话，这两格每次重取列表都是一张新图。
    expect(
      [
        tester.widget<AppAvatar>(inChatRows.first).cacheKey,
        tester.widget<AppAvatar>(inChatRows.last).cacheKey,
      ],
      ['system/avatars/agent-1.png', 'system/avatars/agent-2.png'],
    );

    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.contacts)),
    );
    await tester.pumpAndSettle();
    // 智能体行也是一个头像一个 AppAvatar（群组那个只露第一个）。
    // 默认画布只建得出前六行（ListView 懒建），所以这里量"每行一个"，不数总数。
    expect(find.byType(AppAvatar), findsAtLeastNWidgets(6));
    expect(tester.getSize(find.byType(AppAvatar).last), const Size(52, 52));
    expect(
      tester.widget<AppAvatar>(find.byType(AppAvatar).first).cacheKey,
      'system/avatars/planner.png',
    );

    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();

    // 三条消息三个头像：对方两条是会话里的 agent，自己那条是会话里我的那份。
    // 这条同时是"两侧都画"的哨兵：谁把 mine 那侧改回空位，这里就从 3 掉回 2。
    final inBubble = find.descendant(
      of: find.byType(MessageBubble),
      matching: find.byType(AppAvatar),
    );
    expect(inBubble, findsNWidgets(3));
    expect(tester.getSize(inBubble.first), const Size(28, 28));
    // 对方那侧的头像取会话里那两个字段：只把 avatar 递下去的话，每次重画都是又一次下载。
    expect(
      tester.widget<AppAvatar>(inBubble.first).cacheKey,
      'system/avatars/planner.png',
    );

    // 图片消息那条气泡：缓存键是 content 里的 key，url 只是后端出口现签的那一把。
    final media = tester
        .widgetList<AppImage>(
          find.descendant(
            of: find.ancestor(
              of: find.text('看这张'),
              matching: find.byType(MessageBubble),
            ),
            matching: find.byType(AppImage),
          ),
        )
        .firstWhere((image) => image.cacheKey != null);
    expect(media.url, 'assets/agents/agent-planner.png');
    expect(media.cacheKey, 'users/19/202610/shot.png');
  });

  // —— 会话列表数据面：Task 7 的首页 tab 就吃这两个东西 ——
  test('ConversationApi.listAll 一页取满就停，端点与参数照后端', () async {
    final http = _FakeHttp(
      (current) => _conversationPage([
        _conversationRecord('c1'),
        _conversationRecord('c2'),
      ], total: 2),
    );

    final conversations = await ConversationApi(http).listAll();

    expect(conversations.map((c) => c.id).toList(), ['c1', 'c2']);
    expect(http.paths, ['/conversation/page']);
    // 一页取满 = 后端 PageLimit.MAX_SIZE，翻页是接口形状，不该漏到界面上
    expect(http.queries.single, {'current': 1, 'size': 100});
    // 头像是后端现签的直链，客户端不自己拼地址；key 是同一张图的另一半，缓存只认它。
    expect(
      conversations.first.agentAvatar,
      'http://rustfs.local/avatar/agent-16.png?X-Amz-Signature=deadbeef',
    );
    expect(conversations.first.agentAvatarKey, 'system/avatars/agent-16.png');
    expect(conversations.first.lastMessageAt, DateTime(2026, 10, 5, 9, 41));
  });

  test('ConversationApi.listAll 没取满 total 就续翻，取满就停', () async {
    final http = _FakeHttp(
      (current) => current == 1
          ? _conversationPage([
              _conversationRecord('c1'),
              _conversationRecord('c2'),
            ], total: 3)
          : _conversationPage([_conversationRecord('c3')], total: 3),
    );

    final conversations = await ConversationApi(http).listAll();

    expect(conversations.map((c) => c.id).toList(), ['c1', 'c2', 'c3']);
    expect(http.queries.map((q) => q['current']).toList(), [1, 2]);
  });

  test('ConversationApi.listAll 没有会话时返回空，只发一次请求', () async {
    final http = _FakeHttp((current) => _conversationPage(const [], total: 0));

    expect(await ConversationApi(http).listAll(), isEmpty);
    expect(http.paths, ['/conversation/page']);
  });

  test('ConversationApi.listAll 在 total 虚高时翻满保险上限就收手', () async {
    final http = _FakeHttp(
      (current) => _conversationPage([
        for (var i = 0; i < 100; i++) _conversationRecord('p$current-$i'),
      ], total: 100000),
    );

    final conversations = await ConversationApi(http).listAll();

    expect(http.paths.length, 20);
    expect(conversations.length, 2000);
  });

  // —— 上传通道：客户端原来只有 JSON 体，Task 6 换头像吃的就是这一条 ——
  test('FileApi 把文件交给 /file/upload 并解出 FileVO', () async {
    final http = _FakeUploadHttp();
    final vo = await FileApi(http)
        .upload(bytes: const [1, 2, 3], filename: 'shot.png');

    expect(http.paths, ['/file/upload']);
    expect(http.filenames, ['shot.png']);
    expect(http.byteLengths, [3]);
    expect(vo.key, 'users/19/202610/uuid.png');
    // 没有宽高：图片原样落桶，尺寸由取图时按档现出，服务端不再解码上报
    expect(vo.size, 2892);
  });

  // —— 自助改头像：上传拿到 key，PUT 上去，响应那份就是最新资料 ——
  test(
    'UserApi.updateProfile 走 PUT /user/profile，body 只带 avatar key',
    () async {
      final http = _FakeProfileHttp();

      final user = await UserApi(http)
          .updateProfile(avatarKey: 'users/19/202610/n.png');

      expect(http.paths, ['/user/profile']);
      // 传的是 key 不是 URL：后端只认本人命名空间下的对象 key
      expect(http.bodies.single, {'avatar': 'users/19/202610/n.png'});
      expect(user.avatar, 'https://oss.example.com/cue/users/19/202610/n.png');
    },
  );

  test('updateProfile 发的是 key，会话里的 user 换成响应的那份且 token 不动', () async {
    final container = ProviderContainer(
      overrides: [storedTokenProvider.overrideWithValue('t0kEN')],
    );
    addTearDown(container.dispose);
    final api = _FakeUserApi(
      const User(id: 19, username: 'tester', email: 'tester@example.com'),
    );

    final updated = await api.updateProfile(avatarKey: 'users/19/202610/n.png');
    container.read(sessionProvider.notifier).replaceUser(updated);

    final session = container.read(sessionProvider);
    expect(api.sentAvatarKey, 'users/19/202610/n.png');
    expect(
      session.user?.avatar,
      'https://oss.example.com/cue/users/19/202610/n.png',
    );
    // 换头像不该顺手动掉别的字段：email 能活过 replaceUser，替身漏抄或
    // replaceUser 重建时丢字段，这一行都会红。
    expect(session.user?.email, 'tester@example.com');
    expect(session.token, 't0kEN');
    expect(session.isLoggedIn, isTrue);
  });

  // 会话清掉之后，迟到的那份 PUT 响应不该再把资料写回去：`profile_page` 是在两个 await
  // 之后才调 `replaceUser` 的，中途从设置页退出登录就会留下"user 有、token 无"的半登录态。
  test('退出登录后迟到的 replaceUser 不再往会话里写资料', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [storedTokenProvider.overrideWithValue('t0kEN')],
    );
    addTearDown(container.dispose);
    final session = container.read(sessionProvider.notifier);

    session.replaceUser(const User(id: 19, username: 'tester'));
    expect(container.read(sessionProvider).user?.username, 'tester');

    await session.clear();
    session.replaceUser(const User(id: 19, username: 'late-comer'));

    final state = container.read(sessionProvider);
    expect(state.isLoggedIn, isFalse);
    expect(state.user, isNull);
  });

  test('conversationListProvider 把整份会话列表交给上层', () async {
    final container = ProviderContainer.test(
      overrides: [
        conversationApiProvider.overrideWithValue(_FakeConversationApi()),
      ],
    );

    final conversations = await container.read(conversationListProvider.future);

    expect(conversations.map((c) => c.id).toList(), ['c1', 'c2']);
  });

  // Task 8 的空态断言直接吃这些字面串，先钉住，别在翻译里漂掉。
  test('通讯录与会话列表的文案照设计稿', () {
    final zh = AppLocalizationsZh();
    expect(zh.navChats, '会话');
    expect(zh.navContacts, '通讯录');
    expect(zh.contactsTabAgents, 'Agent');
    expect(zh.contactsTabFriends, '好友');
    expect(zh.contactsFriendsEmpty, '好友还没做');
    expect(zh.conversationListEmpty, '还没有会话');
    expect(zh.conversationListEmptyHint, '去通讯录找一个 Agent 聊聊');
    // 列表失败的兜底句：域是"会话列表"，不能借对话页那句「消息加载失败」
    expect(zh.conversationListLoadFailed, '会话列表加载失败，点击重试');
    expect(zh.digestImage, '[图片]');
    expect(zh.digestFile, '[文件]');
    expect(zh.digestOrder, '[订单]');

    final en = AppLocalizationsEn();
    expect(en.navChats, 'Chats');
    expect(en.navContacts, 'Contacts');
    expect(en.contactsTabAgents, 'Agent');
    expect(en.contactsTabFriends, 'Friends');
    expect(en.contactsFriendsEmpty, "Friends aren't supported yet");
    expect(en.conversationListEmpty, 'No conversations yet');
    expect(en.conversationListEmptyHint, 'Pick an Agent in Contacts to start');
    expect(
      en.conversationListLoadFailed,
      "Couldn't load your conversations. Tap to retry.",
    );
    expect(en.digestImage, '[Image]');
    expect(en.digestFile, '[File]');
    expect(en.digestOrder, '[Order]');
  });

  // —— 偏好：主题与语言的落盘/读回 ——
  test('主题默认深色，切到浅色后写进本地偏好', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(themeModeProvider), ThemeMode.dark);

    container.read(themeModeProvider.notifier).select(ThemeMode.light);
    await Future<void>.delayed(Duration.zero);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_mode'), 'light');
    expect(container.read(themeModeProvider), ThemeMode.light);
  });

  testWidgets('启动时读回本地偏好：深色偏好下界面是暗的', (tester) async {
    SharedPreferences.setMockInitialValues({
      'theme_mode': 'dark',
      'locale': 'en',
    });
    final stored = await SettingsStorage.read();
    final container = ProviderContainer(
      overrides: [storedSettingsProvider.overrideWithValue(stored)],
    );
    addTearDown(container.dispose);

    // 手机画布：这条量的是"界面画的是哪一档"，用真机比例就够；
    // 横屏的默认画布（800×600）下英文文案会把表单那一段撑溢出，那一格已由
    // 「英文登录页在默认的短画布上不溢出」专管，不混进这里的取色断言。
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.login),
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    // 读主题要挑界面里的上下文：PalinkApp 与 MaterialApp 自己那层都在 Theme 之上
    // （MaterialApp 把 Theme 建在自己的子树里，见 SDK 的 material/app.dart:1047-1064）。
    // 在那里 `Theme.of` 不会抛，而是回 `ThemeData.fallback()`（浅色那份）——
    // 比"红了"更坏：它永远说自己是亮的，深色档下也照样失败，且永远指不出为什么。
    // 断言的对象因此必须是"画出来的那一档"，不是配置项——配置读容器就够了。
    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
      Brightness.dark,
    );
    // 点名暗档的那个具体 token：暖黑 #11110F，不是纯黑，也不是浅色档的米白。
    // 只断言 brightness 的话，"跟着系统走了但系统是亮的"这种错法也可能被别的默认值蒙过去。
    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.surface,
      const Color(0xFF11110F),
    );
    expect(container.read(localeProvider), const Locale('en'));
  });

  /// 全新安装的真实形状：`main.dart` 注的永远是**非 null** 的 `Settings`
  /// （`SettingsStorage.read()` 内部就补好了默认），所以 provider 那句
  /// `?? ThemeMode.dark` 在生产里根本不参与决策——"第一次打开是深色"
  /// 只能由存储层保证。上面那条裸 `ProviderContainer()` 的用例走的是 null 那支，
  /// 结构上发现不了这个错，所以这条按启动链路重跑一遍。
  test('全新安装（本机没有任何偏好）读出来就是产品默认深色，不是跟随系统', () async {
    SharedPreferences.setMockInitialValues({});
    final stored = await SettingsStorage.read();
    final container = ProviderContainer(
      overrides: [storedSettingsProvider.overrideWithValue(stored)],
    );
    addTearDown(container.dispose);

    expect(container.read(themeModeProvider), ThemeMode.dark);
  });

  /// 与上一条相对：显式选了"跟随系统"是**一个被选中的值**，读回来还是 system。
  /// 两档必须分得开，否则设置页选完"跟随系统"重启后会被当成"从来没选过"，
  /// 用户的选择被静默改回深色。
  test('显式选过的"跟随系统"读回仍是 system，和"从来没选过"不是同一个值', () async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'system'});
    final stored = await SettingsStorage.read();
    final container = ProviderContainer(
      overrides: [storedSettingsProvider.overrideWithValue(stored)],
    );
    addTearDown(container.dispose);

    expect(stored.themeMode, ThemeMode.system);
    expect(container.read(themeModeProvider), ThemeMode.system);
  });

  // —— 设置页（Task 7）——
  testWidgets('设置页切主题：选浅色后界面变亮，退出登录清会话', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [storedTokenProvider.overrideWithValue('t0kEN')],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.settings),
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('主题'), findsOneWidget);
    expect(container.read(themeModeProvider), ThemeMode.dark);

    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.light);
    // 「界面变亮」得由画出来的那一档说话，不是 provider 里的配置项：
    // 只读容器的话，`app.dart` 没把 themeMode 接到 MaterialApp 上照样是绿的。
    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
      Brightness.light,
    );

    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(container.read(sessionProvider).isLoggedIn, isFalse);
  });

  // 规格 §8 第 5 条：语言段切换后界面文案跟着变。
  // 这一条同时是 `SettingsStorage.saveLocale` 唯一的写路径用例——落盘与读回是一条链，
  // 只测读回的话，"切了语言重启又回中文"这种错法没人管。
  testWidgets('设置页切语言：界面文案跟着变，并写进本地偏好', (tester) async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    final stored = await SettingsStorage.read();
    final container = ProviderContainer(
      overrides: [storedSettingsProvider.overrideWithValue(stored)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.settings),
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    // 起始档是中文：读回来的那一档要真的显示成"选中"。
    expect(container.read(localeProvider), const Locale('zh'));
    expect(find.text('主题'), findsOneWidget);
    expect(find.text('Theme'), findsNothing);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    // 整页文案跟着换：分组标题与退出按钮都换了语言，中文那句不再在屏上。
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('主题'), findsNothing);
    expect(find.text('退出登录'), findsNothing);
    expect(container.read(localeProvider), const Locale('en'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('locale'), 'en');
  });

  // 退出之后谁把人请走的：`app.dart` 那条 `ref.listen(sessionProvider)` 负责，
  // 页面里不该自己 `context.go`（那样退出会退成"替换当前页"，返回栈就乱了）。
  // 这一条量的是界面结果：回到登录页、设置页不在屏上。
  // "页面自己没跳转"这件事它测不出来（页面自己 go 也是同一个结果），
  // 所以名字只写它钉得住的那半句，别拿它当"跳转在路由层"的证据。
  testWidgets('退出登录后回到登录页，设置页从屏上消失', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [storedTokenProvider.overrideWithValue('t0kEN')],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      wrap(
        createAppRouter(initialLocation: RoutePath.settings),
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();

    expect(find.text('登录 PA联界'), findsOneWidget);
    expect(find.text('主题'), findsNothing);
  });

  // 设置页是新界面：两档主题、两种语言都得真的画一遍，不能只在默认组合（深色 + 中文）下绿。
  // 期望色一律从 `buildAppTheme(brightness:)` 现取、期望文案取 `AppLocalizations{Zh,En}`：
  // 测试里既不写死色值（theme.dart 调 token 时它不该红得说不清是谁的错），
  // 也不写死中文串（英文少一个 key、或标签长到三档挤不下，都要在这条里露，而不是等用户切语言）。
  testWidgets('设置页两档主题、两种语言都渲染得出来，取色全部来自主题', (tester) async {
    // 手机画布：默认 800×600 太宽，"三个分段标签挤不下"这种溢出只在真机比例下才露出来。
    tester.view.physicalSize = const Size(1080, 2400); // 360×800 逻辑像素
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final ThemeMode mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final String languageCode in ['zh', 'en']) {
        final AppLocalizations labels = languageCode == 'zh'
            ? AppLocalizationsZh()
            : AppLocalizationsEn();
        final String reason = '$mode/$languageCode';
        // 走存储那一条路（`theme_mode`、`locale` → `SettingsStorage.read()` →
        // `storedSettingsProvider`），顺带钉住"设置页选的档就是启动时读回的那一档"。
        SharedPreferences.setMockInitialValues({
          'theme_mode': mode.name,
          'locale': languageCode,
        });
        final stored = await SettingsStorage.read();
        final container = ProviderContainer(
          overrides: [storedSettingsProvider.overrideWithValue(stored)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          wrap(
            createAppRouter(initialLocation: RoutePath.settings),
            container: container,
          ),
        );
        await tester.pumpAndSettle();

        // 读主题必须挑界面里的上下文，理由同"启动时读回本地偏好"那条：
        // 在 `PalinkApp` 之上 `Theme.of` 不抛，只会回浅色 fallback。
        final theme = Theme.of(tester.element(find.byType(Scaffold).first));
        expect(
          theme.brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
          reason: reason,
        );
        expect(
          theme.colorScheme.surface,
          buildAppTheme(brightness: theme.brightness).colorScheme.surface,
          reason: reason,
        );
        // 上面那两条比的是"同一根线两头"（都从 themeModeProvider 接出来），
        // 两档 token 万一塌成同一份它就永远绿。这一条补的是反向：
        // 画出来的这一档必须**不是**另一档的 surface。
        expect(
          theme.colorScheme.surface,
          isNot(
            buildAppTheme(
              brightness: mode == ThemeMode.dark
                  ? Brightness.light
                  : Brightness.dark,
            ).colorScheme.surface,
          ),
          reason: reason,
        );

        expect(find.text(labels.settingsTitle), findsOneWidget, reason: reason);
        // 触控底线 44。分段按钮没写 `minimumSize`：M3 走 `padded` 的 tap target，
        // 自己补到 `kMinInteractiveDimension`（实测 328×48）。这一行钉的是
        // "以后没人把 visualDensity/minimumSize 调到 44 以下"——它不是显然成立的，
        // 可见高度本来是 40。
        expect(
          tester.getSize(find.byType(SegmentedButton<ThemeMode>)).height,
          greaterThanOrEqualTo(44.0),
          reason: reason,
        );
        expect(
          tester
              .getSize(
                find.widgetWithText(OutlinedButton, labels.settingsLogout),
              )
              .height,
          greaterThanOrEqualTo(44.0),
          reason: reason,
        );
        expect(find.text(labels.settingsTheme), findsOneWidget, reason: reason);
        expect(find.text(labels.themeSystem), findsOneWidget, reason: reason);
        expect(find.text(labels.themeLight), findsOneWidget, reason: reason);
        expect(find.text(labels.themeDark), findsOneWidget, reason: reason);
        expect(
          find.text(labels.settingsLanguage),
          findsOneWidget,
          reason: reason,
        );
        expect(
          find.text(labels.settingsLogout),
          findsOneWidget,
          reason: reason,
        );
        // 读回来的那一档要真的显示成"选中"，否则界面只是在画默认值。
        expect(
          tester
              .widget<SegmentedButton<ThemeMode>>(
                find.byType(SegmentedButton<ThemeMode>),
              )
              .selected,
          {mode},
          reason: reason,
        );

        // 分组标题与退出按钮都吃主题角色：页面里一个写死的色都不该有。
        expect(
          tester.widget<Text>(find.text(labels.settingsTheme)).style?.color,
          theme.colorScheme.onSurfaceVariant,
          reason: reason,
        );
        final logout = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, labels.settingsLogout),
        );
        expect(
          logout.style?.foregroundColor?.resolve(const <WidgetState>{}),
          theme.colorScheme.error,
          reason: reason,
        );
        // 溢出与未捕获异常（英文标签更长，问题一般只在某一格露）：这里一并收掉。
        expect(tester.takeException(), isNull, reason: reason);
      }
    }
  });

  // 英文标签比中文长，且设置页整页都是新文案：少一个 key 要到用户切英文才暴露，先钉住。
  test('设置页的文案两种语言都给全', () {
    final zh = AppLocalizationsZh();
    expect(zh.settingsTitle, '设置');
    expect(zh.settingsTheme, '主题');
    expect(zh.settingsLanguage, '语言');
    expect(zh.themeSystem, '跟随系统');
    expect(zh.themeLight, '浅色');
    expect(zh.themeDark, '深色');
    expect(zh.settingsLogout, '退出登录');

    final en = AppLocalizationsEn();
    expect(en.settingsTitle, 'Settings');
    expect(en.settingsTheme, 'Theme');
    expect(en.settingsLanguage, 'Language');
    expect(en.themeSystem, 'System');
    expect(en.themeLight, 'Light');
    expect(en.themeDark, 'Dark');
    expect(en.settingsLogout, 'Sign out');
  });

  // "我的 → 设置"那条入口行是新加的可点件：光有路由不算通，得真点得进去。
  testWidgets('我的页那一行设置入口进设置页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      wrap(createAppRouter(initialLocation: RoutePath.profile)),
    );
    await tester.pumpAndSettle();

    final entry = find.text('设置');
    expect(entry, findsOneWidget);
    // 触控底线 44：这一行整行可点，不是只有那两个字。
    expect(
      tester
          .getSize(find.ancestor(of: entry, matching: find.byType(InkWell)))
          .height,
      44,
    );

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('主题'), findsOneWidget);
    expect(find.text('退出登录'), findsOneWidget);
  });
}
