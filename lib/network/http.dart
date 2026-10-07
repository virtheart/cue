import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';

import '../config/env.dart';

/// 本地就能判定原因的失败类别。这一层不产界面文案，文案由 `utils/labels.dart` 按当前语言渲染。
enum FailureKind { offline, timeout, canceled, connection, server, badResponse }

/// 请求失败的唯一表示。后端 `code` 与 HTTP 状态同值，所以不另立业务码。
class Failure implements Exception {
  /// 后端返回的失败：`message` 是后端 `Result.msg`，可直接给人看。
  const Failure.backend(this.code, this.message) : kind = null;

  /// 本地判定出来的失败（无网络、超时等）：没有后端文案，界面按 [kind] 取当前语言的句子。
  const Failure.local(this.kind) : code = 0, message = '';

  final int code;

  /// 后端给的文案；本地失败时为空串。
  final String message;

  /// 本地失败的类别；后端失败时为 null。
  final FailureKind? kind;

  bool get isUnauthorized => code == 401;

  @override
  String toString() =>
      message.isNotEmpty ? message : 'Failure(code=$code, kind=${kind?.name})';
}

/// dio 的唯一落点：注入 Authorization、解 `Result{code,msg,data}`、把异常统一转 [Failure]。
///
/// 上层只调 [get]/[post]/[postFile] 并给一个解码函数，拿到的就是已解包的业务数据。
class Http {
  Http({required this.token, this.onUnauthorized});

  /// 上传专用超时。PRD §7.6 的 5s 是按 JSON 接口定的，几 MB 的手机直出照片在 4G 上必挂。
  static const uploadTimeout = Duration(seconds: 30);

  /// 取当前会话 token；返回 null 则不带 Authorization 头。用回调而不是直接依赖会话状态，
  /// 这样本层不知道 auth 的存在。
  final String? Function() token;

  /// 收到 401 时的回调（清会话、跳登录由上层决定）。
  final void Function()? onUnauthorized;

  final Connectivity _connectivity = Connectivity();

  late final Dio _dio =
      Dio(
          BaseOptions(
            baseUrl: Env.apiBaseUrl,
            connectTimeout: Env.requestTimeout,
            receiveTimeout: Env.requestTimeout,
          ),
        )
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final value = token();
              if (value != null && value.isNotEmpty) {
                // 后端 sa-token.token-name=Authorization，值原样放，不带 Bearer 前缀。
                options.headers['Authorization'] = value;
              }
              handler.next(options);
            },
          ),
        );

  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic data) decode,
  }) => _send('GET', path, query: query, decode: decode);

  Future<T> post<T>(
    String path, {
    Map<String, dynamic>? body,
    required T Function(dynamic data) decode,
  }) => _send('POST', path, body: body, decode: decode);

  /// 整体更新类接口用（如推进已读游标）。语义与 [post] 一致，只是方法名不同。
  Future<T> put<T>(
    String path, {
    Map<String, dynamic>? body,
    required T Function(dynamic data) decode,
  }) => _send('PUT', path, body: body, decode: decode);

  /// 文件上传：multipart 表单，只带文件名，类型由服务端判定。
  Future<T> postFile<T>(
    String path, {
    required List<int> bytes,
    required String filename,
    required T Function(dynamic data) decode,
  }) async {
    if (!await _isOnline()) throw const Failure.local(FailureKind.offline);
    try {
      final response = await _dio.request<dynamic>(
        path,
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(bytes, filename: filename),
        }),
        options: Options(
          method: 'POST',
          // 握手也要放宽：冷启动的 TCP+TLS 建连正是弱网上先撑不住的那一段，
          // 只改 send/receive 的话它仍吃 BaseOptions 的 5s。
          connectTimeout: uploadTimeout,
          sendTimeout: uploadTimeout,
          receiveTimeout: uploadTimeout,
        ),
      );
      return decode(_unwrap(response.data));
    } on DioException catch (e) {
      throw _toFailure(e);
    }
  }

  Future<T> _send<T>(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    required T Function(dynamic data) decode,
  }) async {
    // 设备明确没有连接就直接失败，不等 5s 超时（PRD §7.6 弱网要求）。
    if (!await _isOnline()) throw const Failure.local(FailureKind.offline);
    try {
      final response = await _dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(method: method),
      );
      return decode(_unwrap(response.data));
    } on DioException catch (e) {
      throw _toFailure(e);
    }
  }

  /// 结果为空时按"平台报不出类型"处理，放行请求，不能因此把请求判死。
  Future<bool> _isOnline() async {
    final result = await _connectivity.checkConnectivity();
    return result.isEmpty || result.any((it) => it != ConnectivityResult.none);
  }

  /// 拆 `Result{code,msg,data}`：code=200 才继续，否则转 [Failure]。
  dynamic _unwrap(dynamic data) {
    if (data is! Map) throw const Failure.local(FailureKind.badResponse);
    final code = (data['code'] as num?)?.toInt() ?? 0;
    final msg = data['msg'] as String? ?? '';
    if (code != 200) {
      if (code == 401) onUnauthorized?.call();
      throw Failure.backend(code, msg);
    }
    return data['data'];
  }

  Failure _toFailure(DioException e) {
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return const Failure.local(FailureKind.timeout);
    }
    if (e.type == DioExceptionType.cancel) {
      return const Failure.local(FailureKind.canceled);
    }
    final response = e.response;
    if (response == null) return const Failure.local(FailureKind.connection);

    // 非 2xx 也走这里（dio 把 401/500 当异常）：后端仍是 Result 信封，能拆出 msg 就用。
    final code = response.statusCode ?? 0;
    if (code == 401) onUnauthorized?.call();
    final msg = response.data is Map
        ? (response.data!['msg'] as String? ?? '')
        : '';
    return Failure.backend(code, msg);
  }
}
