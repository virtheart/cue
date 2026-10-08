import 'dart:async';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/env.dart';
import 'realtime_event.dart';

/// 实时通道客户端：登录后连 `/ws`，断线指数退避重连，30 秒心跳；事件只叫醒。
///
/// 一条顺序循环管住整条链：建连失败、掉线重连、[stop] 打断都回到同一处退避判断；
/// 401 单独走出口——token 已失效，重连只是白撞。事件只作唤醒信号，数据永远走 REST。
class RealtimeService {
  /// [connect]/[backoff]/[pingInterval]/[apiBaseUrl] 是测试注入位；默认分别走
  /// IO 真连接、[defaultBackoff]、[pingInterval] 与 `Env.apiBaseUrl`。
  RealtimeService({
    Future<WebSocketChannel> Function(Uri uri, Map<String, String> headers)?
    connect,
    Duration Function(int attempt)? backoff,
    Duration? pingInterval,
    String Function()? apiBaseUrl,
  }) : _connect = connect ?? _connectDefault,
       _backoff = backoff ?? defaultBackoff,
       _pingInterval = pingInterval ?? RealtimeService.pingInterval,
       _apiBaseUrl = apiBaseUrl ?? _envApiBaseUrl;

  /// 心跳周期：服务端空闲超时 90 秒，30 秒一条 pong 留两次冗余。
  static const pingInterval = Duration(seconds: 30);

  /// 默认退避表：连续第 1..5 次失败依次 1s/2s/4s/8s/16s，之后封顶 30s。
  static Duration defaultBackoff(int attempt) =>
      Duration(seconds: const [1, 2, 4, 8, 16, 30][(attempt - 1).clamp(0, 5)]);

  static const _pingJson = '{"v":1,"type":"ping"}';

  final Future<WebSocketChannel> Function(Uri, Map<String, String>) _connect;
  final Duration Function(int attempt) _backoff;
  final Duration _pingInterval;
  final String Function() _apiBaseUrl;

  // 流在整个服务实例生命周期内有效：stop() 不关闭它们，同一实例可以再次 start()。
  final _events = StreamController<RealtimeEvent>.broadcast();
  final _connects = StreamController<int>.broadcast();
  final _unauthorized = StreamController<void>.broadcast();

  /// 解析成功的事件（`pong` 不在其内）。未知 type 照发，由消费方忽略。
  Stream<RealtimeEvent> get events => _events.stream;

  /// 每连上一次发一个新值（1、2、3…），供上层做"上线拉取"。
  Stream<int> get connects => _connects.stream;

  /// 握手被 401 拒的时刻。服务已停、不会重连；上层据此走登出（本服务不碰会话）。
  Stream<void> get unauthorized => _unauthorized.stream;

  bool _stopped = true;

  /// 每次 [start] +1：旧循环的尾巴可能晚于新循环醒来，用它把旧尾巴钉死。
  int _generation = 0;
  int _connectCount = 0;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;
  Timer? _retryTimer;
  Completer<void>? _retryDone;
  Completer<void>? _drained;

  /// 开始连接。地址在同步段派生：`Env` 配错时当场抛，不缩进一个看不见的 Future。
  ///
  /// 已在运行时忽略重复 [start]；[stop] 之后可以再次 [start]。
  void start(String token) {
    if (!_stopped) {
      return;
    }
    final uri = Uri.parse(realtimeUrlFrom(_apiBaseUrl()));
    _stopped = false;
    unawaited(_run(uri, token, ++_generation));
  }

  /// 停掉建连/心跳/重连，并放行正在等待的退避与排空；幂等，可再 [start]。
  Future<void> stop() async {
    _halt();
    final subscription = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    await subscription?.cancel();
    await channel?.sink.close();
  }

