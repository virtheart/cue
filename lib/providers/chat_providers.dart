import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../realtime/realtime_event.dart';
import 'app_providers.dart';
import 'realtime_providers.dart';

// 会话域：首页的会话列表 + 对话页的单聊与消息。摘要、未读、顺序都由后端算好给过来。
// 实时事件（realtime_providers.dart 的桥）只对下面两个控制器做叫醒与乐观 patch，
// 数据面（分页、seq 谁来定）仍全在这两个控制器里。

/// 首页会话列表。摘要、未读、排序全由后端算，客户端不自己数也不自己排。
///
/// 它跟着会话 token 重建：401 清完会话后在同一进程里换账号登录，不 watch 的话首页会继续
/// 显示上个账号的会话——而 `lastDigest` 是真消息内容，看着像新数据，只有手动下拉才刷新。
/// 只 watch token 一个字段：`loadProfile()` 改写 user 时 token 不变，那不该重取整份列表。
class ConversationListController extends AsyncNotifier<List<Conversation>> {
  @override
  Future<List<Conversation>> build() {
    ref.watch(sessionProvider.select((s) => s.token));
    return ref.watch(conversationApiProvider).listAll();
  }

  /// 重取整份列表：下拉刷新、重连成功、回前台对齐都走这里。
  ///
  /// 旧数据在结果回来前继续显示（刷新期间不动 state，不闪空态）；失败时已有数据
  /// 一律保留——刷新失败不该把用户看得到的列表换成一屏错误，旧的仍然可用。
  /// 还没有数据（空态下重试）才落 AsyncError，页面据此给"原因 + 重试"。
  /// 吸收异常而不是 rethrow：调用方多是 fire-and-forget（事件、生命周期回调），
  /// 重抛会在处理链外变成未捕获异常。
  Future<void> refresh() async {
    try {
      final next = await ref.read(conversationApiProvider).listAll();
      state = AsyncData(next);
    } on Object catch (error, stackTrace) {
      if (state.value == null) {
        state = AsyncError(error, stackTrace);
      }
    }
  }

  /// `message.created` 的就地更新。**乐观**：服务端刷新才是真相，这里只让列表立刻动。
  ///
  /// - 命中：补 `lastDigest/lastType/lastMessageAt/lastSeq`，按 `lastMessageAt` 序前移；
  ///   正在看的会话不动未读（已读由 chat 页的 `PUT /read` 推进），其余 `unread + 1`；
  /// - 没命中：整体重拉，不猜（新会话、或事件指向的会话已不在列表里）。
  ///
  /// 返回值是**这一条事件有没有真的推进游标**：重复 seq / 更旧 seq 返回 false，
  /// 会话不在列表里（重拉了）与正常 patch 返回 true，列表还没到手返回 false。
  /// 桥拿它决定横幅与提示音——幂等这把尺子只在这一处量，不另落第二份。
  bool applyCreated(MessageCreatedEvent event) {
    final conversations = state.value;
    if (conversations == null) {
      return false; // 列表还没到手：首拉会把最新摘要带上，没有可 patch 的底
    }
    final index = conversations.indexWhere(
      (conversation) => conversation.id == event.conversationId,
    );
    if (index < 0) {
      unawaited(refresh());
      return true;
    }
    final current = conversations[index];
    // seq 幂等守卫：重复 seq（重连补发/多端竞态）会让未读 +2；更旧的 seq 会让
    // lastSeq/digest 回退。同一把尺子（<=）一起挡掉——乐观 patch 只许向前走。
    if (event.seq <= current.lastSeq) {
      return false;
    }
    final active = ref.read(activeConversationIdProvider);
    final patched = Conversation(
      id: current.id,
      agentId: current.agentId,
      lastSeq: event.seq,
      unread: active == event.conversationId
          ? current.unread
          : current.unread + 1,
      agentName: current.agentName,
      agentAvatar: current.agentAvatar,
      // 头像是带时效的签名直链：这一份是从旧条目抄过来的，key 不一起抄的话
      // 乐观 patch 之后缓存键就跟着 URL 走，列表每次重取都当新图。
      agentAvatarKey: current.agentAvatarKey,
      lastDigest: event.digest,
      lastType: event.type,
      lastMessageAt: DateTime.fromMillisecondsSinceEpoch(event.lastMessageAt),
    );
    final rest = [
      for (final conversation in conversations)
        if (conversation.id != event.conversationId) conversation,
    ];
    // lastMessageAt 倒序落位：新事件通常是最新的、自然排到头部；乱序/补发的旧事件
    // 也按同一把尺子落位，不会把顺序弄乱。
    final at = rest.indexWhere(
      (conversation) =>
          conversation.lastMessageAt == null ||
          !conversation.lastMessageAt!.isAfter(patched.lastMessageAt!),
    );
    state = AsyncData([...rest]..insert(at < 0 ? rest.length : at, patched));
    return true;
  }
}

