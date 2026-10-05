import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'config/theme.dart';
import 'l10n/app_localizations.dart';
import 'providers/locale_providers.dart';

/// 应用根 Widget：挂主题、路由与语言。
class CueApp extends ConsumerWidget {
  const CueApp({super.key, required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Cue',
      theme: buildAppTheme(),
      routerConfig: router,
      builder: (context, child) =>
          Material(type: MaterialType.transparency, child: child!),
      locale: ref.watch(localeProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
    );
  }
}
