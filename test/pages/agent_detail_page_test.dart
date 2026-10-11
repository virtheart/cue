import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:palink/api/agent_api.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/models/agent.dart';
import 'package:palink/network/http.dart';
import 'package:palink/pages/agent/agent_detail_page.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/routes.dart';

// 详情页用例钉的是渲染规则的行为，不是像素：年纪 0 与 null 与缺键各显示什么、
// 人格空白时整块不出现、404 的说法与网络失败的说法分开。
// 规则出处：spec §5 + task-13-addenda §1/§2/§5。

Agent _agent({
  String? gender = 'FEMALE',
  int? age = 25,
  String? likes = '手冲咖啡,深夜写代码',
  String? persona = '话少，但交代的事会做完',
  String status = 'RUNNING',
}) => Agent(
  id: 1,
  name: '小联',
  avatars: const [],
  avatarKeys: const [],
  status: status,
  gender: gender,
  age: age,
  likes: likes,
  persona: persona,
);

class _FakeAgentApi implements AgentApi {
  /// 非 null 时 `detail` 返回它的 future：演"取数在飞"那一段。
  Completer<Agent>? hang;

  /// 非 null 且 [failuresRemaining] > 0 时 `detail` 抛这个：注入 404（后端错误）
  /// 或断网（本地错误）。计数是必须的：riverpod 对失败的 provider 有自动重试
  /// （`ProviderContainer.defaultRetry`，200ms 起封顶 10 次），"永远失败"会被
  /// pumpAndSettle 推成十几次请求——照 Tokens 页替身的先例给一个大数，
  /// 钉的是"重试推到尽头后失败态仍留在屏上"。
  Object? failure;
  int failuresRemaining = 0;

  final List<int> detailCalls = [];

  final Agent agent;

  _FakeAgentApi(this.agent);

  @override
  Future<List<Agent>> listAll() async => [agent];

  @override
  Future<Agent> detail(int id) {
    detailCalls.add(id);
    final error = failure;
    if (error != null && failuresRemaining > 0) {
      failuresRemaining--;
      return Future.error(error);
    }
    final pending = hang;
    if (pending != null) return pending.future;
    return Future.value(agent);
  }
}

Future<void> _pump(WidgetTester tester, Agent agent) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [agentApiProvider.overrideWithValue(_FakeAgentApi(agent))],
      child: MaterialApp(
        home: const AgentDetailPage(agentId: 1),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 只换 api、不换 agent 的泵法：失败与在飞那两条要先拿到替身句柄。
Future<_FakeAgentApi> _pumpWithApi(
  WidgetTester tester,
  _FakeAgentApi api,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [agentApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: const AgentDetailPage(agentId: 1),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
      ),
    ),
  );
  return api;
}

