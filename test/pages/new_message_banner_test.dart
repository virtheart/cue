import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:palink/api/conversation_api.dart';
import 'package:palink/app.dart';
import 'package:palink/config/theme.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/l10n/app_localizations_en.dart';
import 'package:palink/l10n/app_localizations_zh.dart';
import 'package:palink/models/conversation.dart';
import 'package:palink/models/message.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/providers/realtime_providers.dart';
import 'package:palink/realtime/realtime_event.dart';
import 'package:palink/realtime/realtime_service.dart';
import 'package:palink/routes.dart';
import 'package:palink/widgets/app_avatar.dart';
import 'package:palink/widgets/new_message_banner.dart';

// 全局横幅的用例：组件级把状态喂进 bannerProvider 验渲染与三个收起出口
// （4 秒 / 上滑 / 点击），末尾一条走真 PalinkApp 验 app.dart 的接线——
// 横幅由 builder 画在根上、点击进的是该 agent 的 chat。

/// 服务替身：接线用例不建真连接，五件接口面摆着即可（真服务一条逻辑都不该跑）。
class _FakeRealtimeService implements RealtimeService {
  final eventsController = StreamController<RealtimeEvent>.broadcast();
  final connectsController = StreamController<int>.broadcast();
  final unauthorizedController = StreamController<void>.broadcast();

  @override
  Stream<RealtimeEvent> get events => eventsController.stream;

  @override
  Stream<int> get connects => connectsController.stream;

  @override
  Stream<void> get unauthorized => unauthorizedController.stream;

  @override
  void start(String token) {}

  @override
  Future<void> stop() async {}

  Future<void> dispose() async {
    await eventsController.close();
    await connectsController.close();
    await unauthorizedController.close();
  }
}

/// 接线用例只走"首页列表 → 点横幅进 chat"两跳；listAll/open/messages 给真数据，
/// 其余端点本用例碰不到，响亮失败而不是假成功。
class _FakeConversationApi implements ConversationApi {
  static const c1 = Conversation(
    id: 'c1',
    agentId: 16,
    lastSeq: 1,
    unread: 0,
    agentName: '行前助理',
    agentAvatar: 'assets/agents/agent-planner.png',
    agentAvatarKey: 'agents/agent-planner.png',
  );
  static const c2 = Conversation(
    id: 'c2',
    agentId: 15,
    lastSeq: 1,
    unread: 0,
    agentName: 'Researcher',
    agentAvatar: 'assets/agents/agent-researcher.png',
    agentAvatarKey: 'agents/agent-researcher.png',
  );

  @override
  Future<List<Conversation>> listAll() async => const [c1, c2];

  @override
  Future<Conversation> open(int agentId) async => agentId == 15 ? c2 : c1;

  @override
  Future<List<Message>> messages(
    String conversationId, {
    int? sinceSeq,
    int? beforeSeq,
    int limit = 50,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('本用例不该调 ${invocation.memberName}');
}

BannerItem _banner({
  String conversationId = 'c1',
  int agentId = 16,
  String title = '行前助理',
  String digest = '我下周三从上海去东京',
}) => BannerItem(
  conversationId: conversationId,
  agentId: agentId,
  avatarUrl: 'assets/agents/agent-planner.png',
  avatarKey: 'agents/agent-planner.png',
  title: title,
  digest: digest,
);

/// 组件级宿主：真主题 + 真 l10n（横幅那条"新消息"要走 gen-l10n 的键），
/// 层次照抄 app.dart——横幅由 Positioned 叠在页面之上。
Widget _host(ValueChanged<int> onTap) => ProviderScope(
  child: MaterialApp(
    theme: buildAppTheme(),
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Stack(
        children: [
          const SizedBox.expand(),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: NewMessageBanner(onTap: onTap),
          ),
        ],
      ),
    ),
  ),
);

ProviderContainer _containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(NewMessageBanner)));

/// 新消息到：桥写状态的那一下。单帧 pump——计时用例要的是未被动画吃掉的钟。
Future<void> _show(WidgetTester tester, BannerItem item) async {
  _containerOf(tester).read(bannerProvider.notifier).state = item;
  await tester.pump();
}

