import '../l10n/app_localizations.dart';
import '../network/http.dart';

/// 把一次请求失败渲染成当前语言的一句话。
///
/// 网络层只报类别不产文案：本地失败按 [FailureKind] 取 arb 里的句子；
/// 后端失败优先用 `Result.msg`（那是后端写好的中文提示），空了才兜底成服务器异常。
String describeFailure(Failure failure, AppLocalizations l10n) {
  final kind = failure.kind;
  if (kind != null) {
    return switch (kind) {
      FailureKind.offline => l10n.failureOffline,
      FailureKind.timeout => l10n.failureTimeout,
      FailureKind.canceled => l10n.failureCanceled,
      FailureKind.connection => l10n.failureConnection,
      FailureKind.server => l10n.failureServer,
      FailureKind.badResponse => l10n.failureBadResponse,
    };
  }
  return failure.message.isNotEmpty ? failure.message : l10n.failureServer;
}
