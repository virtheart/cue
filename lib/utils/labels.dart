import '../l10n/app_localizations.dart';
import '../models/conversation.dart';
import '../models/user.dart';
import '../network/http.dart';

/// 一个人的显示名：昵称没填（后端可能给空串）就回用户名。我的页与消息气泡两侧都取这一句。
String displayName(User user) =>
    (user.nickname?.isEmpty ?? true) ? user.username : user.nickname!;

/// 会话行那一句摘要：非 TEXT 的类型后端摘要恒为空串（`MessageWriter.digest`），
/// 所以这一类一律按 `lastType` 查本地文案——授权卡那条不给，列表里就是一片空白。
///
/// 类型与文案的对应只有这一处：会话列表读它，加一种展示类型只动这里的 switch。
String conversationDigest(Conversation conversation, AppLocalizations l10n) =>
    switch (conversation.lastType) {
      'IMAGE' => l10n.digestImage,
      'FILE' => l10n.digestFile,
      'ORDER' => l10n.digestOrder,
      'AUTHORIZATION' => l10n.msgAuthorization,
      _ => conversation.lastDigest ?? '',
    };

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
