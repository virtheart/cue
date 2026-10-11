import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/agent.dart';
import '../../network/http.dart';
import '../../providers/agent_providers.dart';
import '../../utils/labels.dart';
import '../../widgets/app_avatar.dart';

/// Agent 详情：只读展示性别 / 年纪 / 喜好 / 人格描述，外加顶部的身份区。
///
/// 只读是刻意的（spec §0 决定 2）：这四个值唯一的写入路径是"Agent 提议 → 用户确认"
/// 那张授权卡，这一页给一个表单就等于给授权卡开旁路。
///
/// 渲染口径（addenda §2）：三个标量行按字段恒在，"没有"的值显示 `—`——
/// 性别 UNKNOWN 与缺键不是"未知性别"，年纪 null 不是 0（0 恰恰是一个真值），
/// 喜好空白与缺键都是空列表。人格描述不同：空白/缺失时整块不出现，留一个空标题比不留更难看。
class AgentDetailPage extends ConsumerWidget {
  const AgentDetailPage({super.key, required this.agentId});

  final int agentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      // 这一页在 shell 之外被 push（同设置页）：body 不从玻璃导航栏底下穿过，
      // 所以底部留白不叠 AppMetrics.bottomInset——那个量是给 tab 页的。
      appBar: AppBar(title: Text(l10n.agentDetailTitle)),
      body: switch (ref.watch(agentDetailProvider(agentId))) {
        AsyncData(:final value) => _AgentProfile(agent: value),
        AsyncError(:final error) => _LoadFailed(agentId: agentId, error: error),
        _ => const Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      },
    );
  }
}

/// 档案正文：身份块 → 设定块 → （有则出现的）人格块。块与块的层级靠卡面、描边与间距。
class _AgentProfile extends StatelessWidget {
  const _AgentProfile({required this.agent});

  final Agent agent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final persona = agent.persona?.trim() ?? '';
    final likes = _likesOf(agent.likes);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _IdentityCard(agent: agent),
        const SizedBox(height: 12),
        _Card(
          child: Column(
            children: [
              _SpecRow(
                label: l10n.agentDetailGender,
                // 译名只在这里做一次：MALE/FEMALE 之外（UNKNOWN 与缺键）都是"没设定"。
                value: switch (agent.gender) {
                  'MALE' => l10n.agentDetailGenderMale,
                  'FEMALE' => l10n.agentDetailGenderFemale,
                  _ => null,
                },
              ),
              const Divider(),
              _SpecRow(
                label: l10n.agentDetailAge,
                // null 才是没设定；0 会走到这一支，渲染成 "0 岁"。
                value: agent.age == null
                    ? null
                    : l10n.agentDetailAgeSuffix(agent.age!),
              ),
              const Divider(),
              if (likes.isEmpty)
                _SpecRow(label: l10n.agentDetailLikes, value: null)
              else
                _LikeTagsRow(label: l10n.agentDetailLikes, likes: likes),
            ],
          ),
        ),
        // 空白与缺失整块不出现：这一块的有无就是"设定过没有"本身。
        if (persona.isNotEmpty) ...[
          const SizedBox(height: 12),
          _PersonaCard(label: l10n.agentDetailPersona, persona: persona),
        ],
      ],
    );
  }

  /// 逗号分隔 → 逐项 trim、丢空——与后端 `PersonaPrompt.likesOf` 同一口径：
  /// 库里存的是一串，切成条这件事只做一次、两处一样，端上不重猜切法。
  static List<String> _likesOf(String? likes) => [
    for (final item in (likes ?? '').split(','))
      if (item.trim().isNotEmpty) item.trim(),
  ];
}

