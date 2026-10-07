import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// 云电脑列表页（占位）。只列实例，手机端不做桌面操控。
class CloudPcListPage extends StatelessWidget {
  const CloudPcListPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(child: Text(AppLocalizations.of(context)!.pageCloudPcs));
  }
}
