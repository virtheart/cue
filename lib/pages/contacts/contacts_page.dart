import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../config/metrics.dart';
import '../../l10n/app_localizations.dart';
import '../../models/agent.dart';
import '../../network/http.dart';
import '../../providers/agent_providers.dart';
import '../../routes.dart';
import '../../utils/format.dart';
import '../../utils/labels.dart';
import '../../widgets/app_avatar.dart';

/// 通讯录：一行头部（搜索 / Agent·好友双 tab / 添加）+ 下面的内容。
///
/// Agent 是"我名下全部智能体"（含从没聊过的），点一行即开会话；
/// 好友是真人对真人，本轮只有空态——那套关系与会话还没立项（spec 的 D2）。
class ContactsPage extends ConsumerStatefulWidget {
  const ContactsPage({super.key});

  @override
  ConsumerState<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends ConsumerState<ContactsPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      // GlassScaffold 只在传了 appBar 时才加顶部内边距，这里自己让开状态栏。
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              l10n.navContacts,
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          // 一行三件：搜索在左、tab 居中、添加在右。tab 条被 Expanded 夹在中间，
          // 只占两个按钮剩下的那段宽度，不再拉满整行。
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                // 搜索：先占位，点击不做任何事。
                GlassIconButton(
                  icon: const Icon(Icons.search),
                  onPressed: () {},
                  semanticLabel: l10n.agentSearch,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36),
                    child: GlassTabBar.inline(
                      selectedIndex: _tab,
                      onTabSelected: (index) => setState(() => _tab = index),
                      // 规则 5「触控目标不小于 44×44」：库的 inline 默认是 barHeight: 40
                      // （glass_tab_bar.dart:333），矮了 4pt，这里顶到 44。
                      barHeight: 44,
                      tabs: [
                        GlassTab(label: l10n.contactsTabAgents),
                        GlassTab(label: l10n.contactsTabFriends),
                      ],
                    ),
                  ),
                ),
                _AddMenu(agentsTab: _tab == 0),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              0 => const _AgentContacts(),
              _ => const _FriendsEmpty(),
            },
          ),
        ],
      ),
    );
  }
}

/// 加号按钮与它的菜单。两个 tab 都有这颗按钮，但菜单内容按 tab 分：
/// Agent 那侧是三个创建入口，好友那侧只有"添加好友"——把"新建智能体"摆在好友 tab
/// 的加号里是个错入口，点了把人带去看列表都回不来的地方。
class _AddMenu extends StatelessWidget {
  const _AddMenu({required this.agentsTab});

  final bool agentsTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    // 菜单从按钮本身以 iOS 风格的液态弹簧形变展开，按钮保持启用态的深色图标。
    return GlassMenu(
      menuAlignment: GlassMenuAlignment.topRight,
      autoAdjustToScreen: true,
      menuWidth: 248,
      menuBorderRadius: 28,
      itemBorderRadius: 18,
      menuPadding: const EdgeInsets.all(12),
      selectionColor: theme.colorScheme.primary.withValues(alpha: 0.12),
      enableContinuousSwipe: true,
      triggerBuilder: (context, toggleMenu) => GlassIconButton(
        icon: const Icon(Icons.add),
        onPressed: toggleMenu,
        semanticLabel: agentsTab ? l10n.agentCreate : l10n.contactsAddFriend,
      ),
      items: [
        if (agentsTab)
          for (final action in _CreateAction.values)
            GlassMenuItem(
              title: action.label(l10n),
              icon: Icon(action.icon),
              iconColor: theme.colorScheme.onSurface,
              titleStyle: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              height: 52,
              onTap: () => _openCreateSheet(context, action),
            )
        else
          GlassMenuItem(
            // 好友关系与会话还没立项（spec 的 D2），入口先占位，与搜索按钮同一口径。
            title: l10n.contactsAddFriend,
            icon: const Icon(CupertinoIcons.person_crop_circle_badge_plus),
            iconColor: theme.colorScheme.onSurface,
            titleStyle: TextStyle(
              color: theme.colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
            height: 52,
            onTap: () {},
          ),
      ],
    );
  }

  /// 选定入口后弹出的抽屉：高度占屏幕 75%，只有顶部左右两个圆角。表单待接 `POST /agent`。
  ///
  /// 不用 `GlassModalSheet`：整屏面积的实时模糊太吃帧率，他实测卡。圆角与高度用普通抽屉就能表达。
  Future<void> _openCreateSheet(BuildContext context, _CreateAction action) {
    final l10n = AppLocalizations.of(context)!;
    return showModalBottomSheet<void>(
      context: context,
      // 走根 Navigator，抽屉才盖在底部导航之上（默认就是 true，这里写明是因为踩过一次）。
      useRootNavigator: true,
      // 高度要按屏幕比例给，得允许超过默认内容高度。
      isScrollControlled: true,
      // 不放 showDragHandle：它自带 48pt，会从屏幕比例里吃掉一块。
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SizedBox(
        // 宽度必须显式撑满：SizedBox 只给 height 且没有子节点时，宽度会塌成 0，抽屉就看不见。
        width: double.infinity,
        height: MediaQuery.sizeOf(sheetContext).height * 0.75,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: Text(
            action.label(l10n),
            style: Theme.of(sheetContext).textTheme.titleLarge,
          ),
        ),
      ),
    );
  }
}

