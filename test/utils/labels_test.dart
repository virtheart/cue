import 'package:flutter_test/flutter_test.dart';

import 'package:palink/l10n/app_localizations_en.dart';
import 'package:palink/l10n/app_localizations_zh.dart';
import 'package:palink/models/conversation.dart';
import 'package:palink/network/http.dart';
import 'package:palink/utils/labels.dart';

void main() {
  test('本地失败按当前语言取句子', () {
    const failure = Failure.local(FailureKind.offline);

    expect(describeFailure(failure, AppLocalizationsZh()), '设备当前无网络，请检查网络连接');
    expect(
      describeFailure(failure, AppLocalizationsEn()),
      'No network connection. Check your network and try again.',
    );
  });

  test('后端失败优先用 Result.msg，空了才兜底', () {
    expect(
      describeFailure(Failure.backend(400, '用户名或密码错误'), AppLocalizationsEn()),
      '用户名或密码错误',
    );
    expect(
      describeFailure(Failure.backend(500, ''), AppLocalizationsEn()),
      'Server error. Please try again later.',
    );
  });

  test('会话行摘要按 lastType 取本地文案，授权那条两种语言都给全', () {
    const card = Conversation(
      id: 'c1',
      agentId: 16,
      lastSeq: 8,
      unread: 1,
      lastType: 'AUTHORIZATION',
    );
    // 非 TEXT 的摘要后端恒为空串（MessageWriter.digest），不给这一句就是一片空白。
    expect(conversationDigest(card, AppLocalizationsZh()), '等待你的确认');
    expect(
      conversationDigest(card, AppLocalizationsEn()),
      'Waiting for your confirmation',
    );

    const image = Conversation(
      id: 'c1',
      agentId: 16,
      lastSeq: 8,
      unread: 0,
      lastType: 'IMAGE',
    );
    expect(conversationDigest(image, AppLocalizationsZh()), '[图片]');

    const text = Conversation(
      id: 'c1',
      agentId: 16,
      lastSeq: 8,
      unread: 0,
      lastType: 'TEXT',
      lastDigest: '真摘要',
    );
    expect(conversationDigest(text, AppLocalizationsZh()), '真摘要');
  });
}
