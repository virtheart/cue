import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateController;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../l10n/app_localizations.dart';
import '../../models/conversation.dart';
import '../../models/message.dart';
import '../../network/http.dart';
import '../../providers/app_providers.dart';
import '../../providers/chat_providers.dart';
import '../../providers/realtime_providers.dart';
import '../../utils/labels.dart';
import '../../widgets/app_avatar.dart';
import '../../widgets/message_bubble.dart';

/// 取最近一页的条数，与 `chat_providers` 里的页宽一致：满页才可能还有更早的历史。
const int _pageFull = 50;

/// 智能体会话页。顶部：返回 / 会话对象 / 更多；中间：消息流；底部：输入框。
///
/// 只收 [agentId]：会话由页面自己 open（后端幂等），名称与头像一律取后端算好的会话字段，
/// 列表那侧不必把整个 `Agent` 递过来。
class ChatPage extends ConsumerWidget {
  const ChatPage({super.key, required this.agentId});

  final int agentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final opened = ref.watch(conversationOfAgentProvider(agentId));

    return Scaffold(
      // 消息流里有网络图片，滚动时会被反复重建；RepaintBoundary 让重绘止于这一层。
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ChatHeader(conversation: opened.value),
            Expanded(
              // 先拿到会话（后端幂等），再取消息：三态都在这里分派，不另开一层组件。
              child: switch (opened) {
                AsyncValue(:final error?) => _ChatStatus(
                  message: error is Failure
                      ? describeFailure(error, l10n)
                      : l10n.chatLoadFailed,
                  hint: l10n.retry,
                  onTap: () =>
                      ref.invalidate(conversationOfAgentProvider(agentId)),
                ),
                AsyncValue(:final value?) => _Messages(conversation: value),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶部栏：返回 / 会话对象的头像与名称 / 更多。
///
/// 会话还没 open 出来（加载中或失败）时两个按钮照常摆着：名称与头像是后端给的，不自己编。
class _ChatHeader extends StatelessWidget {
  const _ChatHeader({this.conversation});

  final Conversation? conversation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final opened = conversation;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GlassIconButton(
            icon: const Icon(Icons.arrow_back_ios_new),
            semanticLabel: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: opened == null
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      // 一行会话就是和一个 Agent 的一对一，单个头像直接交 AppAvatar。
                      AppAvatar(
                        url: opened.agentAvatar,
                        cacheKey: opened.agentAvatarKey,
                        size: 28,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        opened.agentName ?? '',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
          ),
          GlassIconButton(
            icon: const Icon(Icons.more_horiz),
            semanticLabel: l10n.chatMore,
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

class _Messages extends ConsumerStatefulWidget {
  const _Messages({required this.conversation});

  final Conversation conversation;

  @override
  ConsumerState<_Messages> createState() => _MessagesState();
}

class _MessagesState extends ConsumerState<_Messages> {
  /// 向前翻出来的更早消息，按 seq 升序，接在当前一页前面。
  List<Message> _older = const [];

  bool _loadingOlder = false;

  /// 已经上报给后端的游标，避免每次重建都 PUT 一次。
  int _reportedSeq = 0;

  /// 最近一帧里看到的最大 seq：兜底轮询的 `sinceSeq` 游标。
  int _lastSeenSeq = 0;

  /// 等 Agent 回复期间的状态，`_waitingSinceSeq > 0` 即"在等"。
  /// 结束的主路径是事件：桥收到本会话的 `message.created` 就拉增量，消息落进
  /// `_room` 后看到更大的 AGENT seq 就收工。定时器只是兜底（见 [_fallbackCatchUp]）。
  Timer? _replyFallback;
  int _waitingSinceSeq = 0;
  DateTime? _waitingSince;

  /// 本会话在全局"当前会话"里的那份写值。存控制器本体而不是在 dispose 里
  /// `ref.read`：widget 卸载时 ref 已不可用（Riverpod 3 会直接抛）。
  late final StateController<String?> _activeConversation;

  @override
  void initState() {
    super.initState();
    _activeConversation = ref.read(activeConversationIdProvider.notifier);
    // initState 还在建树阶段，直接写 provider 会被 Riverpod 拒绝；推迟到本帧的
    // 同步段之后（微任务），那时 setState 通知是安全的。没写成（页面先被弹掉）
    // 就等于没有可清的，dispose 那边也不会误清。
    final conversationId = widget.conversation.id;
    scheduleMicrotask(() {
      if (mounted) {
        _activeConversation.state = conversationId;
      }
    });
  }

  @override
  void dispose() {
    _replyFallback?.cancel();
    // 与 initState 同理：dispose 也在拆树阶段，写要推迟。两个守卫——provider 已被
    // 销毁（应用退出/测试收尾）时没有可清的东西；值已不是本会话（转场里新一页
    // 接管了）时不许把它清掉。
    final conversationId = widget.conversation.id;
    scheduleMicrotask(() {
      if (_activeConversation.mounted &&
          _activeConversation.state == conversationId) {
        _activeConversation.state = null;
      }
    });
    super.dispose();
  }

  /// 发出消息后开始等回复。
  ///
  /// 事件是主路径（正常时序下等待由事件结束，定时器一次都不响）；15 秒兜底轮询
  /// 只在 WS 断线时才有活干。90 秒没等到就停，避免模型出错时留下一个永动的定时器。
  void waitForReplyAfter(int sentSeq) {
    _waitingSinceSeq = sentSeq;
    _waitingSince = DateTime.now();
    _replyFallback?.cancel();
    _replyFallback = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _fallbackCatchUp(),
    );
  }

  /// 等待结束的唯一出口：事件驱动（[ `_room` ] 看到回复）与兜底超时都走它。
  void _stopWaiting() {
    _replyFallback?.cancel();
    _replyFallback = null;
    _waitingSinceSeq = 0;
  }

  /// 兜底不是主路径：WS 正常时事件已经结束等待、这个定时器早被取消；
  /// 它只在断线时止损——按本地最大 seq 补一次增量。
  Future<void> _fallbackCatchUp() async {
    if (!mounted) {
      return;
    }
    if (DateTime.now().difference(_waitingSince!) >
        const Duration(seconds: 90)) {
      _stopWaiting();
      return;
    }
    try {
      await ref
          .read(chatMessagesProvider(widget.conversation.id).notifier)
          .appendSince(_lastSeenSeq);
    } on Failure {
      // 兜底失败不打扰用户：下一跳还会再来，或由下一次事件/回前台对齐兜住。
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final recent = ref.watch(chatMessagesProvider(widget.conversation.id));

    return switch (recent) {
      AsyncValue(:final error?) => _ChatStatus(
        message: error is Failure
            ? describeFailure(error, l10n)
            : l10n.chatLoadFailed,
        hint: l10n.retry,
        onTap: () =>
            ref.invalidate(chatMessagesProvider(widget.conversation.id)),
      ),
      AsyncValue(:final value?) => _room(value),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _room(List<Message> recent) {
    // 自己那一侧的头像就取会话里那份资料：换头像后 replaceUser 就地改了它，
    // 不必为每条气泡再开一条取图路径；select 让别的会话字段变化时不重画消息流。
    final myAvatar = ref.watch(sessionProvider.select((s) => s.user?.avatar));
    // 地址与 key 一起取：只有地址的话这条缓存键会跟着签名直链每次变，头像每次都重下。
    final myAvatarKey = ref.watch(
      sessionProvider.select((s) => s.user?.avatarKey),
    );
    // 名称与头像同一条口径：气泡上方那行取的是会话里我的那份资料，不是再开一条取数路径。
    final myName = ref.watch(
      sessionProvider.select((s) {
        final user = s.user;
        return user == null ? null : displayName(user);
      }),
    );
    final messages = <Message>[..._older, ...recent];
    if (messages.isNotEmpty) {
      _lastSeenSeq = messages.last.seq;
      _markReadUpTo(messages.last.seq);
    }
    // 等待回复的结束条件：出现比发出 seq 更大的 AGENT 消息。事件（appendSince）
    // 与兜底轮询落进来的消息都从这里经过，所以这里是唯一的收工点。
    if (_waitingSinceSeq > 0 &&
        messages.any(
          (m) => m.senderType == 'AGENT' && m.seq > _waitingSinceSeq,
        )) {
      _stopWaiting();
    }
    return Column(
      children: [
        if (recent.length >= _pageFull || _older.isNotEmpty)
          _OlderButton(loading: _loadingOlder, onTap: () => _loadOlder(recent)),
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Text(
                    AppLocalizations.of(context)!.chatEmpty,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                )
              : ListView.builder(
                  // 倒序渲染：最新消息贴在底部，条数不足一屏时也不会飘到顶上。
                  reverse: true,
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[messages.length - 1 - index];
                    // 两侧都画头像：对方取会话里的 agent 头像，自己取会话里我的那份。
                    // 地址与缓存键成对走同一个 select，两侧不许一个带 key 一个不带。
                    final mine = message.fromMe;
                    return MessageBubble(
                      message: message,
                      avatar: mine ? myAvatar : widget.conversation.agentAvatar,
                      avatarKey: mine
                          ? myAvatarKey
                          : widget.conversation.agentAvatarKey,
                      senderName: mine ? myName : widget.conversation.agentName,
                    );
                  },
                ),
        ),
        _InputBar(
          conversationId: widget.conversation.id,
          onSent: (seq) {
            ref.invalidate(chatMessagesProvider(widget.conversation.id));
            waitForReplyAfter(seq);
          },
        ),
      ],
    );
  }

  /// 已读只上报"看到过的最大 seq"，且同一个值不重复发：后端用 $max 更新，多打一次也只是浪费一个请求。
  void _markReadUpTo(int seq) {
    if (seq <= _reportedSeq) {
      return;
    }
    _reportedSeq = seq;
    ref
        .read(conversationApiProvider)
        .markRead(widget.conversation.id, seq)
        // 角标数是这份列表算出来的：已读落了库就重取，否则回首页看到的还是进会话前的旧数。
        .then((_) => ref.invalidate(conversationListProvider))
        .catchError((_) {
          // 已读上报失败不该打扰用户：下次进这个会话会再报一次
          _reportedSeq = 0;
        });
  }

  Future<void> _loadOlder(List<Message> recent) async {
    final anchor = (_older.isNotEmpty ? _older.first : recent.first).seq;
    setState(() => _loadingOlder = true);
    try {
      final more = await ref
          .read(conversationApiProvider)
          .messages(
            widget.conversation.id,
            beforeSeq: anchor,
            limit: _pageFull,
          );
      setState(() => _older = [...more, ..._older]);
    } on Failure {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatLoadFailed),
            ),
          );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingOlder = false);
      }
    }
  }
}

class _OlderButton extends StatelessWidget {
  const _OlderButton({required this.loading, required this.onTap});

  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return TextButton(
      onPressed: loading ? null : onTap,
      child: loading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(l10n.chatLoadOlder),
    );
  }
}

class _ChatStatus extends StatelessWidget {
  const _ChatStatus({
    required this.message,
    required this.hint,
    required this.onTap,
  });

