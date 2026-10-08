import 'dart:async';
import 'dart:io' show WebSocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:palink/realtime/realtime_event.dart';
import 'package:palink/realtime/realtime_service.dart';

/// 假通道：消息、断开、关闭都捏在用例手里，全程不建真 socket。
///
/// `WebSocketChannel` 是 interface class（库外只能 implements），
/// 用 noSuchMethod 兜住 `StreamChannelMixin` 那些本用例用不到的方法。
class _FakeChannel implements WebSocketChannel {
  final StreamController<Object?> _incoming = StreamController<Object?>();

  /// sink 收到的所有载荷，按发生顺序。
  final List<Object?> sent = [];

  var _closed = false;
  _FakeSink? _sink;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  Stream<Object?> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink ??= _FakeSink(this);

  @override
  int? get closeCode => _closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  /// 模拟服务端推来一条消息。
  void emit(Object? message) => _incoming.add(message);

  /// 模拟连接断开（对端关闭或网络掉线）。
  void drop() => _incoming.close();

  void markClosed() => _closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._channel);

  final _FakeChannel _channel;

  @override
  void add(Object? data) => _channel.sent.add(data);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _channel.markClosed();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 轮询等到 [done] 成立（给异步送达留时间）；超时即红，不拿固定等待赌时序。