  Future<void> _run(Uri uri, String token, int generation) async {
    var attempt = 1;
    while (_live(generation)) {
      WebSocketChannel channel;
      try {
        channel = await _connect(uri, {'Authorization': token});
      } on Object catch (error) {
        if (!_live(generation)) {
          return; // stop() 落在建连途中：不重连、也不上报
        }
        if (_isUnauthorized(error)) {
          _halt();
          _unauthorized.add(null);
          return;
        }
        await _sleep(_backoff(attempt));
        attempt++;
        continue;
      }
      if (!_live(generation)) {
        await _close(channel); // stop() 落在建连途中，但这次建成了
        return;
      }
      attempt = 1;
      _channel = channel;
      _connectCount++;
      _connects.add(_connectCount);
      _pingTimer = Timer.periodic(
        _pingInterval,
        (_) => channel.sink.add(_pingJson),
      );
      await _drain(channel);
      await _close(channel);
      if (!_live(generation)) {
        return;
      }
      await _sleep(_backoff(attempt)); // 掉线后先退避再重连
      attempt++;
    }
  }

  /// 等这条连接结束：对端关闭、出错或 [stop]；消息在 listen 回调里落地。
  Future<void> _drain(WebSocketChannel channel) {
    final done = Completer<void>();
    _drained = done;
    _subscription = channel.stream.listen(
      _onMessage,
      onError: (Object _) => _complete(done),
      onDone: () => _complete(done),
      cancelOnError: true,
    );
    return done.future;
  }

  void _onMessage(Object? message) {
    if (message is! String) {
      return; // 协议里全是 JSON 文本，字节流在客户端没有语义
    }
    final event = parseRealtimeEvent(message);
    if (event == null || event.type == 'pong') {
      return; // 解析不出来的一律丢；pong 是心跳回执，不进流
    }
    _events.add(event);
  }

  /// 收掉一条连接的零件。只认属于 [channel] 的那一份，别踩到新循环已建立的状态。
  Future<void> _close(WebSocketChannel channel) async {
    if (identical(_channel, channel)) {
      _pingTimer?.cancel();
      _pingTimer = null;
      final subscription = _subscription;
      _subscription = null;
      _drained = null;
      await subscription?.cancel();
    }
    await channel.sink.close();
  }

  /// 可被 [stop] 打断的退避等待。
  Future<void> _sleep(Duration duration) async {
    if (duration <= Duration.zero || _stopped) {
      return;
    }
    final done = Completer<void>();
    _retryDone = done;
    _retryTimer = Timer(duration, () => _complete(done));
    await done.future;
    if (identical(_retryDone, done)) {
      _retryTimer = null;
      _retryDone = null;
    }
  }

  /// 标停并放行所有等待点；各 await 醒来看到 [_live] 为假就退出。
  void _halt() {
    _stopped = true;
    _pingTimer?.cancel();
    _pingTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    final retryDone = _retryDone;
    _retryDone = null;
    if (retryDone != null) {
      _complete(retryDone);
    }
    final drained = _drained;
    _drained = null;
    if (drained != null) {
      _complete(drained);
    }
  }

  static void _complete(Completer<void> completer) {
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  bool _live(int generation) => !_stopped && generation == _generation;

  /// 握手被拒的判定照冻结契约：错误文本里带 `HTTP status code: 401`。dart:io 在非 101 时抛
  /// "…was not upgraded to websocket, HTTP status code: 401"，经 `WebSocketChannelException`
  /// 包装后 toString 仍带着它。只认这段完整文本，不认裸 `401`：端口号、超时毫秒数里
  /// 出现同样的数字串是常有的事，误判会把还能用的连接停掉并走登出。
  static bool _isUnauthorized(Object error) =>
      error.toString().contains('HTTP status code: 401');

  /// 默认建连：自定义头只有 IO 实现支持（移动端就是 IO）；`ready` 成功才算连上。
  ///
  /// connectTimeout 用 `Env.requestTimeout`：没有它时死网络上首次建连会一直挂到 OS 超时
  /// （分钟级），退避重连的"1s/2s/4s"承诺就成了空话。
  static Future<WebSocketChannel> _connectDefault(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final channel = IOWebSocketChannel.connect(
      uri,
      headers: headers,
      connectTimeout: Env.requestTimeout,
    );
    await channel.ready;
    return channel;
  }

  static String _envApiBaseUrl() => Env.apiBaseUrl;
}
