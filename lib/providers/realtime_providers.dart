import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;

import '../network/http.dart';
import '../realtime/realtime_event.dart';
import '../realtime/realtime_service.dart';
import 'app_providers.dart';
import 'chat_providers.dart';

// 实时通道的接线层：服务实例、当前会话、横幅状态，以及把它们和
// 会话控制器（chat_providers.dart）接起来的桥。事件只叫醒，数据永远走 REST。
// 桥还决定"这一条要不要叫醒用户的耳朵"（sound/message_sound.dart）。

/// 当前打开着的会话 id（ChatPage 进入写、退出清）。
///
/// 两处读它：未读 patch（在看的会话不加未读）与横幅判定（人就在眼前不弹）。
final activeConversationIdProvider = StateProvider<String?>((ref) => null);

/// 横幅要展示的一条：会话 id 与 Agent 三件（头像/名称）在桥里从会话列表解析好，
/// 渲染层（T3 的 NewMessageBanner）不再碰数据面。
class BannerItem {
  const BannerItem({
    required this.conversationId,
    required this.agentId,
    required this.avatarUrl,
    required this.avatarKey,
    required this.title,
    required this.digest,
  });

  final String conversationId;

  /// 会话对应的 Agent：点横幅后用它 `push('/chat', extra: agentId)`。
  final int agentId;

  /// 签名直链，会随每一次 REST 响应改变；横幅比会话列表多活一手（会话重取后这一份还挂在
  /// provider 上），所以 [avatarKey] 必须一起带上，否则这条头像每次弹出来都是一张新图。
  final String? avatarUrl;

  /// 与 [avatarUrl] 同一张图的对象 key：磁盘缓存的键。
  final String? avatarKey;

  final String title;
  final String digest;
}

/// 横幅状态：null = 不显示。出现条件（非 USER、不在该会话、前台）由桥算好；
/// 新事件直接替换当前项，不排队（§0 决策表）。
final bannerProvider = StateProvider<BannerItem?>((ref) => null);

/// 服务实例注入位：默认真连接；测试 override 成假服务来驱动全部消费逻辑。
final realtimeServiceProvider = Provider<RealtimeService>((ref) {
  final service = RealtimeService();
  ref.onDispose(service.stop);
  return service;
});

