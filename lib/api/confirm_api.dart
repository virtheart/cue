import '../network/http.dart';

/// 授权决策。它不是"发一条消息"，所以走独立端点。
class ConfirmApi {
  const ConfirmApi(this._http);

  final Http _http;

  /// 同意或拒绝一次未决授权。同一 [toolCallId] 重复提交，后端按幂等处理。
  ///
  /// 返回体是空的 `Result<Void>`，与 `markRead` 同一写法；失败一律抛 [Failure]，
  /// 由界面层按会话页既有方式报出来（这里不吞、也不自己产文案）。
  Future<void> decide(String toolCallId, {required bool confirmed}) =>
      _http.post<void>(
        '/agent/confirm',
        body: {'toolCallId': toolCallId, 'confirmed': confirmed},
        decode: (_) {},
      );
}
