import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:palink/api/usage_api.dart';
import 'package:palink/config/theme.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/l10n/app_localizations_en.dart';
import 'package:palink/l10n/app_localizations_zh.dart';
import 'package:palink/models/usage_stats.dart';
import 'package:palink/network/http.dart';
import 'package:palink/pages/tokens/tokens_stats_page.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/routes.dart';

// Tokens 统计页：范围切换、人话数字、输入/输出占比、按 Agent 的行与导航，
// 外加加载/空/失败三态。接口全部走替身，不连真后端、不建真连接。

/// 统计接口替身：记下每次问的 range，按 [respond] 回一份，可做成败与挂起。
class _FakeUsageApi implements UsageApi {
  _FakeUsageApi({
    this.failuresRemaining = 0,
    this.pending = false,
    this.respond,
  });

  /// 还剩几次调用要抛失败。**不能只败一次**：Riverpod 3 的 provider 失败会按
  /// 200ms/400ms/… 自动重试（`ProviderContainer.defaultRetry`，封顶 10 次），
  /// 只第一次败的话，pumpAndSettle 会把重试都推完、失败态根本留不住。
  /// 想验失败态就给一个大数，涨到重试尽头；想验重试成功再把它清 0。
  int failuresRemaining;

  /// 请求永不回来（验"数据还没到"那一帧画的是什么）。
  final bool pending;

  /// 每次 `tokens(range)` 的入参轨迹，按发生先后。
  final List<UsageRange> asked = [];

  /// 按 range 给数据；不传就用 [_statsFor] 的三档样本。
  final UsageStats Function(UsageRange range)? respond;

  @override
  Future<UsageStats> tokens(UsageRange range) async {
    asked.add(range);
    if (pending) return Completer<UsageStats>().future;
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw const Failure.local(FailureKind.offline);
    }
    return (respond ?? _statsFor)(range);
  }
}

/// 三档样本：今日那份把"总量/输入/输出/调用/缓存/按 Agent 拆分"一次给全。
UsageStats _statsFor(UsageRange range) => switch (range) {
  UsageRange.today => const UsageStats(
    total: 1234567, // → 1.2M
    input: 345600, // → 345.6K
    output: 812000, // → 812K
    cached: 99999, // → 99,999
    calls: 42,
    agents: [
      UsageAgentStat(
        agentId: 16,
        name: 'Planner',
        avatar: 'assets/agents/agent-planner.png',
        avatarKey: 'agents/agent-planner.png',
        total: 800000,
        input: 200000,
        output: 500000,
        calls: 20,
      ),
      UsageAgentStat(
        agentId: 15,
        name: 'Researcher',
        avatar: 'assets/agents/agent-researcher.png',
        avatarKey: 'agents/agent-researcher.png',
        total: 400000,
        input: 100000,
        output: 300000,
        calls: 12,
      ),
    ],
  ),
  UsageRange.sevenDays => const UsageStats(
    total: 9000000, // → 9M
    input: 3000000,
    output: 6000000,
    cached: 1000,
    calls: 120,
    agents: [],
  ),
  UsageRange.all => const UsageStats(
    total: 12000000, // → 12M
    input: 4000000,
    output: 8000000,
    cached: 2000,
    calls: 200,
    agents: [],
  ),
};

/// 记录端点与 query 的假网络层：验 `UsageApi` 压出来的请求形状。
class _RecordingHttp extends Http {
  _RecordingHttp() : super(token: () => null);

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
    return decode(const {
      'total': 1234567,
      'input': 345600,
      'output': 812000,
      'cached': 12345,
      'calls': 42,
      'agents': [
        {
          'agentId': 16,
          'name': 'Planner',
          'avatar': 'assets/agents/agent-planner.png',
          'avatarKey': 'agents/agent-planner.png',
          'total': 800000,
          'input': 200000,
          'output': 500000,
          'calls': 20,
        },
      ],
    });
  }
}

/// 假 chat 页：把 extra 原样亮出来，"带的是哪个 agentId"才是一个看得见的断言。
GoRouter _router() => GoRouter(
  initialLocation: RoutePath.tokens,
  routes: [
    GoRoute(
      path: RoutePath.tokens,
      builder: (context, state) => const Scaffold(body: TokensStatsPage()),
    ),
    GoRoute(
      path: RoutePath.chat,
      builder: (context, state) =>
          Scaffold(body: Center(child: Text('chat:${state.extra}'))),
    ),
  ],
);

Widget _host(_FakeUsageApi api) => ProviderScope(
  overrides: [usageApiProvider.overrideWithValue(api)],
  child: MaterialApp.router(
    theme: buildAppTheme(),
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: _router(),
  ),
);

