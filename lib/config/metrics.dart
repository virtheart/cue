import 'package:flutter/widgets.dart';

/// 需要**两处保持一致**的尺寸。别把一次性的样式数值搬进来。
abstract final class AppMetrics {
  /// 底部玻璃导航栏的条高与上下内边距。这两个值同时是：
  /// ① `HomeShell` 传给 `GlassTabBar.bottom` 的实参；
  /// ② 各 tab 页算底部留白的依据——库算占位用的就是 `barHeight + verticalPadding * 2`
  ///    （`glass_tab_bar.dart` 的 `preferredSize`）。
  /// 写成两个常量而不是一个 104，是为了让"改了栏高、忘了改留白"这件事不可能发生。
  static const bottomBarHeight = 64.0;
  static const bottomBarVerticalPadding = 20.0;

  /// 导航栏纵向占掉的总高度（不含安全区）。
  static const double bottomBarTotal =
      bottomBarHeight + bottomBarVerticalPadding * 2;

  /// 可滚动内容底部要让出来的高度：导航栏 + 底部安全区。
  ///
  /// `GlassScaffold.extendBody` 默认 `true`，body 是铺满并从玻璃栏底下穿过去的，
  /// 所以列表必须自己垫这一条——不垫的话最后一行永远压在栏下面，滚到底也点不到。
  static double bottomInset(BuildContext context) =>
      bottomBarTotal + MediaQuery.paddingOf(context).bottom;
}