/// Agent tab 的内容：只剩列表本身，搜索与添加已经提到页面头部那一排。
class _AgentContacts extends ConsumerWidget {
  const _AgentContacts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _AgentList(
      state: ref.watch(agentListProvider),
      // 重取整份列表；旧数据在结果回来前继续显示（不 asReload，避免刷新时闪空态）。
      onRefresh: () => ref.refresh(agentListProvider.future),
    );
  }
}

/// 加号菜单里的三个入口。
enum _CreateAction { newAgent, fromScan, groupChat }

extension on _CreateAction {
  IconData get icon => switch (this) {
    // 图标按动作语义选择，避免用音乐符号代表创建智能体。
    _CreateAction.newAgent => CupertinoIcons.person_crop_circle_badge_plus,
    _CreateAction.fromScan => CupertinoIcons.qrcode_viewfinder,
    _CreateAction.groupChat => CupertinoIcons.person_2,
  };

  String label(AppLocalizations l10n) => switch (this) {
    _CreateAction.newAgent => l10n.menuNewAgent,
    _CreateAction.fromScan => l10n.menuCreateFromScan,
    _CreateAction.groupChat => l10n.menuGroupChat,
  };
}

/// 列表：有数据才渲染行，加载/失败/空各给一个居中状态；下拉刷新重新取整份列表。
///
/// 后端是翻页接口，`AgentApi.listAll()` 已按 total 取全，所以"刷新"就是重取一遍，
/// 分页不会让新内容看不见。将来接了推送，改成按事件往这份列表里插/删，不必加轮询。
class _AgentList extends StatelessWidget {
  const _AgentList({required this.state, required this.onRefresh});

  final AsyncValue<List<Agent>> state;
  final Future<void> Function() onRefresh;

  static const _stagger = Duration(milliseconds: 70);
  static const _duration = Duration(milliseconds: 320);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final agents = state.value;
    final List<Widget> children;
    if (agents != null) {
      children = [
        for (var i = 0; i < agents.length; i++)
          _AgentRow(agent: agents[i])
              .animate(delay: _stagger * i)
              .fadeIn(duration: _duration, curve: Curves.easeOut)
              .slideX(
                begin: 0.25,
                duration: _duration,
                curve: Curves.easeOutCubic,
              ),
        if (agents.isEmpty) _ListStatus(message: l10n.agentListEmpty),
      ];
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
      child: ListView(
        // 空态与失败态也要能下拉：不加 AlwaysScrollable 就没法刷新。
        physics: const AlwaysScrollableScrollPhysics(),
        // 16 是行与玻璃栏之间的视觉留白，另加导航栏占位——body 是从栏底下穿过去的。
        padding: EdgeInsets.only(bottom: 16 + AppMetrics.bottomInset(context)),
        children: children,
      ),
    );
  }

  /// 本地失败按类别取当前语言的句子；非 [Failure] 的意外异常没有可读原因，退回通用文案。
  static String _reason(Object? error, AppLocalizations l10n) =>
      error is Failure
      ? describeFailure(error, l10n)
      : l10n.agentListLoadFailed;
}

/// 列表里的一条提示（空态、失败态）。给了 [hint] 与 [onTap] 才多一行可点的动作。
class _ListStatus extends StatelessWidget {
  const _ListStatus({required this.message, this.hint, this.onTap});

  final String message;
  final String? hint;
  final VoidCallback? onTap;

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

/// 一行：左头像 / 中间（名称、摘要）/ 右时间，下面一条分割线。
///
/// 分割线从头像右侧起、一直走到屏幕右缘（跨过时间那一列），不穿到头像下面。
class _AgentRow extends StatelessWidget {
  const _AgentRow({required this.agent});

  final Agent agent;

  static const _avatarSize = 52.0;
  static const _gap = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return InkWell(
      // 只带 agentId：会话由会话页自己 open（后端幂等），列表这行不必把整个 Agent 递过去。
      onTap: () => context.push(RoutePath.chat, extra: agent.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 通讯录一个智能体就是一个头像，直接交 AppAvatar；
                // 群组那套叠放等接口落地再说（见 models/agent.dart 的 avatars 备注）。
                AppAvatar(
                  url: agent.avatars.isEmpty ? null : agent.avatars.first,
                  cacheKey: agent.avatarKeys.isEmpty
                      ? null
                      : agent.avatarKeys.first,
                  size: _avatarSize,
                  square: true,
                ),
                const SizedBox(width: _gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        agent.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        // 会话接口上线前，第二行借角色设定当摘要；没填就留空位。
                        (agent.systemPrompt?.isNotEmpty ?? false)
                            ? agent.systemPrompt!
                            : '',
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
                Text(
                  formatRelativeTime(agent.lastActiveAt, l10n),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(width: _avatarSize + _gap),
                // 粗细与颜色都来自 theme 的 dividerTheme，页面不写数值。
                const Expanded(child: Divider()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 好友 tab：本轮只有空态。不放假联系人、不放假按钮。
class _FriendsEmpty extends StatelessWidget {
  const _FriendsEmpty();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.group_outlined,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.contactsFriendsEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