void main() {
  testWidgets('有条目时渲染头像、标题与单行摘要，从顶部滑入', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(taps.add));
    expect(find.byType(NewMessageBanner), findsOneWidget);
    expect(find.text('行前助理'), findsNothing); // null = 不显示

    await _show(tester, _banner());
    await tester.pumpAndSettle();

    // 头像：地址原样交给全站唯一的头像件，形状沿用列表行的方图圆角。
    final avatar = find.byType(AppAvatar);
    expect(avatar, findsOneWidget);
    expect(
      tester.widget<AppAvatar>(avatar).url,
      'assets/agents/agent-planner.png',
    );
    // 横幅比会话列表多活一手（重取列表后这一条还在屏上），key 必须一起带过来，
    // 只带地址的话它每次弹出来都是一张新图。
    expect(
      tester.widget<AppAvatar>(avatar).cacheKey,
      'agents/agent-planner.png',
    );
    expect(tester.widget<AppAvatar>(avatar).square, isTrue);
    expect(tester.getSize(avatar), const Size(44, 44));

    // 文案三层：新消息眉标 / 名称 / 摘要（单行截断）。
    expect(find.text('新消息'), findsOneWidget);
    expect(find.text('行前助理'), findsOneWidget);
    final digest = tester.widget<Text>(find.text('我下周三从上海去东京'));
    expect(digest.maxLines, 1);
    expect(digest.overflow, TextOverflow.ellipsis);

    // 入场是 flutter_animate 的滑入 + 淡入；没有它这条会绿在"直接出现"上。
    expect(
      find.descendant(
        of: find.byType(NewMessageBanner),
        matching: find.byType(Animate),
      ),
      findsOneWidget,
    );
  });

  testWidgets('位置：顶部安全区下沿 + 横向 16（与列表行留白一致）', (tester) async {
    await tester.pumpWidget(_host((_) {}));
    await _show(tester, _banner());
    await tester.pumpAndSettle();

    // 玻璃面会给内容一点纵向内缩，所以不比绝对值：先量无安全区的基线，
    // 再开 47 逻辑像素的安全区——头像的位移必须正好是 47。
    final before = tester.getRect(find.byType(AppAvatar)).top;
    tester.view.padding = const FakeViewPadding(
      top: 141,
    ); // 141 物理 ÷ dpr 3 = 47 逻辑
    addTearDown(tester.view.resetPadding);
    await tester.pump();
    final after = tester.getRect(find.byType(AppAvatar)).top;
    expect(after - before, 47); // 安全区下沿，一分不多一分不少

    // 横向：外 16（列表行的左右留白就是 16）+ 玻璃卡内 12。
    expect(tester.getRect(find.byType(AppAvatar)).left, 28);
  });

  testWidgets('4 秒自动收起（3 秒还在、第 4 秒收掉并清状态）', (tester) async {
    await tester.pumpWidget(_host((_) {}));
    await _show(tester, _banner());

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('行前助理'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('行前助理'), findsNothing);
    expect(_containerOf(tester).read(bannerProvider), isNull);
  });

  testWidgets('新事件替换内容（不排队）且 4 秒从头计', (tester) async {
    await tester.pumpWidget(_host((_) {}));
    await _show(tester, _banner());
    await tester.pump(const Duration(seconds: 3)); // 第一条约剩 1 秒

    await _show(
      tester,
      _banner(
        conversationId: 'c2',
        agentId: 15,
        title: 'Researcher',
        digest: '来自 c2 的新消息',
      ),
    );
    expect(find.text('行前助理'), findsNothing); // 替换，不叠加
    expect(find.text('Researcher'), findsOneWidget);
    expect(find.text('来自 c2 的新消息'), findsOneWidget);

    // 新内容重新起 4 秒：第 6 秒（第一批的 4 秒早过）还挂着，第 7 秒才收。
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Researcher'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Researcher'), findsNothing);
  });

  testWidgets('点击：把 agentId 交给回调、横幅立即收起', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(taps.add));
    // agentId 取非直觉值：谁把回调参数接成 conversationId 或列表下标之类的
    // 别的东西，这里都会红。
    await _show(tester, _banner(agentId: 42));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(NewMessageBanner));
    await tester.pump();

    expect(taps, [42]);
    expect(find.text('行前助理'), findsNothing);
    expect(_containerOf(tester).read(bannerProvider), isNull);
  });

  testWidgets('上滑越过判定线收起；小幅上滑不误收也不当点击', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(_host(taps.add));
    await _show(tester, _banner());
    await tester.pumpAndSettle();

    // 25px 上滑：刚过拖动识别的 slop，累计位移很小，不算"上滑消掉"。
    await tester.drag(find.byType(NewMessageBanner), const Offset(0, -25));
    await tester.pump();
    expect(find.text('行前助理'), findsOneWidget);

    // 60px 上滑：跨过判定线（手势开头约 20px 被 slop 吃掉，余下约 40 > 24）。
    await tester.drag(find.byType(NewMessageBanner), const Offset(0, -60));
    await tester.pump();
    expect(find.text('行前助理'), findsNothing);
    expect(_containerOf(tester).read(bannerProvider), isNull);
    expect(taps, isEmpty); // 上滑是收起，不是点击
  });

  testWidgets('系统开了"减弱动态效果"：直接出现（无 Animate），行为照旧', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );

    final taps = <int>[];
    await tester.pumpWidget(_host(taps.add));
    await _show(tester, _banner());

    expect(find.byType(Animate), findsNothing); // login_page 同款：不滑不淡
    expect(find.text('行前助理'), findsOneWidget);

    await tester.tap(find.byType(NewMessageBanner));
    await tester.pump();
    expect(taps, [16]);
  });

  testWidgets('app.dart 的 builder 把横幅画在根上；点击进该 agent 的 chat 并收起', (
    tester,
  ) async {
    final realtime = _FakeRealtimeService();
    addTearDown(realtime.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          realtimeServiceProvider.overrideWithValue(realtime),
          conversationApiProvider.overrideWithValue(_FakeConversationApi()),
        ],
        child: PalinkApp(router: createAppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PalinkApp)),
    );
    container.read(bannerProvider.notifier).state = _banner(
      conversationId: 'c2',
      agentId: 15,
      title: 'Researcher',
      digest: '来自 c2 的新消息',
    );
    await tester.pumpAndSettle();

    // 横幅真的画在路由视图之上（builder 那层 Stack）。
    expect(find.text('来自 c2 的新消息'), findsOneWidget);

    await tester.tap(find.byType(NewMessageBanner));
    await tester.pumpAndSettle();

    // 点击即收，导航交给 PalinkApp 已持有的 router：agentId=15 → 打开的就是 c2。
    expect(container.read(bannerProvider), isNull);
    expect(container.read(activeConversationIdProvider), 'c2');
    expect(find.byIcon(Icons.arrow_back_ios_new), findsOneWidget); // 已在 chat 页
  });

  test('两种语言的横幅文案都给全', () {
    expect(AppLocalizationsZh().bannerNewMessage, '新消息');
    expect(AppLocalizationsEn().bannerNewMessage, 'New message');
  });
}
