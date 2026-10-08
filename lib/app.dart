import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'config/theme.dart';
import 'l10n/app_localizations.dart';
import 'network/http.dart';
import 'providers/app_providers.dart';
import 'providers/realtime_providers.dart';
import 'providers/settings_providers.dart';
import 'routes.dart';

/// 应用根 Widget：挂主题、路由与语言，外加"会话在启动时该补齐什么"与实时通道的接线。
class PalinkApp extends ConsumerStatefulWidget {
  const PalinkApp({super.key, required this.router});

  final GoRouter router;

  @override
  ConsumerState<PalinkApp> createState() => _PalinkAppState();
}

class _PalinkAppState extends ConsumerState<PalinkApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _hydrateSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 回前台时对齐一次（列表 + 正在看的会话增量）；其余档位只更新桥的前台标记
  /// （横幅只在用户看得到的时候弹）。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(realtimeBridgeProvider).onLifecycle(state);
  }

  /// 冷启动只把 token 读回盘（`SessionNotifier.build`），会话里并没有"我是谁"。
  /// 不在这里补一次，只读 `session.user` 的地方（聊天页自己那侧的头像）就要等用户
  /// 先走进「我的」页才有值——那是唯一一个会主动拉 `/user/profile` 的页面。
  ///
  /// 拉不到就算了：离线或 401 时界面画占位，「我的」页进去还会再拉一次。
  /// 根上不该为一个启动期的网络失败抛出未处理异常。
  Future<void> _hydrateSession() async {
    final session = ref.read(sessionProvider);
    if (!session.isLoggedIn || session.user != null) return;
    try {
      await ref.read(sessionProvider.notifier).loadProfile();
    } on Failure {
      // 启动期拉不到资料不是错误状态，是"还没有"。
    }
  }

  @override
  Widget build(BuildContext context) {
    // 实时通道的桥随根 widget 活着：token 变化启停服务，事件分发到列表/chat/横幅。
    ref.watch(realtimeBridgeProvider);
    // 会话一旦失效（401，或被同端另一台设备顶掉）就回登录页。
    // 不这么做的话，用户会停在"重试"上——重试只会再次 401，而登录入口已经看不到了。
    ref.listen(sessionProvider, (previous, next) {
      if ((previous?.isLoggedIn ?? false) && !next.isLoggedIn) {
        widget.router.go(RoutePath.login);
      }
    });

    return MaterialApp.router(
      title: 'PA联界',
      theme: buildAppTheme(),
      darkTheme: buildAppTheme(brightness: Brightness.dark),
      // 不再是写死的 system：用户选的档位要能活过重启，而"跟随系统"现在是设置页里的
      // 一个可选项，不是缺省值。
      // 默认深色这件事的源头在存储层（`SettingsStorage._theme`：没存过 → dark），
      // `themeModeProvider` 只是把 `main.dart` 读回来的那份递过来，它自己那句
      // `?? ThemeMode.dark` 是没人覆盖容器时的兜底，不参与真机上的决策。
      themeMode: ref.watch(themeModeProvider),
      routerConfig: widget.router,
      builder: (context, child) =>
          Material(type: MaterialType.transparency, child: child!),
      locale: ref.watch(localeProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
    );
  }
}