void main() {
  testWidgets('四个字段按字段渲染，年纪带"岁"，喜好切成条', (tester) async {
    await _pump(tester, _agent());

    expect(find.text('智能体档案'), findsOneWidget);
    expect(find.text('小联'), findsOneWidget);
    expect(find.text('运行中'), findsOneWidget);
    expect(find.text('性别'), findsOneWidget);
    expect(find.text('女'), findsOneWidget);
    expect(find.text('25 岁'), findsOneWidget);
    // 喜好按逗号切成两条可见的条，不是一整串逗号原文。
    expect(find.text('手冲咖啡'), findsOneWidget);
    expect(find.text('深夜写代码'), findsOneWidget);
    expect(find.text('手冲咖啡,深夜写代码'), findsNothing);
    expect(find.text('人格描述'), findsOneWidget);
    expect(find.textContaining('话少'), findsOneWidget);
  });

  testWidgets('年纪 0 是一个真值：显示"0 岁"，不折成破折号', (tester) async {
    // 后端 Task 2 为 age=0 单独补过用例（写 0 是设了年纪，不是没设）。
    await _pump(tester, _agent(age: 0, gender: 'MALE', likes: '跑步'));

    expect(find.text('0 岁'), findsOneWidget);
    expect(find.text('男'), findsOneWidget);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('UNKNOWN 性别 / null 年纪 / 空喜好：三行都在、值都是破折号', (tester) async {
    await _pump(
      tester,
      _agent(gender: 'UNKNOWN', age: null, likes: '', persona: null),
    );

    // 按字段渲染：行在、值给 —；不许出现"未知性别/未设定"这类自造句。
    expect(find.text('性别'), findsOneWidget);
    expect(find.text('年纪'), findsOneWidget);
    expect(find.text('喜好'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('未知性别'), findsNothing);
    expect(find.text('未设定'), findsNothing);
    expect(find.text('0'), findsNothing);
    // 人格空白/缺失 → 整块不出现，连标题都不留。
    expect(find.text('人格描述'), findsNothing);
  });

  testWidgets('人格描述只有空白时整块不出现', (tester) async {
    await _pump(tester, _agent(persona: '   '));

    expect(find.text('人格描述'), findsNothing);
    // 其余三行不受牵连。
    expect(find.text('女'), findsOneWidget);
  });

  testWidgets('四个键整个缺失的响应不崩，按"没有"渲染', (tester) async {
    // 后端 Task 2 留下的风险：将来谁设了全局 non_null 序列化，这四键会从响应里
    // 静默消失。这一条钉的就是那一天：模型不炸、页面按缺省口径显示。
    final bare = Agent.fromJson(const {
      'id': 7,
      'name': '小联',
      'status': 'RUNNING',
    });
    expect(bare.gender, isNull);
    expect(bare.age, isNull);
    expect(bare.likes, isNull);
    expect(bare.persona, isNull);

    await _pump(tester, bare);

    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('人格描述'), findsNothing);
    expect(find.text('小联'), findsOneWidget);
  });

  testWidgets('404 说"没有这个智能体"，不说网络失败，也不照抄后端 msg', (tester) async {
    // 不存在 / 已删除 / 属于别人在后端一律 404（addenda §1）；这是三类"这一页
    // 没有这条档案"的事，不是连接失败，揉成"网络不佳请重试"是一句假话。
    final api = _FakeAgentApi(_agent())
      ..failure = const Failure.backend(404, '智能体不存在')
      ..failuresRemaining = 100;
    await _pumpWithApi(tester, api);
    await tester.pumpAndSettle();

    expect(find.textContaining('没有这个智能体'), findsOneWidget);
    expect(find.text('网络连接失败，请稍后重试'), findsNothing);
    expect(find.text('智能体不存在'), findsNothing);
    // 重试对 404 没有意义：同一请求只会再 404。
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('网络失败显示 describeFailure 那句，并给重试', (tester) async {
    final api = _FakeAgentApi(_agent())
      ..failure = const Failure.local(FailureKind.connection)
      ..failuresRemaining = 100;
    await _pumpWithApi(tester, api);
    await tester.pumpAndSettle();

    expect(find.text('网络连接失败，请稍后重试'), findsOneWidget);
    expect(find.textContaining('没有这个智能体'), findsNothing);
    expect(find.text('重试'), findsOneWidget);

    // 闸开掉再点重试：这一次是真取回来了（照 Tokens 页那条的走法）。
    api.failuresRemaining = 0;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('小联'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(api.detailCalls.length, greaterThan(1));
  });

  testWidgets('取数在飞时显示加载指示，回来才换成内容', (tester) async {
    final api = _FakeAgentApi(_agent())..hang = Completer<Agent>();
    await _pumpWithApi(tester, api);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('小联'), findsNothing);

    api.hang!.complete(_agent());
    await tester.pumpAndSettle();
    expect(find.text('小联'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('这一页没有任何能改设定的入口', (tester) async {
    await _pump(tester, _agent());

    // 写入面只有"Agent 提议 → 用户确认"那一条（spec §0 决定 2），
    // 这一页出现编辑入口就是绕过了授权卡。
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('保存'), findsNothing);
    expect(find.text('编辑'), findsNothing);
  });

  testWidgets('路由 /agent-detail 把 extra 的 agentId 交给详情页', (tester) async {
    final api = _FakeAgentApi(_agent());
    final router = createAppRouter(initialLocation: RoutePath.login);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [agentApiProvider.overrideWithValue(api)],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
        ),
      ),
    );

    // ③ 将来挂到头像上的就是这一句 push（入口本轮不接，addenda §4）。
    router.push(RoutePath.agentDetail, extra: 7);
    await tester.pumpAndSettle();

    expect(api.detailCalls, [7]);
    expect(find.text('小联'), findsOneWidget);
  });
}