void main() {
  testWidgets('默认今日档：总量、输入/输出、两张小卡都按 formatTokens 渲染', (tester) async {
    // 真机比例（360×800）：一行三颗胶囊与两张小卡都在这个宽度里排得下。
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _FakeUsageApi();
    await tester.pumpWidget(_host(api));
    await tester.pumpAndSettle();

    expect(api.asked, [UsageRange.today]);
    // 页头 + 总量大数字（10 万起缩写）
    expect(find.text('Tokens'), findsOneWidget);
    expect(find.text('1.2M'), findsOneWidget);
    // 分割行与两张小卡
    expect(find.text('输入 345.6K · 输出 812K'), findsOneWidget);
    expect(find.text('调用次数'), findsOneWidget);
    expect(find.text('缓存命中（省下的）'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('99,999'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('总量卡的比例条切输入/输出；Agent 行以最大值为满格', (tester) async {
    await tester.pumpWidget(_host(_FakeUsageApi()));
    await tester.pumpAndSettle();

    // 三条比例条：总量卡一条 + 两个 Agent 行各一条（按树序）。
    final bars = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .toList();
    expect(bars, hasLength(3));
    // 输入 345600 /(345600 + 812000) ≈ 29.9%
    expect(bars[0].widthFactor, closeTo(345600 / 1157600, 1e-9));
    // 最大 Agent（800K）满格；400K 是它的一半。
    expect(bars[1].widthFactor, 1.0);
    expect(bars[2].widthFactor, 0.5);
  });

  testWidgets('切档：点近 7 天问的是 7d、数换成那一档，选中样式走 primarySoft', (tester) async {
    final api = _FakeUsageApi();
    await tester.pumpWidget(_host(api));
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(find.byType(TokensStatsPage)))
        .colorScheme;

    // 起手是今日档：这颗胶囊是 primarySoft 面 + primarySoftText 字。
    Finder selectedPill() => find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).color ==
              scheme.primaryContainer,
    );
    expect(
      find.descendant(of: selectedPill(), matching: find.text('今日')),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.text('今日')).style?.color,
      scheme.onPrimaryContainer,
    );

    await tester.tap(find.text('近 7 天'));
    await tester.pumpAndSettle();

    expect(api.asked, [UsageRange.today, UsageRange.sevenDays]);
    expect(find.text('9M'), findsOneWidget);
    expect(find.text('1.2M'), findsNothing);
    // 选中牌换了颗胶囊；未选中的那颗回到素面次级字。
    expect(
      find.descendant(of: selectedPill(), matching: find.text('近 7 天')),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.text('今日')).style?.color,
      scheme.onSurfaceVariant,
    );
  });

  testWidgets('Agent 行按后端给的 total 降序渲染，名称/总量各自在', (tester) async {
    await tester.pumpWidget(_host(_FakeUsageApi()));
    await tester.pumpAndSettle();

    // 顺序即后端给的那份（total 降序），客户端不自己排：Planner 在 Researcher 上面。
    final planner = tester.getTopLeft(find.text('Planner')).dy;
    final researcher = tester.getTopLeft(find.text('Researcher')).dy;
    expect(planner, lessThan(researcher));
    expect(find.text('800K'), findsOneWidget);
    expect(find.text('400K'), findsOneWidget);
  });

  testWidgets('缺名 Agent 行按契约回退破折号：null 与空串都画 —', (tester) async {
    // 空串那支是真会发生的：`cue_agent.name` 存了空串，后端只判 null（NAME_MISSING 补不到它）；
    // null 那支管字段缺失/旧后端。契约回退是 `—`（与 `_InfoRow`、`formatDateTime` 同一口径），不画空白。
    final api = _FakeUsageApi(
      respond: (_) => const UsageStats(
        total: 300,
        input: 100,
        output: 200,
        cached: 0,
        calls: 2,
        agents: [
          UsageAgentStat(
            agentId: 7,
            name: null,
            total: 200,
            input: 80,
            output: 120,
            calls: 1,
          ),
          UsageAgentStat(
            agentId: 8,
            name: '',
            total: 100,
            input: 20,
            output: 80,
            calls: 1,
          ),
        ],
      ),
    );
    await tester.pumpWidget(_host(api));
    await tester.pumpAndSettle();

    // 两行各一处破折号；没有名字的那两行不出现空白名（Text('') 找不到）。
    expect(find.text('—'), findsNWidgets(2));
    expect(find.text(''), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点 Agent 行进该 Agent 的会话，extra 带的是 agentId', (tester) async {
    await tester.pumpWidget(_host(_FakeUsageApi()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Researcher'));
    await tester.pumpAndSettle();

    // 替身里 Researcher 的 agentId 是 15；接成列表下标之类的别的东西这里会红。
    expect(find.text('chat:15'), findsOneWidget);
  });

  testWidgets('空态：零记录时给一句说明，不摆一屏 0', (tester) async {
    final api = _FakeUsageApi(
      respond: (_) => const UsageStats(
        total: 0,
        input: 0,
        output: 0,
        cached: 0,
        calls: 0,
        agents: [],
      ),
    );
    await tester.pumpWidget(_host(api));
    await tester.pumpAndSettle();

    expect(find.text('还没有消耗记录'), findsOneWidget);
    expect(find.text('和 Agent 聊几句，这里就会记下每次消耗'), findsOneWidget);
    expect(find.text('调用次数'), findsNothing);
    expect(find.byType(FractionallySizedBox), findsNothing);
  });

  testWidgets('失败态：给原因与"重试"，点了真重取并画出来', (tester) async {
    // 大数把自动重试（10 次）也喂成全败：pumpAndSettle 推完重试后，失败态仍留在屏上。
    final api = _FakeUsageApi(failuresRemaining: 100);
    await tester.pumpWidget(_host(api));
    await tester.pumpAndSettle();

    // 失败类别按当前语言渲染，不显示后端没有文案时的空白。
    expect(find.text('设备当前无网络，请检查网络连接'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('1.2M'), findsNothing);

    // 闸开掉再点重试：这一次是真的取回来了。
    api.failuresRemaining = 0;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('1.2M'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('数据没回来时只转圈，不闪空态', (tester) async {
    await tester.pumpWidget(_host(_FakeUsageApi(pending: true)));
    await tester.pump(const Duration(milliseconds: 100));

    // 列表自己那支转圈（RefreshIndicator 的指示器不拖就看不见）。
    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.text('还没有消耗记录'), findsNothing);
    expect(find.text('1.2M'), findsNothing);
  });

  test('UsageApi 打 /usage/tokens，三个档位的 range 参数照后端取值', () async {
    final http = _RecordingHttp();
    final api = UsageApi(http);

    for (final range in UsageRange.values) {
      await api.tokens(range);
    }

    expect(http.paths, ['/usage/tokens', '/usage/tokens', '/usage/tokens']);
    expect(http.queries.map((q) => q['range']).toList(), [
      'today',
      '7d',
      'all',
    ]);
  });

  test('UsageStats.fromJson 按后端的字段名解，缺字段折成 0/空', () {
    final stats = UsageStats.fromJson(const {
      'total': 1234567,
      'input': 345600,
      'output': 812000,
      'cached': 12345,
      'calls': 42,
      'agents': [
        {
          'agentId': 16,
          'name': 'Planner',
          'avatar': 'assets/agents/agent-planner.png',
          'avatarKey': 'agents/agent-planner.png',
          'total': 800000,
          'input': 200000,
          'output': 500000,
          'calls': 20,
        },
      ],
    });

    expect(stats.total, 1234567);
    expect(stats.cached, 12345);
    expect(stats.agents.single.agentId, 16);
    expect(stats.agents.single.name, 'Planner');
    // 头像是成对的两个字段：解不出来那一半，这一行的头像就只能每次重下。
    expect(stats.agents.single.avatarKey, 'agents/agent-planner.png');

    final bare = UsageStats.fromJson(const {});
    expect(bare.total, 0);
    expect(bare.agents, isEmpty);
  });

  // 两种语言的 Tokens 页文案：界面用例只吃得到 zh 那几句被点名的，
  // en 少写一个 key 要到用户切英文才暴露，先在这里钉住。
  test('Tokens 页的文案两种语言都给全', () {
    final zh = AppLocalizationsZh();
    expect(zh.pageTokens, 'Tokens');
    expect(zh.tokensRangeToday, '今日');
    expect(zh.tokensRange7d, '近 7 天');
    expect(zh.tokensRangeAll, '全部');
    expect(zh.tokensInputOutput('1', '2'), '输入 1 · 输出 2');
    expect(zh.tokensCalls, '调用次数');
    expect(zh.tokensCached, '缓存命中（省下的）');
    expect(zh.tokensEmpty, '还没有消耗记录');
    expect(zh.tokensLoadFailed, '用量加载失败，点击重试');

    final en = AppLocalizationsEn();
    expect(en.pageTokens, 'Tokens');
    expect(en.tokensRangeToday, 'Today');
    expect(en.tokensRange7d, 'Last 7 days');
    expect(en.tokensRangeAll, 'All');
    expect(en.tokensInputOutput('1', '2'), 'Input 1 · Output 2');
    expect(en.tokensCalls, 'Calls');
    expect(en.tokensCached, 'Cache hits (saved)');
    expect(en.tokensEmpty, 'No usage records yet');
    expect(en.tokensLoadFailed, "Couldn't load usage. Tap to retry.");
  });
}