  final String message;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                hint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底部输入条：玻璃输入框，左加号（选内容类型）、右发送。
class _InputBar extends ConsumerStatefulWidget {
  const _InputBar({required this.conversationId, required this.onSent});

  final String conversationId;
  final ValueChanged<int> onSent;

  @override
  ConsumerState<_InputBar> createState() => _InputBarState();
}

class _InputBarState extends ConsumerState<_InputBar> {
  final TextEditingController _text = TextEditingController();

  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: GlassTextField(
        controller: _text,
        placeholder: l10n.chatInputHint,
        suffixIcon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Semantics(label: l10n.chatSend, child: const Icon(Icons.send)),
        onSuffixTap: _busy ? null : _sendText,
        onSubmitted: (_) => _sendText(),
        textInputAction: TextInputAction.send,
        shape: const LiquidRoundedRectangle(borderRadius: 28),
        minHeight: 56,
      ),
    );
  }

  Future<void> _sendText() async {
    final content = _text.text.trim();
    if (content.isEmpty || _busy) {
      return;
    }
    _text.clear();
    await _submit(content);
  }

  /// 用户侧只发文本：图片、文件、卡片这些富类型目前是 Agent 的产出，不是用户的输入。
  Future<void> _submit(String content) async {
    setState(() => _busy = true);
    try {
      final sent = await ref
          .read(conversationApiProvider)
          .send(widget.conversationId, content: content);
      widget.onSent(sent.seq);
    } on Failure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${AppLocalizations.of(context)!.chatSendFailed}：${describeFailure(failure, AppLocalizations.of(context)!)}',
              ),
            ),
          );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }
}
