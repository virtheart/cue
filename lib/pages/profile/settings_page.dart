import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../providers/settings_providers.dart';

/// 设置：主题、语言、退出登录。都是本机偏好，唯一动到账号态的是退出。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SectionLabel(text: l10n.settingsTheme),
          SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                value: ThemeMode.system,
                label: Text(l10n.themeSystem),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                label: Text(l10n.themeLight),
              ),
              ButtonSegment(value: ThemeMode.dark, label: Text(l10n.themeDark)),
            ],
            selected: {ref.watch(themeModeProvider)},
            onSelectionChanged: (set) =>
                ref.read(themeModeProvider.notifier).select(set.first),
          ),
          const SizedBox(height: 24),
          _SectionLabel(text: l10n.settingsLanguage),
          SegmentedButton<Locale>(
            segments: [
              ButtonSegment(
                value: const Locale('zh'),
                label: Text(l10n.languageZh),
              ),
              ButtonSegment(
                value: const Locale('en'),
                label: Text(l10n.languageEn),
              ),
            ],
            selected: {ref.watch(localeProvider)},
            onSelectionChanged: (set) =>
                ref.read(localeProvider.notifier).select(set.first),
          ),
          const SizedBox(height: 32),
          // 退出没有二次确认：代价只是再输一次密码，加一层对话框不值。
          OutlinedButton.icon(
            // 等的是 `clear()` 里那一次本地删除（会话状态在它之前就已经翻过去了）：
            // 不 await、不接住，抛出的是没人认领的异步错误；接住也不提示——本地多留一个失效
            // token 而已，下次启动带着它进去，401 由 `http.dart` 再清一次。
            onPressed: () async {
              try {
                await ref.read(sessionProvider.notifier).clear();
              } on Exception {
                // 只可能是本地那份没删干净。
              }
            },
            icon: const Icon(Icons.logout_outlined),
            label: Text(l10n.settingsLogout),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              minimumSize: const Size.fromHeight(44),
            ),
          ),
        ],
      ),
    );
  }
}

/// 分组小标题。只在本页用，所以留在页面文件里。
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
