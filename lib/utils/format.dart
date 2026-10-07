import '../l10n/app_localizations.dart';

/// 后端返回的时间统一格式化成"年-月-日 时:分"，页面不自己拼字符串。
String formatDateTime(DateTime? value) {
  if (value == null) return '—';
  final local = value.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} '
      '${_two(local.hour)}:${_two(local.minute)}';
}

/// 列表右侧那种"多久之前"：今天给时分，昨天与几天前给句子，更早给日期。
///
/// 句子都在 arb 里，本层不写中文；日期是数字，不需要翻译。
String formatRelativeTime(DateTime? value, AppLocalizations l10n) {
  if (value == null) return '—';
  final local = value.toLocal();
  final now = DateTime.now();
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(local.year, local.month, local.day)).inDays;
  if (days <= 0) return '${_two(local.hour)}:${_two(local.minute)}';
  if (days == 1) return l10n.timeYesterday;
  if (days < 7) return l10n.timeDaysAgo(days);
  final monthDay = '${local.month}-${_two(local.day)}';
  return local.year == now.year ? monthDay : '${local.year}-$monthDay';
}

/// 文件大小：库里存字节数，界面按 KB/MB 说人话。
String formatFileSize(int? bytes) {
  if (bytes == null || bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

String _two(int value) => value.toString().padLeft(2, '0');
