import 'package:flutter_test/flutter_test.dart';

import 'package:palink/realtime/realtime_event.dart';

void main() {
  group('parseRealtimeEvent', () {
    // 后端冻结契约的原样信封：七个 data 字段一个不多一个不少。
    const created =
        '{"v":1,"type":"message.created","data":{"conversationId":"66f0",'
        '"seq":42,"agentId":7,"senderType":"AGENT","type":"TEXT",'
        '"digest":"这条消息的摘要","lastMessageAt":1759999999999}}';

    test('message.created 七字段照冻结契约解析', () {
      final event = parseRealtimeEvent(created)!;

      expect(event.type, 'message.created');
      final message = event.messageCreated!;
      expect(message.conversationId, '66f0');
      expect(message.seq, 42);
      expect(message.agentId, 7);
      expect(message.senderType, 'AGENT');
      expect(message.type, 'TEXT');
      expect(message.digest, '这条消息的摘要');
      expect(message.lastMessageAt, 1759999999999);
    });

    test('agentId 是显式 null 时得 null，不抛', () {
      final event = parseRealtimeEvent(
        '{"v":1,"type":"message.created","data":{"conversationId":"c1",'
        '"seq":1,"agentId":null,"senderType":"SYSTEM","type":"ORDER",'
        '"digest":"[订单]","lastMessageAt":1}}',
      )!;

      expect(event.messageCreated!.agentId, isNull);
    });

    test('缺字段按缺省收下（agentId 缺席同样得 null）', () {
      final event = parseRealtimeEvent(
        '{"v":1,"type":"message.created","data":{}}',
      )!;

      final message = event.messageCreated!;
      expect(message.conversationId, '');
      expect(message.seq, 0);
      expect(message.agentId, isNull);
      expect(message.senderType, 'USER');
      expect(message.type, '');
      expect(message.digest, '');
      expect(message.lastMessageAt, 0);
    });

    test('pong 字面量（没有 data）也解析成事件', () {
      final event = parseRealtimeEvent('{"v":1,"type":"pong"}')!;

      expect(event.type, 'pong');
      expect(event.data, isEmpty);
      // 只有 message.created 有七字段视图，其它 type 拿不到。
      expect(event.messageCreated, isNull);
    });

    test('未知 type 照常解析——筛选是消费方的事，解析层不筛', () {
      final event = parseRealtimeEvent(
        '{"v":1,"type":"agent.updated","data":{"x":1}}',
      )!;

      expect(event.type, 'agent.updated');
      expect(event.data, {'x': 1});
      // 取用器只按 type 给视图，不认识的一律 null，绝不把事件本身弄丢。
      expect(event.messageCreated, isNull);
      expect(event.messageUpdated, isNull);
    });

    test('message.updated 解出整份新 content', () {
      final event = parseRealtimeEvent(
        '{"v":1,"type":"message.updated","data":{"conversationId":"c1",'
        '"messageId":"m1","seq":8,"type":"AUTHORIZATION",'
        '"content":"{\\"status\\":\\"EXPIRED\\"}","updatedAt":1700000000000}}',
      );

      final updated = event!.messageUpdated!;
      expect(updated.conversationId, 'c1');
      expect(updated.messageId, 'm1');
      expect(updated.seq, 8);
      expect(updated.type, 'AUTHORIZATION');
      // content 是一段 JSON 字符串，解析层不许替它二次解析：整份替换的语义归 applyUpdated。
      expect(updated.content, '{"status":"EXPIRED"}');
      expect(updated.updatedAt, 1700000000000);
    });

    test('message.updated 没有 messageId 时按不可用处理', () {
      final event = parseRealtimeEvent(
        '{"v":1,"type":"message.updated","data":{"conversationId":"c1"}}',
      );

      // 改不到东西的事件不往下传，但事件本身照出——解析层不按 type 筛这条纪律不许破。
      expect(event, isNotNull);
      expect(event!.type, 'message.updated');
      expect(event.messageUpdated, isNull);
    });

    test('message.updated 缺字段按缺省收下（seq/updatedAt 缺席得 0，不是抛）', () {
      final event = parseRealtimeEvent(
        '{"v":1,"type":"message.updated","data":{"messageId":"m1"}}',
      )!;

      final updated = event.messageUpdated!;
      expect(updated.conversationId, '');
      expect(updated.seq, 0);
      expect(updated.type, '');
      expect(updated.content, '');
      expect(updated.updatedAt, 0);
    });

    test('不是 JSON / 顶层不是对象 / 缺 type / data 不是对象 → null', () {
      for (final raw in const [
        'not json',
        '["v",1]',
        '123',
        '{"v":1,"data":{}}',
        '{"v":1,"type":7,"data":{}}',
        '{"v":1,"type":"message.created","data":[]}',
        '{"v":1,"type":"message.created","data":"x"}',
      ]) {
        expect(parseRealtimeEvent(raw), isNull, reason: raw);
      }
    });
  });

  group('realtimeUrlFrom', () {
    test('http→ws、https→wss，尾部斜杠规范化后拼 /ws', () {
      expect(realtimeUrlFrom('http://10.0.2.2:9999'), 'ws://10.0.2.2:9999/ws');
      expect(realtimeUrlFrom('http://10.0.2.2:9999/'), 'ws://10.0.2.2:9999/ws');
      expect(realtimeUrlFrom('https://x/'), 'wss://x/ws');
      expect(
        realtimeUrlFrom('https://api.example.com'),
        'wss://api.example.com/ws',
      );
    });

    test('不是 http(s) 开头 → ArgumentError（配错地址要响亮地红）', () {
      for (final base in const ['10.0.2.2:9999', 'ftp://x', 'wss://x']) {
        expect(() => realtimeUrlFrom(base), throwsArgumentError, reason: base);
      }
    });
  });
}
