import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

/// PA联界 的品牌色。色彩契约在 `docs/brand-palink.md`，这里是它的代码形态：
/// 页面与组件只从 `Theme.of(context).colorScheme` 取色，不写死数值。
abstract final class PalinkColors {
  /// Logo 主色：深墨黑，比纯黑柔和。也是中调彩色上的文字色（见下方对比度说明）。
  static const ink = Color(0xFF151513);

  /// Logo 辅助色：暖象牙，用于反白与浅色图标。
  static const ivory = Color(0xFFF5F1E8);

  /// 品牌强调色：青松绿。只做主按钮/选中态/在线状态，不大面积铺。
  static const brandGreen = Color(0xFF5E8F7A);
}

/// 一个明暗档位的全部色值。两档共用同一组语义角色，`buildAppTheme` 按档位取。
class _Palette {
  const _Palette({
    required this.brightness,
    required this.canvas,
    required this.card,
    required this.elevated,
    required this.text,
    required this.textSecondary,
    required this.border,
    required this.primary,
    required this.primaryPressed,
    required this.primarySoft,
    required this.primarySoftText,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
  });

  final Brightness brightness;

  /// Warm Neutral Canvas：App 主背景，不做图片背景、不做大渐变。
  final Color canvas;
  final Color card;
  final Color elevated;
  final Color text;
  final Color textSecondary;
  final Color border;
  final Color primary;
  final Color primaryPressed;

  /// 浅底绿字的状态/徽章面，避免大片品牌绿。
  final Color primarySoft;
  final Color primarySoftText;
  final Color success;
  final Color warning;
  final Color error;
  final Color info;
}

const _light = _Palette(
  brightness: Brightness.light,
  canvas: Color(0xFFF7F6F2),
  card: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  text: Color(0xFF171715),
  // 色板原给 #77756F，配 canvas 实测 4.26:1，正文小字不达 AA；往暗一档挪到 4.59:1。
  // 这个角色同时是 onSurfaceVariant 与 outline，所以时间戳、副标题、描边一起变深。
  textSecondary: Color(0xFF71706A),
  border: Color(0xFFE7E4DC),
  primary: PalinkColors.brandGreen,
  primaryPressed: Color(0xFF4E7B68),
  primarySoft: Color(0xFFE8F1EC),
  primarySoftText: Color(0xFF3C5C4E),
  success: Color(0xFF4F8A68),
  warning: Color(0xFFC48A3A),
  error: Color(0xFFC45D56),
  info: Color(0xFF657F91),
);

const _dark = _Palette(
  brightness: Brightness.dark,
  canvas: Color(0xFF11110F),
  card: Color(0xFF191917),
  elevated: Color(0xFF21211E),
  text: Color(0xFFF2F0E9),
  textSecondary: Color(0xFFA5A39B),
  border: Color(0xFF30302B),
  primary: Color(0xFF6FA58D),
  primaryPressed: Color(0xFF5E947C),
  primarySoft: Color(0xFF1D3028),
  primarySoftText: Color(0xFFA8CDBB),
  success: Color(0xFF65A47F),
  warning: Color(0xFFD6A15A),
  error: Color(0xFFD8756D),
  info: Color(0xFF8FA9BC),
);

/// Markdown 标题在气泡里的字号阶梯。渲染器不自带字号，它吃的是本主题的
/// `headlineLarge/Medium/Small`（32 / 28 / 24）——那是网页文档的尺度，摆在手机上
/// 一句话气泡里会大到压垮版面。这里收进正文（16）上下四档，h4 以下只靠字重分层。
const double _mdH1 = 20;
const double _mdH2 = 18;
const double _mdH3 = 17;
const double _mdH4 = 16;

/// Markdown 的观感只在这一处定：亮暗两档都从同一份 scheme 取色。
GptMarkdownThemeData _markdown(ColorScheme scheme) {
  TextStyle heading(double size, FontWeight weight) =>
      TextStyle(fontSize: size, fontWeight: weight, color: scheme.onSurface);
  return GptMarkdownThemeData(
    brightness: scheme.brightness,
    h1: heading(_mdH1, FontWeight.w700),
    h2: heading(_mdH2, FontWeight.w700),
    h3: heading(_mdH3, FontWeight.w600),
    h4: heading(_mdH4, FontWeight.w600),
    h5: heading(_mdH4, FontWeight.w600),
    h6: heading(_mdH4, FontWeight.w600),
    // 网页文档习惯在 h1 底下画一条通栏线；气泡里那是一条横切版面的硬线。
    autoAddDividerLineAfterH1: false,
    // 包默认是 Colors.blue，跟品牌色无关。
    linkColor: scheme.primary,
  );
}

/// 全局主题。颜色只在这里定义，页面不写死数值。
///
/// 主按钮这类"中调彩色铺底 + 文字"的位置，文字统一用深墨黑而不是白：青松绿 #5E8F7A
/// 配白字只有 3.7:1，配 #151513 是 5.2:1，才过 AA。深色档同理（#6FA58D 配白 2.9:1）。
ThemeData buildAppTheme({Brightness brightness = Brightness.light}) {
  final p = brightness == Brightness.dark ? _dark : _light;
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.primary,
    onPrimary: PalinkColors.ink,
    primaryContainer: p.primarySoft,
    onPrimaryContainer: p.primarySoftText,
    secondary: p.primaryPressed,
    onSecondary: Colors.white,
    secondaryContainer: p.primarySoft,
    onSecondaryContainer: p.primarySoftText,
    tertiary: p.info,
    onTertiary: PalinkColors.ink,
    tertiaryContainer: p.primarySoft,
    onTertiaryContainer: p.primarySoftText,
    error: p.error,
    onError: PalinkColors.ink,
    errorContainer: p.primarySoft,
    onErrorContainer: p.text,
    surface: p.canvas,
    onSurface: p.text,
    onSurfaceVariant: p.textSecondary,
    outline: p.textSecondary,
    outlineVariant: p.border,
    // 头像占位、骨架屏这类"没有图也要占住位置"的中性面，复用边框档，不再新增色值。
    surfaceContainerHighest: p.border,
    surfaceContainerHigh: p.card,
    surfaceContainer: p.card,
    surfaceContainerLow: p.card,
    surfaceContainerLowest: p.card,
    shadow: p.text,
    scrim: p.text,
    inverseSurface: p.text,
    onInverseSurface: p.canvas,
    inversePrimary: p.primary,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.canvas,
    // 分割线：半物理像素的细线，颜色就是 Border token（它本身已经极低对比）。
    dividerTheme: DividerThemeData(
      thickness: 0.5,
      space: 0.5,
      color: scheme.outlineVariant,
    ),
    extensions: [_markdown(scheme)],
  );
}