final conversationListProvider =
    AsyncNotifierProvider<ConversationListController, List<Conversation>>(
      ConversationListController.new,
    );

/// 进对话页时打开（后端幂等，重复进不会建出第二条会话）。
///
/// family 参数用 `agentId` 而不是 `Agent` 对象：模型没实现 `==`，
/// 传对象会让每次重建都被当成新参数，从而白白重发一次请求。
///
/// 这两个 provider 都要 autoDispose：不退的话离开会话再进来会直接吃缓存，
/// 期间 Agent 写进库的消息就再也看不到（真机上验过一次：卡片落库了但页面还是旧的）。
final conversationOfAgentProvider = FutureProvider.family
    .autoDispose<Conversation, int>(
      (ref, agentId) => ref.watch(conversationApiProvider).open(agentId),
    );

/// 会话最近一页消息 + 事件叫醒后的 `sinceSeq` 增量。
///
/// 发送成功后由页面 invalidate 重取——不自己往列表里插，是为了让"后端分配的 seq"
/// 成为唯一顺序来源，客户端猜的顺序早晚和库里不一致。
class ChatMessagesController extends AsyncNotifier<List<Message>> {
  ChatMessagesController(this.conversationId);

  final String conversationId;

  @override
  Future<List<Message>> build() => ref
      .watch(conversationApiProvider)
      .messages(conversationId, limit: _pageSize);

  /// `GET /conversation/{id}/messages?sinceSeq=` 的增量补齐，按 seq 去重后追加。
  ///
  /// 事件与兜底轮询可能同时把同一条叫醒两次，去重放这儿；合并后按 seq 升序，
  /// 顺序永远只有"后端分配的 seq"一个来源。
  Future<void> appendSince(int sinceSeq) async {
    if (sinceSeq <= 0) {
      return; // 0 是"取最近一页"的语义，不是游标；本地还没数出最大 seq 时不许发
    }
    if (state.value == null) {
      return; // 首拉还没回来：它取的就是最新快照，不需要再补
    }
    final more = await ref
        .read(conversationApiProvider)
        .messages(conversationId, sinceSeq: sinceSeq, limit: _pageSize);
    if (!ref.mounted || more.isEmpty) {
      return; // 页面已退：迟到结果不落，省得往已销毁的 provider 写 state
    }
    final latest = state.value;
    if (latest == null) {
      return;
    }
    final known = latest.map((message) => message.seq).toSet();
    final merged = [
      ...latest,
      for (final message in more)
        if (known.add(message.seq)) message,
    ]..sort((a, b) => a.seq.compareTo(b.seq));
    state = AsyncData(merged);
  }

  /// 就地替换一条已存在的消息（授权卡点完之后）。
  ///
  /// 返回 false 表示这一页里没有那条消息——那说明用户还没翻到它，
  /// 交给调用方去重取比悄悄丢掉这次更新诚实。
  /// 整份 content 覆盖、不改 seq、不重取整页：事件带回来的就是那条消息的新真相
  ///（后端那边也刻意没动会话行的游标与摘要，Task 7）。
  bool applyUpdated(MessageUpdatedEvent event) {
    final current = state.value;
    if (current == null) {
      return false; // 首拉还没到手：它取的就是最新快照，改与不改都会对上
    }
    final at = current.indexWhere((message) => message.id == event.messageId);
    if (at < 0) {
      return false;
    }
    // 解不开的新 content 在这里抛：这一页原样保留，桥接住后与"这条不在页上"
    // 同一支去重取增量，不许把"没改成"写成"改好了"。
    final patched = Message.replaceAuthContent(
      current[at],
      type: event.type,
      content: event.content,
    );
    state = AsyncData([...current]..[at] = patched);
    return true;
  }
}

final chatMessagesProvider = AsyncNotifierProvider.family
    .autoDispose<ChatMessagesController, List<Message>, String>(
      ChatMessagesController.new,
    );

/// 一屏取多少条：后端单页上限是 100，取 50 条够铺满两屏又不至于一次拉太多图片解码。
const int _pageSize = 50;
