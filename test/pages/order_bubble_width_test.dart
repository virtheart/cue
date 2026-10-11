import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:palink/config/theme.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/models/message.dart';
import 'package:palink/widgets/message_bubble.dart';

// 订单卡的宽度：钉它不许顶破一行可用宽（360 与更窄的 320 各测一次）。
// 可用宽不是新造魔数，就是 `message_bubble.dart` 文件头那条减法——订单卡没有自己那层面
// （授权卡另有卡片内边距与描边，订单卡没有），所以只减到气泡内边距为止。

/// 页面左右留白（`_pagePadding`）。
const double _pagePadding = 12;

/// 一侧头像列占掉的宽（`_avatarSize` 28 + `_avatarGap` 8）；两侧各让出这么多。
const double _avatarColumn = 28 + 8;

/// 气泡自己的内边距（`_bubblePadding`）。
const double _bubblePadding = 12;

/// 一行可用宽 = 屏宽 − 2×(页面留白 + 头像列 + 气泡内边距)。
double _usableWidth(double screenWidth) =>
    screenWidth - 2 * (_pagePadding + _avatarColumn + _bubblePadding);

Message _order() => Message(
  id: 'm1',
  conversationId: 'c1',
  seq: 8,
  senderType: 'AGENT',
  senderId: 1,
  type: MessageType.order,
  status: 'FINAL',
  time: DateTime(2026, 10, 10, 12),
  payload: const OrderPayload(
    title: '手冲咖啡套装',
    status: '待支付',
    amount: '¥128.00',
    items: [
      OrderItem(name: '滤杯', price: '¥58.00'),
      OrderItem(name: '分享壶', price: '¥70.00'),
    ],
  ),
);

/// 卡片本体那一列：标题行里有 `Expanded`，所以它的宽就是卡片占的宽。
Finder _card(WidgetTester tester) =>
    find.ancestor(of: find.text('手冲咖啡套装'), matching: find.byType(Row)).first;

Future<void> _pumpAt(WidgetTester tester, double screenWidth) async {
  tester.view.physicalSize = Size(screenWidth * 2, 1280);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(body: MessageBubble(message: _order(), avatarKey: null)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('订单卡在最窄支持屏宽（360）下正好占满可用宽，不溢出', (tester) async {
    await _pumpAt(tester, 360);

    expect(tester.takeException(), isNull);
    final usable = _usableWidth(360);
    final card = tester.getSize(_card(tester));
    expect(card.width, lessThanOrEqualTo(usable));
    // 卡片不靠自己的魔数撑宽：它继承的就是那条减法的结果（360 − 120 = 240）。
    expect(card.width, usable);
    expect(usable, 240);
  });

  testWidgets('屏宽收到 320 时订单卡跟着变窄，不越出可用宽', (tester) async {
    await _pumpAt(tester, 320);

    expect(tester.takeException(), isNull);
    final usable = _usableWidth(320);
    final card = tester.getSize(_card(tester));
    expect(card.width, lessThanOrEqualTo(usable));
    expect(card.width, usable);
    expect(usable, 200);
  });
}