/// 顶部身份区：头像 + 名字 + 状态徽章。与"我的"页的英雄区同族，但没有那颗相机角标——
/// 这一页连"点头像"这件事都不做，读到底。
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.agent});

  final Agent agent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // 96 沿用"我的"页英雄头像；空列表就是后端没给头像，AppAvatar 自己回落成色块。
    final avatar = agent.avatars.isNotEmpty ? agent.avatars.first : null;
    final avatarKey = agent.avatarKeys.isNotEmpty
        ? agent.avatarKeys.first
        : null;
    return _Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          children: [
            AppAvatar(url: avatar, cacheKey: avatarKey, size: 96),
            const SizedBox(height: 12),
            Text(
              // 名字空串与缺省同判：档案页的标题位不能是一片空白。
              agent.name.isEmpty ? '—' : agent.name,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            _StatusBadge(
              label: switch (agent.status) {
                'RUNNING' => l10n.agentDetailStatusRunning,
                'CREATED' => l10n.agentDetailStatusCreated,
                'SUSPENDED' => l10n.agentDetailStatusSuspended,
                'BANNED' => l10n.agentDetailStatusBanned,
                // 枚举之外的值（后端加态而端上没跟上）宁可说"不知道"，不照抄内部码。
                _ => '—',
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 状态徽章：主题里"浅底绿字的状态/徽章面"那一对 token（primaryContainer 系），
/// 胶囊形状与 Tokens 页的档位胶囊同一个 22 圆角。只做标识，不是可点件。
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 设定块的一行：小标签在上、值在下——按字段渲染但值用正文以上一档的字重，
/// 平铺的"label: value"没有这个层级。没有值时统一画 `—`。
class _SpecRow extends StatelessWidget {
  const _SpecRow({required this.label, required this.value});

  final String label;

  /// null = 没有；由这一行自己折成 `—`，调用方不各自造。
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value ?? '—',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// 喜好行：一项一颗胶囊标签。描边胶囊沿用 Tokens 页未选中档位胶囊的形状。
class _LikeTagsRow extends StatelessWidget {
  const _LikeTagsRow({required this.label, required this.likes});

  final String label;
  final List<String> likes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final like in likes)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Text(
                    like,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 人格块：一段话。标题是块级小标签，正文用正常行高的 bodyMedium——它是这四个字段里
/// 唯一"读"的段落，值位与其它三行同宽同边距，只靠字号分主次。
class _PersonaCard extends StatelessWidget {
  const _PersonaCard({required this.label, required this.persona});

  final String label;
  final String persona;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              persona,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// 卡片底：与 Tokens 页、"我的"页同一层块面（card 面 + outlineVariant 描边 + 20 圆角）。
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// 取数失败的面。404 与连接失败是两件事，句子也必须是两句（addenda §1）：
/// 不存在 / 已删除 / 属于别人在后端一律收成 404，那是"这一页没有这条档案"，
/// 把它说成"网络不佳请重试"是三类不同的事被揉成一句假话。这一支也不给重试按钮——
/// 404 是终态，`agentDetailProvider` 那一族为此显式关掉了 riverpod 的默认重试
/// （不关就是 11 次请求，且每次重试把这个 provider invalidateSelf 打回 loading，
/// 这句话会和转圈交替闪半分钟）。
class _LoadFailed extends ConsumerWidget {
  const _LoadFailed({required this.agentId, required this.error});

  final int agentId;
  final Object? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final failure = error is Failure ? error as Failure : null;
    final notFound = failure != null && failure.code == 404;
    // 404 用自己的说法，且不吃后端 msg（那句是给接口调用方看的，未必对得上
    // "已删除/属于别人"的真实原因）；其余失败走 describeFailure 那条既有通道，
    // 非 Failure 的意外异常没有可读原因，退回通用文案。
    final message = notFound
        ? l10n.agentDetailNotFound
        : failure != null
        ? describeFailure(failure, l10n)
        : l10n.agentDetailLoadFailed;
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
              textAlign: TextAlign.center,
            ),
            if (!notFound)
              InkWell(
                onTap: () => ref.invalidate(agentDetailProvider(agentId)),
                // 可点区撑到 44×44（Tokens 页 _ListStatus 那条底线），文字原位居中。
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  child: Center(
                    child: Text(
                      l10n.retry,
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
