import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/metrics.dart';
import '../../l10n/app_localizations.dart';
import '../../models/usage_stats.dart';
import '../../network/http.dart';
import '../../providers/usage_providers.dart';
import '../../routes.dart';
import '../../utils/format.dart';
import '../../utils/labels.dart';
import '../../widgets/app_avatar.dart';

/// Token 用量 tab：范围切换 + 总量卡 + 调用/缓存两张小卡 + 按 Agent 拆分的行。
///
/// 数字的口径只有一份：`formatTokens`（10 万起 K/M/B/T、一位小数），
/// 页面不自己拼量级；比例条也从同一份原始值算比例。
class TokensStatsPage extends ConsumerWidget {
  const TokensStatsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final range = ref.watch(usageRangeProvider);
    return SafeArea(
      // GlassScaffold 只在传了 appBar 时才加顶部内边距，这里自己让开状态栏。
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              l10n.pageTokens,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          _RangePills(
            selected: range,
            // 切档只改选中值：数据 provider 以范围为 key，界面自然换到新的一份。
            onSelected: (next) =>
                ref.read(usageRangeProvider.notifier).state = next,
          ),
          Expanded(
            child: _StatsBody(
              // 换 range 就是换一个 provider 实例：旧档的结果不会闪在新档上。
              state: ref.watch(usageStatsProvider(range)),
              // 重取当前档；旧数据在结果回来前继续显示（不把它换成一屏转圈）。
              onRefresh: () => ref.refresh(usageStatsProvider(range).future),
            ),
          ),
        ],
      ),
    );
  }
}

/// 今日 / 近 7 天 / 全部三个胶囊。选中 = primarySoft 面 + primarySoftText 字
/// （品牌绿不大面积铺的契约）；未选中素面。
class _RangePills extends StatelessWidget {
  const _RangePills({required this.selected, required this.onSelected});

  final UsageRange selected;
  final ValueChanged<UsageRange> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          for (final range in UsageRange.values) ...[
            if (range != UsageRange.values.first) const SizedBox(width: 8),
            _RangePill(
              range: range,
              selected: range == selected,
              onTap: () => onSelected(range),
            ),
          ],
        ],
      ),
    );
  }
}

/// 一颗胶囊。只在本页用，所以留在页面文件里。
class _RangePill extends StatelessWidget {
  const _RangePill({
    required this.range,
    required this.selected,
    required this.onTap,
  });