Future<void> _until(bool Function() done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) fail('等待超时');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('失败两次后连上：connects 只 +1，退避逐档取注入表，头是 raw token', () async {
    final channel = _FakeChannel();
    final watch = Stopwatch()..start();
    final at = <int>[];
    final factoryCalls = <Uri>[];
    final sentHeaders = <Map<String, String>>[];
    final backoffCalls = <int>[];

    final service = RealtimeService(
      apiBaseUrl: () => 'http://10.0.2.2:9999',
      connect: (uri, headers) async {
        factoryCalls.add(uri);
        sentHeaders.add(headers);
        at.add(watch.elapsedMilliseconds);
        if (factoryCalls.length <= 2) {
          throw WebSocketChannelException('连接失败');
        }
        return channel;
      },
      backoff: (attempt) {
        backoffCalls.add(attempt);
        return Duration(milliseconds: 40 * attempt);
      },
    );
    addTearDown(service.stop);

    final connected = service.connects.first;
    service.start('token-abc');
    expect(await connected, 1);

    expect(factoryCalls, hasLength(3));
    expect(backoffCalls, [1, 2]);
    // 地址由注入的 base 派生（尾部规范化在纯函数里单测）；头是 token 原值，没有 Bearer。
    expect(factoryCalls.first, Uri.parse('ws://10.0.2.2:9999/ws'));
    expect(sentHeaders.first, {'Authorization': 'token-abc'});
    // Timer 不会提前触发：两段间隔证明重连确实等了注入表的 40/80ms，
    // 且第二段 80 > 第一段 40 钉住用的是 attempt 对应的那一档。
    expect(at[1] - at[0], greaterThanOrEqualTo(35));
    expect(at[2] - at[1], greaterThanOrEqualTo(75));
  });

  test('stop() 后不再发起任何连接', () async {
    var calls = 0;
    final service = RealtimeService(
      apiBaseUrl: () => 'http://x:1',
      connect: (uri, headers) async {
        calls++;
        throw WebSocketChannelException('连接失败');
      },
      backoff: (_) => const Duration(milliseconds: 50),
    );
    addTearDown(service.stop);

    service.start('t');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(calls, 1);

    await service.stop();
    // 再等三个退避窗：停下来的服务一次都不该再碰连接工厂。
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(calls, 1);
  });

  test('pong 与二进制不进 events；未知 type 与 message.created 都进', () async {
    final channel = _FakeChannel();
    final service = RealtimeService(
      apiBaseUrl: () => 'http://x:1',
      connect: (uri, headers) async => channel,
      backoff: (_) => const Duration(milliseconds: 10),
    );
    final events = <RealtimeEvent>[];
    final sub = service.events.listen(events.add);
    addTearDown(() async {
      await sub.cancel();
      await service.stop();
    });

    final connected = service.connects.first;
    service.start('t');
    await connected;

    channel.emit('{"v":1,"type":"pong"}');
    channel.emit([1, 2, 3]);
    channel.emit('{"v":1,"type":"message.updated","data":{"x":1}}');
    channel.emit(
      '{"v":1,"type":"message.created","data":{"conversationId":"c1",'
      '"seq":9,"agentId":null,"senderType":"AGENT","type":"TEXT",'
      '"digest":"回了","lastMessageAt":1759999999999}}',
    );
    await _until(() => events.length == 2);

    expect(events.map((event) => event.type), [
      'message.updated',
      'message.created',
    ]);
    expect(events.last.messageCreated!.conversationId, 'c1');
    expect(events.last.messageCreated!.seq, 9);
  });

  test('握手 401：工厂只调一次、不走退避，并在 unauthorized 上上报', () async {
    var calls = 0;
    final backoffCalls = <int>[];
    final service = RealtimeService(
      apiBaseUrl: () => 'http://x:1',
      connect: (uri, headers) async {
        calls++;
        // 与 IOWebSocketChannel 握手被拒同形：dart:io 的 WebSocketException
        // 带 "HTTP status code: 401"，再被 WebSocketChannelException 包一层。
        throw WebSocketChannelException.from(
          WebSocketException(
            "Connection to 'ws://x:1/ws' was not upgraded to websocket",
            401,
          ),
        );
      },
      backoff: (attempt) {
        backoffCalls.add(attempt);
        return const Duration(milliseconds: 10);
      },
    );
    final rejected = <void>[];
    final connects = <int>[];
    final rejectedSub = service.unauthorized.listen(rejected.add);
    final connectsSub = service.connects.listen(connects.add);
    addTearDown(() async {
      await rejectedSub.cancel();
      await connectsSub.cancel();
      await service.stop();
    });

    service.start('t');
    await _until(() => rejected.isNotEmpty);
    // 再等六个退避窗：401 不许重连。
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(calls, 1);
    expect(backoffCalls, isEmpty);
    expect(rejected, hasLength(1));
    expect(connects, isEmpty);
  });

  test('掉线后按退避自动重连，connects 递增', () async {
    final first = _FakeChannel();
    final second = _FakeChannel();
    final channels = [first, second];
    var calls = 0;
    final service = RealtimeService(
      apiBaseUrl: () => 'http://x:1',
      connect: (uri, headers) async => channels[calls++],
      backoff: (_) => const Duration(milliseconds: 20),
    );
    final totals = <int>[];
    final sub = service.connects.listen(totals.add);
    addTearDown(() async {
      await sub.cancel();
      await service.stop();
    });

    service.start('t');
    await _until(() => totals.length == 1);

    first.drop();
    await _until(() => totals.length == 2);

    expect(totals, [1, 2]);
    expect(calls, 2);
  });

  test('连上后按注入的心跳周期发信封 ping', () async {
    final channel = _FakeChannel();
    final service = RealtimeService(
      apiBaseUrl: () => 'http://x:1',
      connect: (uri, headers) async => channel,
      backoff: (_) => const Duration(milliseconds: 10),
      pingInterval: const Duration(milliseconds: 15),
    );
    addTearDown(service.stop);

    final connected = service.connects.first;
    service.start('t');
    await connected;
    await _until(() => channel.sent.length >= 2);

    expect(channel.sent.take(2), everyElement('{"v":1,"type":"ping"}'));
  });

  test('默认值照冻结契约：心跳 30 秒，退避 1/2/4/8/16 封顶 30 秒', () {
    expect(RealtimeService.pingInterval, const Duration(seconds: 30));
    expect(
      [
        for (var attempt = 1; attempt <= 8; attempt++)
          RealtimeService.defaultBackoff(attempt),
      ],
      [
        for (final seconds in const [1, 2, 4, 8, 16, 30, 30, 30])
          Duration(seconds: seconds),
      ],
    );
  });

  test('地址非法时 start 当场抛 ArgumentError，不缩进 Future', () {
    final service = RealtimeService(apiBaseUrl: () => 'ftp://x');

    expect(() => service.start('t'), throwsArgumentError);
  });
}
