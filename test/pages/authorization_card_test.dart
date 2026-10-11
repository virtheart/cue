import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:palink/api/confirm_api.dart';
import 'package:palink/config/theme.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/models/message.dart';
import 'package:palink/network/http.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/widgets/message_bubble.dart';

// 授权卡的用例：渲染分派（待确认/已处理/认不出的状态）与决策那条路的行为
// （只提交一次、在飞态、失败报得出来）。真接口由 confirmApiProvider 的替身接住。

/// 决策端点的替身：记下被叫了几次、参数是什么，并能在用例手里把请求挂在飞。
class _FakeConfirmApi implements ConfirmApi {
  /// 非 null 时 `decide` 返回它的 future：演"点下去到 `message.updated` 回来之间"那一段。
  Completer<void>? hang;

  /// 非 null 时 `decide` 抛这个：注入网络/后端失败。
  Object? failure;

  final List<(String, bool)> calls = [];

  @override
  Future<void> decide(String toolCallId, {required bool confirmed}) {
    calls.add((toolCallId, confirmed));
    final error = failure;
    if (error != null) {
      return Future.error(error);
    }
    final pending = hang;
    if (pending != null) {
      return pending.future;
    }
    return Future.value();
  }
}

Message _card(String status) => Message(
  id: 'm1',
  conversationId: 'c1',
  seq: 8,
  senderType: 'AGENT',
  senderId: 1,
  type: MessageType.authorization,
  status: 'FINAL',
  time: DateTime(2026, 10, 10, 12),
  payload: AuthorizationPayload(
    toolCallId: 'call-1',
    toolName: 'agent_update_persona',
    title: '「小联」想更新自己的设定',
    status: status,
    fields: const [
      AuthorizationField(label: '年纪', oldValue: '25', newValue: '33'),
    ],
  ),
);

Future<void> _pump(WidgetTester tester, Message message, ConfirmApi api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [confirmApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        theme: buildAppTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(body: MessageBubble(message: message, avatarKey: null)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 动作区那两个按钮（同意 / 拒绝）：`FilledButton.tonal` 也是 `FilledButton`。
List<FilledButton> _buttons(WidgetTester tester) =>
    tester.widgetList<FilledButton>(find.byType(FilledButton)).toList();

void main() {
  testWidgets('待确认的卡画出旧值与新值，点同意走一次决策', (tester) async {
    final api = _FakeConfirmApi();
    await _pump(tester, _card('PENDING'), api);

    expect(find.text('年纪'), findsOneWidget);
    expect(find.textContaining('25'), findsOneWidget);
    expect(find.textContaining('33'), findsOneWidget);

    await tester.tap(find.text('同意'));
    await tester.pump();
    expect(api.calls, [('call-1', true)]);
  });

  testWidgets('拒绝走同一个端点且 confirmed=false', (tester) async {
    final api = _FakeConfirmApi();
    await _pump(tester, _card('PENDING'), api);

    await tester.tap(find.text('拒绝'));
    await tester.pump();
    expect(api.calls, [('call-1', false)]);
  });

  testWidgets('已处理过的卡不再出现按钮，只留一句结果', (tester) async {
    final api = _FakeConfirmApi();
    await _pump(tester, _card('ALLOWED'), api);

    // 按钮整个不出现，而不是留一个 onPressed:null 的：禁用态的按钮照样溅水花、
    // 照样被读屏报成可点件，然后静默 no-op。
    expect(find.text('同意'), findsNothing);
    expect(find.text('拒绝'), findsNothing);
    expect(find.text('已同意'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('第五种状态按过期渲染，不留一对能点的按钮', (tester) async {
    final api = _FakeConfirmApi();
    await _pump(tester, _card('SOMETHING_ELSE'), api);

    expect(find.text('同意'), findsNothing);
    expect(find.text('已过期，未执行'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('连点两下只提交一次，其间两个按钮都停用并给出进度', (tester) async {
    final api = _FakeConfirmApi()..hang = Completer<void>();
    await _pump(tester, _card('PENDING'), api);

    await tester.tap(find.text('同意'));
    await tester.tap(find.text('同意'));
    await tester.pump();

    // 后端是幂等的（Task 8），多点一次不会多执行一次；但端上也不该多发这一枪。
    expect(api.calls, [('call-1', true)]);
    expect(_buttons(tester), hasLength(2));
    expect(
      _buttons(tester).every((button) => button.onPressed == null),
      isTrue,
      reason: '在飞态：两个按钮都停用',
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    api.hang?.complete();
  });

  testWidgets('决策失败：按会话页既有方式把原因报出来，并退回可点', (tester) async {
    final api = _FakeConfirmApi()
      ..failure = const Failure.backend(500, '服务器在忙');
    await _pump(tester, _card('PENDING'), api);

    await tester.tap(find.text('同意'));
    await tester.pumpAndSettle();

    // 与会话页发消息失败同一个形状：前缀说清是"决策"这件事没成，后面才是 describeFailure
    // 那句话（后端 msg 原样可用）。只给原因不行——会话里几种卡混排，用户认不出是自己刚点的
    // 那一下失败了。断言整串在前缀里，而不是"两句都在"。
    expect(find.text('决策失败：服务器在忙'), findsOneWidget);
    expect(find.text('服务器在忙'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      _buttons(tester).every((button) => button.onPressed != null),
      isTrue,
      reason: '失败要退回可点，不许把用户钉在在飞态里',
    );
    expect(api.calls, [('call-1', true)]);
  });

  testWidgets('最窄支持屏宽（360）下旧值与新值仍是一行两列，不被挤成两坨', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _FakeConfirmApi();
    await _pump(tester, _card('PENDING'), api);
    expect(tester.takeException(), isNull);
    // 视口确实收到 360 逻辑宽（默认测试窗口是 800）。
    expect(tester.getSize(find.byType(MessageBubble)).width, 360);

    final label = tester.getRect(find.text('年纪'));
    final value = tester.getRect(find.text('25  →  33'));
    // 两列占的就是那条减法的结果：360 − 2×(页面留白 12 + 头像列 36 + 气泡内边距 12
    // + 卡片内边距 12 + 卡片描边 1) = 214，一分不剩也一分不溢。
    expect(label.left, 73);
    expect(value.right - label.left, 214);
    expect(value.top, label.top, reason: '同一行：值不许被挤到标签底下去');
    expect(value.left, greaterThan(label.right));
    // 旧值与新值是一段文本，两列之间还有留白：换行只发生在值自己那一列里。
    expect(tester.getSize(find.text('25  →  33')).height, lessThan(20));
    // 与会话行那句同一个键：列表里看到"等待你的确认"，点进来认得出的就是这块面。
    expect(find.text('等待你的确认'), findsOneWidget);
  });
}