  final UsageRange range;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      // 读屏要知道哪一颗是当前生效的档。
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          // 规则 5「触控目标不小于 44×44」：胶囊不少是两个字，撑到 44 高再给横向内边距。
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            // 选中面/字吃 theme.dart 里 primarySoft / primarySoftText 那一对
            // （colorScheme 里的 primaryContainer / onPrimaryContainer）。
            color: selected ? colors.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? Colors.transparent : colors.outlineVariant,
            ),
          ),
          child: Text(
            range.label(l10n),
            style: theme.textTheme.labelLarge?.copyWith(
              color: selected
                  ? colors.onPrimaryContainer
                  : colors.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// 范围在界面上的名字。句子都在 arb 里，本层不写中文。
extension on UsageRange {
  String label(AppLocalizations l10n) => switch (this) {
    UsageRange.today => l10n.tokensRangeToday,
    UsageRange.sevenDays => l10n.tokensRange7d,
    UsageRange.all => l10n.tokensRangeAll,
  };
}

/// 数据区：有数据才摆卡片与行，加载/失败/空各给一个居中状态；下拉刷新重取当前档。
/// 三态的形状照 `conversation_list_page.dart` / `contacts_page.dart` 的列表实现。
class _StatsBody extends StatelessWidget {
  const _StatsBody({required this.state, required this.onRefresh});

  final AsyncValue<UsageStats> state;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final stats = state.value;
    final List<Widget> children;
    if (stats != null) {
      // 一份零记录（没有量、没有调用、没有 Agent 行）：摆一屏 0 不如直接说"还没有消耗记录"。
      children = stats.total == 0 && stats.calls == 0 && stats.agents.isEmpty
          ? [_ListStatus(message: l10n.tokensEmpty, hint: l10n.tokensEmptyHint)]
          : _cards(l10n, stats);
    } else if (state.hasError) {
      children = [
        _ListStatus(
          message: _reason(state.error, l10n),
          retryLabel: l10n.retry,
          onRetry: () => onRefresh(),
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
      child: ListView(
        // 空态与失败态也要能下拉：不加 AlwaysScrollable 就没法刷新。
        physics: const AlwaysScrollableScrollPhysics(),
        // 16 是内容与玻璃栏之间的视觉留白，另加导航栏占位——body 是从栏底下穿过去的。
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          16 + AppMetrics.bottomInset(context),
        ),
        children: children,
      ),
    );
  }

  /// 总量卡 + 两张小卡 + 按 Agent 拆分的行（行在一张卡里，行间走 theme 那条细线）。
  /// 比例条的分母都是"本轮最大值"，最大的那个 Agent 自然满格。
  List<Widget> _cards(AppLocalizations l10n, UsageStats stats) {
    final maxTotal = stats.agents.fold(
      0,
      (max, agent) => agent.total > max ? agent.total : max,
    );
    return [
      _TotalCard(stats: stats),
      const SizedBox(height: 12),
      // 两张卡等高：IntrinsicHeight 让 stretch 有高度可依（ListView 里 Row 本身是无限高）。
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _MiniCard(
                label: l10n.tokensCalls,
                value: formatTokens(stats.calls),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MiniCard(
                label: l10n.tokensCached,
                value: formatTokens(stats.cached),
              ),
            ),
          ],
        ),
      ),
      if (stats.agents.isNotEmpty) ...[
        const SizedBox(height: 20),
        _Card(
          child: Column(
            children: [
              for (var i = 0; i < stats.agents.length; i++) ...[
                if (i > 0) const Divider(),
                _AgentRow(agent: stats.agents[i], maxTotal: maxTotal),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  /// 本地失败按类别取当前语言的句子；非 [Failure] 的意外异常没有可读原因，退回通用文案。
  static String _reason(Object? error, AppLocalizations l10n) =>
      error is Failure ? describeFailure(error, l10n) : l10n.tokensLoadFailed;
}

/// 总量卡：大数字 + 一行输入/输出，卡的最下缘一条 2px 比例条切输入与输出。
class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.stats});

  final UsageStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _Card(
      // 比例条要贴到卡的圆角下缘，所以内容自己只留下侧与上侧的内边距。
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              children: [
                Text(
                  formatTokens(stats.total),
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.tokensInputOutput(
                    formatTokens(stats.input),
                    formatTokens(stats.output),
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          _ProportionBar(input: stats.input, output: stats.output),
        ],
      ),
    );
  }
}

/// 输入/输出占比条：输入 = 品牌绿（primary），输出 = info（colorScheme 里的 tertiary），
/// 零数据（两边都是 0）回落成一条中性轨道——不画一条全绿的假条。
class _ProportionBar extends StatelessWidget {
  const _ProportionBar({required this.input, required this.output});

  final int input;
  final int output;

  /// 2px 的细条，圆角就是半高。
  static const double _height = 2;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final basis = input + output;
    return ClipRRect(
      borderRadius: BorderRadius.circular(_height / 2),
      child: SizedBox(
        height: _height,
        child: basis <= 0
            ? ColoredBox(color: colors.surfaceContainerHighest)
            : Stack(
                fit: StackFit.expand,
                children: [
                  // 输出铺底、输入从左压上去：两段的长度就是原始 token 数的比例。
                  ColoredBox(color: colors.tertiary),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: (input / basis).clamp(0.0, 1.0),
                      heightFactor: 1,
                      child: ColoredBox(color: colors.primary),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// 一张小卡：上面一行标签，下面一个人话数字（调用次数 / 缓存命中）。
class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一行 Agent 用量：头像 + 名称 + 名称下的比例条（以最大值为满格）+ 右对齐总量。
/// 点一行即开该 Agent 的会话（只带 agentId，会话由对话页自己 open）。
class _AgentRow extends StatelessWidget {
  const _AgentRow({required this.agent, required this.maxTotal});

  final UsageAgentStat agent;

  /// 本轮所有 Agent 里的最大 total：比例条的分母。
  final int maxTotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => context.push(RoutePath.chat, extra: agent.agentId),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            AppAvatar(
              url: agent.avatar,
              cacheKey: agent.avatarKey,
              size: 44,
              square: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    // 破折号口径跟 _InfoRow/formatDateTime 同一条。join 不到 Agent 时后端自己补 `—`
                    // （UsageServiceImpl.NAME_MISSING），所以真正会漏到这里的空值是 `cue_agent.name`
                    // 存了空串；null 是字段缺失那一侧，两条都不许画成一片空白。
                    (agent.name == null || agent.name!.isEmpty)
                        ? '—'
                        : agent.name!,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  _RatioBar(
                    fraction: maxTotal > 0 ? agent.total / maxTotal : 0,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatTokens(agent.total),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 名称下那条细比例条：长度 = 本行 total / 本轮最大 total；零就是空轨道。
class _RatioBar extends StatelessWidget {
  const _RatioBar({required this.fraction});

  final double fraction;

  static const double _height = 2;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(_height / 2),
      child: SizedBox(
        height: _height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: colors.surfaceContainerHighest),
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: fraction.clamp(0.0, 1.0),
                heightFactor: 1,
                child: ColoredBox(color: colors.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 卡片底：主题 card 面 + 一圈极淡的描边 + 20 圆角。列表里所有块面共用这一层。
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

/// 列表里的一条提示（空态、失败态）。
///
/// 失败态给 [retryLabel] + [onRetry]：多一行可点的"重试"；空态给 [hint]：
/// 一句小字解释"怎么才会有记录"，不是可点件。
class _ListStatus extends StatelessWidget {
  const _ListStatus({
    required this.message,
    this.hint,
    this.retryLabel,
    this.onRetry,
  });

  final String message;
  final String? hint;
  final String? retryLabel;
  final VoidCallback? onRetry;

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
              textAlign: TextAlign.center,
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  hint!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            if (retryLabel != null && onRetry != null)
              InkWell(
                onTap: onRetry,
                // 规则 5「触控目标不小于 44×44」：这行"重试"原来只有一行字高（约 28），
                // 把可点区域撑到 44×44，文字仍在原位居中，行不重排。
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  child: Center(
                    child: Text(
                      retryLabel!,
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
