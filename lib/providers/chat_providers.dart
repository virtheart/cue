import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import 'app_providers.dart';

// 会话域：首页的会话列表 + 对话页的单聊与消息。摘要、未读、顺序都由后端算好给过来。

/// 首页会话列表。摘要、未读、排序全由后端算，客户端不自己数也不自己排。
///
/// 它跟着会话 token 重建：401 清完会话后在同一进程里换账号登录，不 watch 的话首页会继续
/// 显示上个账号的会话——而 `lastDigest` 是真消息内容，看着像新数据，只有手动下拉才刷新。
/// 只 watch token 一个字段：`loadProfile()` 改写 user 时 token 不变，那不该重取整份列表。
final conversationListProvider = FutureProvider<List<Conversation>>((ref) {
  ref.watch(sessionProvider.select((s) => s.token));
  return ref.watch(conversationApiProvider).listAll();
});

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

/// 会话最近一页消息。发送成功后由页面 invalidate 重取——
/// 不自己往列表里插，是为了让"后端分配的 seq"成为唯一顺序来源，客户端猜的顺序早晚和库里不一致。
final chatMessagesProvider = FutureProvider.family
    .autoDispose<List<Message>, String>(
      (ref, conversationId) => ref
          .watch(conversationApiProvider)
          .messages(conversationId, limit: _pageSize),
    );

/// 一屏取多少条：后端单页上限是 100，取 50 条够铺满两屏又不至于一次拉太多图片解码。
const int _pageSize = 50;
