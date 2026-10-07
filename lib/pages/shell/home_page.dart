import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../config/metrics.dart';
import '../../l10n/app_localizations.dart';

/// 底部导航容器：玻璃导航栏 + 五个 tab，第一个是会话列表（首页）。
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return GlassScaffold(
      // GlassScaffold 不给 Material 祖先，tab 页里的 DropdownButton / InkWell 会直接断言失败，
      // 所以统一包一层透明 Material（不画背景，不挡玻璃采样）。
      body: Material(type: MaterialType.transparency, child: shell),
      bottomBar: GlassTabBar.bottom(
        // 显式传这两个值：各 tab 页的底部留白读的是 `AppMetrics` 里的同一对常量
        // （`GlassTabBar.bottom` 的默认值也是 64/20，写出来是为了让两边不可能各说各话）。
        barHeight: AppMetrics.bottomBarHeight,
        verticalPadding: AppMetrics.bottomBarVerticalPadding,
        selectedIndex: shell.currentIndex,
        // 下标即 branch 顺序：与 routes.dart 里 StatefulShellBranch 的排列一一对应。
        onTabSelected: (index) =>
            shell.goBranch(index, initialLocation: index == shell.currentIndex),
        tabs: [
          // 只显示图标：不传 label，但保留 semanticLabel，读屏软件仍会念出这一格是什么。
          // 顺序与 routes.dart 的 branch 顺序一致：会话 / 通讯录 / 云电脑 / Tokens / 我的。
          GlassTab(
            icon: const Icon(Icons.smart_toy_outlined),
            semanticLabel: l10n.navChats,
          ),
          GlassTab(
            icon: const Icon(Icons.contacts_outlined),
            semanticLabel: l10n.navContacts,
          ),
          GlassTab(
            icon: const Icon(Icons.desktop_windows_outlined),
            semanticLabel: l10n.navCloudPcs,
          ),
          GlassTab(
            icon: const Icon(Icons.donut_small_outlined),
            semanticLabel: l10n.navTokens,
          ),
          GlassTab(
            icon: const Icon(Icons.person_outline),
            semanticLabel: l10n.navProfile,
          ),
        ],
      ),
    );
  }
}