/// 顶层桥接。app.dart 在根上 watch 它，随应用活着；这里把服务的四条流
/// （events/connects/unauthorized + 会话 token 变化）接到消费方。
final realtimeBridgeProvider = Provider<RealtimeBridge>((ref) {
  final bridge = RealtimeBridge(ref, ref.watch(realtimeServiceProvider));
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// 事件 → 列表/chat/横幅的接线，外加"上线拉取"的触发点。
///
/// 单独一个类而不是散在 provider 回调里：测试直接喂假服务的流就能把每条分支钉住，
/// 不需要真实连接。
class RealtimeBridge {
  RealtimeBridge(this._ref, this._service) {
    _eventsSub = _service.events.listen(_onEvent);
    _connectsSub = _service.connects.listen(_onConnects);
    _unauthorizedSub = _service.unauthorized.listen(_onUnauthorized);
    // 与 http.dart 同一条生命周期：token 有就 start、没有就 stop。
    _tokenSub = _ref.listen(
      sessionProvider.select((s) => s.token),
      (previous, next) => _onToken(next),
      fireImmediately: true,
    );
  }

  final Ref _ref;
  final RealtimeService _service;

  late final StreamSubscription<RealtimeEvent> _eventsSub;
  late final StreamSubscription<int> _connectsSub;
  late final StreamSubscription<void> _unauthorizedSub;
  late final ProviderSubscription<String?> _tokenSub;

  /// 已收到的连接次数：第一次（冷启动首连）不触发对齐——首拉已经把最新数据带上了。
  int _connects = 0;

  /// 前台标记：横幅只在用户看得到的时候弹。初始 true（应用从 resumed 起步）。
  bool _foreground = true;

  /// 生命周期入口（app.dart 的 WidgetsBindingObserver 转发）。resumed 触发一次对齐；
  /// 其余档位（inactive/paused/hidden/detached）只记前台标记。
  void onLifecycle(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _resync();
    }
  }

  void _onToken(String? token) {
    if (token == null || token.isEmpty) {
      // 登出/401：横幅当场收掉——不收的话它会挂着上一条账号的摘要(≤4 秒)盖在登录页上。
      _ref.read(bannerProvider.notifier).state = null;
      unawaited(_service.stop());
      return;
    }
    // stop 幂等且同步标停：换账号重登时把旧 token 的连接收掉，再以新 token 起一条
    //（start 后的换代机制会钉死旧循环的尾巴）。
    unawaited(_service.stop());
    try {
      _service.start(token);
    } on Object {
      // 地址派生失败（Env 没配好）不把根 widget 拖下去：REST 侧同一份配置会立刻报错，
      // 配置问题的可见性不靠这条通道。真正的网络失败走服务内部的退避重连，不上抛。
    }
  }

  void _onEvent(RealtimeEvent event) {
    // 改一条已存在的消息：先于 created 判，两条各走各的取用器，互不遮蔽。
    final updated = event.messageUpdated;
    if (updated != null) {
      // 只改当前开着的那一页。人不在那个会话上时什么都不做：回来按 sinceSeq 拉增量自然会拿到。
      if (updated.conversationId == _ref.read(activeConversationIdProvider)) {
        bool applied;
        try {
          applied = _ref
              .read(chatMessagesProvider(updated.conversationId).notifier)
              .applyUpdated(updated);
        } on FormatException {
          // content 坏掉 = 后端契约被破坏：严格抛出是有意的（不许把"没改成"
          // 演成"改好了"），但这里必须接住——落进与 applied==false 同一支去重取增量，
          // 而不是让这条更新掉进没人读的 zone 错误日志。
          applied = false;
        }
        if (!applied) {
          // 这一页还没有那条消息：当"需要重取增量"办，别悄悄丢掉这次更新。
          unawaited(_appendSince(updated.conversationId));
        }
      }
      return;
    }
    final created = event.messageCreated;
    if (created == null) {
      return; // 未知 type 一律忽略（冻结契约）
    }
    // 列表那条游标有没有真的向前走：重复/更旧的 seq（重连补发）不算新消息，
    // 不该再弹一次横幅、再响一声。
    final advanced = _ref
        .read(conversationListProvider.notifier)
        .applyCreated(created);
    final active = _ref.read(activeConversationIdProvider);
    if (active == created.conversationId) {
      // 人就在这个会话里：只做增量，不弹横幅也不响（§0 决策表）。
      // 这一拉吃的是消息表自己的 seq 游标，与列表摘要那条 seq 可以不同步
      //（列表先到、消息还没补齐就是这种时刻），所以不跟着 advanced 一起挡。
      unawaited(_appendSince(created.conversationId));
      return;
    }
    if (!advanced || created.senderType == 'USER' || !_foreground) {
      return;
    }
    // 先响再弹：提示音不需要头像和名称，而新会话的第一条消息这一轮横幅正解析不出来
    //（列表里还没有它），不响就等于这件事没发生。
    unawaited(_ref.read(messageSoundProvider).play());
    final item = _bannerFor(created);
    if (item != null) {
      _ref.read(bannerProvider.notifier).state = item;
    }
  }

  void _onConnects(int count) {
    final previous = _connects;
    _connects = count;
    if (previous == 0) {
      return; // 首次连接由列表首拉/首开会话天然覆盖，不重复拉
    }
    _resync();
  }

  void _onUnauthorized(void _) {
    // 服务在 401 上已自停（不重连）；这里再 stop 一次是幂等的保险。
    // 登出走既有的会话路径（与 http.dart 的 onUnauthorized 同一个 clear()），
    // 根上的会话监听会把人送回登录页。
    unawaited(_service.stop());
    unawaited(_ref.read(sessionProvider.notifier).clear());
  }

  /// 上线对齐：列表整拉一次；正在某个会话里就再补一次增量。
  void _resync() {
    unawaited(_ref.read(conversationListProvider.notifier).refresh());
    final active = _ref.read(activeConversationIdProvider);
    if (active != null) {
      unawaited(_appendSince(active));
    }
  }

  /// 从控制器的当前状态里取本地最大 seq，向后补齐。
  Future<void> _appendSince(String conversationId) async {
    final messages = _ref.read(chatMessagesProvider(conversationId)).value;
    if (messages == null) {
      return; // 首拉还没回来：它取的就是最新快照
    }
    if (messages.isEmpty) {
      // 空会话（还没有任何消息）没有游标可给：0 是"取最近一页"的语义，不是 sinceSeq。
      // 整页重取一次，第一条消息就不会被落下。
      _ref.invalidate(chatMessagesProvider(conversationId));
      return;
    }
    try {
      await _ref
          .read(chatMessagesProvider(conversationId).notifier)
          .appendSince(messages.last.seq);
    } on Failure {
      // REST 抖动（超时/500/离线）就地吸收：下一个事件/回前台对齐就是重试（与 refresh() 同一政策）。
    }
  }

  /// 从会话列表解析横幅内容；解析不出来（列表还没有/会话不在列表里）就不弹——
  /// 没有头像和名称的横幅比不弹更糟，列表重拉后下一次事件会带上。
  BannerItem? _bannerFor(MessageCreatedEvent event) {
    final conversations = _ref.read(conversationListProvider).value;
    if (conversations == null) {
      return null;
    }
    for (final conversation in conversations) {
      if (conversation.id == event.conversationId) {
        return BannerItem(
          conversationId: conversation.id,
          agentId: conversation.agentId,
          avatarUrl: conversation.agentAvatar,
          avatarKey: conversation.agentAvatarKey,
          title: conversation.agentName ?? '',
          digest: event.digest,
        );
      }
    }
    return null;
  }

  void dispose() {
    unawaited(_eventsSub.cancel());
    unawaited(_connectsSub.cancel());
    unawaited(_unauthorizedSub.cancel());
    _tokenSub.close();
  }
}
