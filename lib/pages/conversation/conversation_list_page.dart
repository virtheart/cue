import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/metrics.dart';
import '../../l10n/app_localizations.dart';
import '../../models/conversation.dart';
import '../../network/http.dart';
import '../../providers/chat_providers.dart';
import '../../routes.dart';
import '../../utils/format.dart';
import '../../utils/labels.dart';
import '../../widgets/app_avatar.dart';

/// 首页 tab：会话列表。像 IM 那样"最近有动静"的排前面，摘要与未读都由后端算好。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SafeArea(
      // GlassScaffold 只在传了 appBar 时才加顶部内边距，这里自己让开状态栏。
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(title: AppLocalizations.of(context)!.navChats),
          Expanded(
            child: _ConversationList(
              state: ref.watch(conversationListProvider),
              // 重取整份列表；旧数据在结果回来前继续显示（控制器里原地刷新，不闪空态）。
              onRefresh: () =>
                  ref.read(conversationListProvider.notifier).refresh(),
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶部栏：只有标题。搜索与添加在通讯录页（会话列表不提供创建入口）。
///
/// 只在本页用，所以留在页面文件里。
class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Text(
        title,
        style: theme.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 列表：有数据才渲染行，加载/失败/空各给一个居中状态；下拉刷新重新取整份列表。
///
/// 后端是翻页接口，`ConversationApi.listAll()` 已按 total 取全，所以"刷新"就是重取一遍。
/// 顺序即后端给的 `lastMessageAt` 倒序，客户端不自己排。
class _ConversationList extends StatelessWidget {
  const _ConversationList({required this.state, required this.onRefresh});

  final AsyncValue<List<Conversation>> state;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final conversations = state.value;
    final List<Widget> children;
    if (conversations != null) {
      if (conversations.isEmpty) {
        children = [
          _ListStatus(
            message: l10n.conversationListEmpty,
            // 空态那行文案本身就是出路：/contacts 已就位，把它做成可点的按钮。
            action: FilledButton.tonal(
              onPressed: () => context.go(RoutePath.contacts),
              // 规则 5「触控目标不小于 44×44」：FilledButton 的默认最小尺寸是 Size(64, 40)
              // （filled_button.dart:610），高度顶到 44；宽度默认已有 64，不必动。
              style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
              child: Text(l10n.conversationListEmptyHint),
            ),
          ),
        ];
      } else {
        children = [
          for (final conversation in conversations)
            _ConversationRow(conversation: conversation),
        ];
      }
    } else if (state.hasError) {
      children = [
        _ListStatus(
          message: _reason(state.error, l10n),
          hint: l10n.retry,
          onTap: () => onRefresh(),
        ),
      ];
    } else {
      children = const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        // 空态与失败态也要能下拉：不加 AlwaysScrollable 就没法刷新。
        physics: const AlwaysScrollableScrollPhysics(),
        // 16 是最后一行与玻璃栏之间的视觉留白，另加导航栏占位：body 是从栏底下穿过去的，
        // 不垫这一条，最后一条会话永远滚到导航栏下面、点不到。
        padding: EdgeInsets.only(bottom: 16 + AppMetrics.bottomInset(context)),
        // 分割线从屏幕左缘走到右缘：会话行没有头像右侧那处留白，不必让开头像。
        separatorBuilder: (context, index) => const Divider(),
        itemCount: children.length,
        itemBuilder: (context, index) => children[index],
      ),
    );
  }

  /// 本地失败按类别取当前语言的句子；非 [Failure] 的意外异常没有可读原因，退回通用文案。
  ///
  /// 兜底那句是 conversationListLoadFailed，不是 chatLoadFailed（「消息加载失败」）：
  /// 这一页挂的是会话列表，说"消息"会把人指到对话页去。
  static String _reason(Object? error, AppLocalizations l10n) =>
      error is Failure
      ? describeFailure(error, l10n)
      : l10n.conversationListLoadFailed;
}

/// 列表里的一条提示（空态、失败态）。
///
/// 失败态给 [hint] + [onTap]：多一行可点的"重试"。空态给 [action]：
/// 一句"去通讯录"摆在那儿点不动，不如直接是个按钮。
class _ListStatus extends StatelessWidget {
  const _ListStatus({
    required this.message,
    this.hint,
    this.onTap,
    this.action,
  });

  final String message;
  final String? hint;
  final VoidCallback? onTap;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Center(
        child: Column(
          children: [
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (action != null)
              Padding(padding: const EdgeInsets.only(top: 12), child: action!),
            if (hint != null && onTap != null)
              InkWell(
                onTap: onTap,
                // 规则 5「触控目标不小于 44×44」：这行"重试"原来只有一行字高（约 28），
                // 把可点区域撑到 44×44，文字仍在原位居中，行不重排。
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  child: Center(
                    child: Text(
                      hint!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 一行会话。头像 / 名称 / 摘要 / 时间 / 未读，全部来自后端算好的字段。
class _ConversationRow extends StatelessWidget {
  const _ConversationRow({required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // 非文本类型的摘要词跟 App 语言走，所以后端给类型、这里查文案。
    final digest = switch (conversation.lastType) {
      'IMAGE' => l10n.digestImage,
      'FILE' => l10n.digestFile,
      'ORDER' => l10n.digestOrder,
      _ => conversation.lastDigest ?? '',
    };
    return InkWell(
      onTap: () => context.push(
        RoutePath.chat,
        // 只带 agentId：会话由页面自己 open（后端幂等），头像也统一从会话字段取。
        extra: conversation.agentId,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            AppAvatar(
              url: conversation.agentAvatar,
              cacheKey: conversation.agentAvatarKey,
              size: 52,
              square: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    conversation.agentName ?? '',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    digest,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatRelativeTime(conversation.lastMessageAt, l10n),
                  style: theme.textTheme.labelSmall,
                ),
                if (conversation.unread > 0) ...[
                  const SizedBox(height: 6),
                  _UnreadBadge(count: conversation.unread),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 未读角标。超过 99 收敛成 99+，不给一个五位数把行挤宽。
class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
