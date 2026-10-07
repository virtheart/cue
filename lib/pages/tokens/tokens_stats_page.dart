import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// Tokens 统计页（占位）。
class TokensStatsPage extends StatelessWidget {
  const TokensStatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(child: Text(AppLocalizations.of(context)!.pageTokens));
  }
}
