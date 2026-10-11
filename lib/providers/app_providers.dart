import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api/agent_api.dart';
import '../api/auth_api.dart';
import '../api/confirm_api.dart';
import '../api/conversation_api.dart';
import '../api/file_api.dart';
import '../api/usage_api.dart';
import '../api/user_api.dart';
import '../models/user.dart';
import '../network/http.dart';
import '../sound/message_sound.dart';
import '../storage/token_storage.dart';
import '../utils/avatar_source.dart';

/// 启动时从本地读到的 token，由 `main.dart` 覆盖。没有则为 null，应用直接停在登录页。
final storedTokenProvider = Provider<String?>((ref) => null);

/// dio 单例。token 用回调取，所以这里不依赖会话状态的构建顺序。
final httpProvider = Provider<Http>(
  (ref) => Http(
    token: () => ref.read(sessionProvider).token,
    onUnauthorized: () => ref.read(sessionProvider.notifier).clear(),
  ),
);

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.watch(httpProvider)),
);

final userApiProvider = Provider<UserApi>(
  (ref) => UserApi(ref.watch(httpProvider)),
);

final agentApiProvider = Provider<AgentApi>(
  (ref) => AgentApi(ref.watch(httpProvider)),
);

final conversationApiProvider = Provider<ConversationApi>(
  (ref) => ConversationApi(ref.watch(httpProvider)),
);

/// 授权决策（同意/拒绝一张授权卡）。测试里 override 成记账的假件。
final confirmApiProvider = Provider<ConfirmApi>(
  (ref) => ConfirmApi(ref.watch(httpProvider)),
);

final usageApiProvider = Provider<UsageApi>(
  (ref) => UsageApi(ref.watch(httpProvider)),
);

final fileApiProvider = Provider<FileApi>(
  (ref) => FileApi(ref.watch(httpProvider)),
);

/// 换头像的图片来源；测试里 override 成假的。
final avatarSourceProvider = Provider<AvatarSource>(
  (ref) => const ImagePickerAvatarSource(),
);

/// 新消息提示音；测试里 override 成记账的假件（真件要过平台通道）。
final messageSoundProvider = Provider<MessageSound>((ref) {
  final sound = MessageSound();
  ref.onDispose(sound.dispose);
  return sound;
});

/// 安装包版本（"我的"页展示）。`1.0.0+1` 这种形态：版本名 + 构建号。
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${info.buildNumber}';
});

/// 登录态：token + 当前用户资料。全工程唯一持有 token 的地方。
class SessionState {
  const SessionState({this.token, this.user});

  final String? token;
  final User? user;

  bool get isLoggedIn => token != null && token!.isNotEmpty;
}

class SessionNotifier extends Notifier<SessionState> {
  @override
  SessionState build() => SessionState(token: ref.read(storedTokenProvider));

  /// 登录：成功后 token 落盘，user 直接取登录响应里的那份。
  Future<void> login({
    required String username,
    required String password,
  }) async {
    final result = await ref
        .read(authApiProvider)
        .login(username: username, password: password);
    await TokenStorage.save(result.token);
    state = SessionState(token: result.token, user: result.user);
  }

  /// 同一时刻只留一个在飞的拉资料请求。
  ///
  /// 启动补齐（`PalinkApp._hydrateSession`）与「我的」页的 `_load()` 会在同一帧各叫一次，
  /// 不去重就是两次 `GET /user/profile`——第二次换不来任何更新的东西。
  Future<void>? _profileInFlight;

  /// 拉当前用户资料（`/user/profile`）。未登录直接返回，不发请求。
  ///
  /// 已经有请求在飞时返回的是**同一个 future**：调用方照常 await 就能等到那份结果，
  /// 不必知道还有别人也在等；失败也照样各自收到，两边的降级逻辑都不必改。
  Future<void> loadProfile() {
    final pending = _profileInFlight;
    if (pending != null) return pending;
    final future = _fetchProfile().whenComplete(() => _profileInFlight = null);
    _profileInFlight = future;
    return future;
  }

  Future<void> _fetchProfile() async {
    if (!state.isLoggedIn) return;
    final user = await ref.read(userApiProvider).profile();
    state = SessionState(token: state.token, user: user);
  }

  /// 自助接口刚返回的最新资料直接盖进会话：token 不动。
  ///
  /// 比"改完再 GET 一次"少一个请求，也避免"后端已经换成功、界面还挂着旧头像"。
  void replaceUser(User user) {
    // 会话可能在这期间被清掉（401 或退出登录），此时写回去就是"有 user 没 token"的半登录态。
    if (!state.isLoggedIn) return;
    state = SessionState(token: state.token, user: user);
  }

  /// 401 或退出时清会话；本地那份 token 也要删掉，避免重启又带着失效令牌进来。
  Future<void> clear() async {
    // 先翻状态再删盘：退出的承诺是"这一台不再以我的身份点下去"，
    // 一次本地文件删除失败不该把它扣住。删不掉留给下次启动的 401 路径收。
    state = const SessionState();
    await TokenStorage.delete();
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);
