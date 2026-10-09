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

/// 十万：缩写 K 的起点。再低一档的数字（12,345）原样示人更可信——
/// 它小到能一眼读完，改成"12.3K"反而丢掉了精确值。
const int _tokensAbbrevFrom = 100000;

/// 缩写单位，从 K 起每千进一档。
const List<String> _tokenUnits = ['K', 'M', 'B', 'T'];

/// token 数的说人话形态：`12,345` / `345.6K` / `1.2M`。
///
/// 规则（页面与测试共用的同一份口径）：
/// - `<= 0` 一律 `0`（没有消耗这一档，负数按坏数据当 0 处理）；
/// - `< 100000` 原样给整数、三位一逗号；
/// - `>= 100000` 按 K/M/B/T 缩写，**一位小数**、四舍五入；
/// - 进位：`999,999` 缩成 `1000.0K` 时升一档显示 `1M`，不出现 `1000K`；
/// - 小数是 `.0` 时收掉（`812000` → `812K`，不是 `812.0K`）。
///
/// 界面上它只用于展示（总量卡与每行统计），不做逆解析，所以返回 String。
String formatTokens(int value) {
  if (value <= 0) return '0';
  if (value < _tokensAbbrevFrom) return _grouped(value);
  var scaled = value / 1000;
  var unit = 0;
  while (true) {
    final rounded = double.parse(scaled.toStringAsFixed(1));
    // 最后一位单位不再升档（T 之上没有字头可用），照实给数。
    if (rounded < 1000 || unit == _tokenUnits.length - 1) {
      return '${_trimZero(rounded)}${_tokenUnits[unit]}';
    }
    scaled = rounded / 1000;
    unit++;
  }
}

/// 整数三位一逗号。只在 [formatTokens] 的正数小值分支上用。
String _grouped(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// 一位小数，`.0` 收掉：345.6 保持十进制一位，812.0 变 812。
String _trimZero(double value) {
  final text = value.toStringAsFixed(1);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

String _two(int value) => value.toString().padLeft(2, '0');
