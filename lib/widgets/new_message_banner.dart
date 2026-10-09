import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../l10n/app_localizations.dart';
import '../providers/realtime_providers.dart';
import 'app_avatar.dart';

/// 顶部全局新消息横幅：桥（realtime_providers.dart）把 [BannerItem] 落进
/// [bannerProvider] 就滑出来，null 就收起。
///
/// 出现条件（非 USER、不在该会话、前台）在桥里已经算完，这里只做渲染，外加三个
/// 收起出口：4 秒自动收（spec §5）、上滑、点击。点击的导航交给注入的 [onTap]——
/// 组件不拿 router，用例因此不必装全局路由。
class NewMessageBanner extends ConsumerStatefulWidget {
  const NewMessageBanner({super.key, required this.onTap});

  /// 点横幅：参数是该会话的 [BannerItem.agentId]，由接线方（app.dart）push 进 chat。
  final ValueChanged<int> onTap;

  @override
  ConsumerState<NewMessageBanner> createState() => _NewMessageBannerState();
}

class _NewMessageBannerState extends ConsumerState<NewMessageBanner> {
  /// 4 秒自动收起（spec §5）。
  static const Duration _visibleFor = Duration(seconds: 4);

  /// 上滑收起的判定线：竖拖动要先吃掉约 20px 的 touch slop 才开始往回调里报
  /// 位移，所以这里量的是"识别开始之后的累计值"——一条 60px 的上滑落在 40px 上下。
  static const double _dismissDragDistance = 24;

  Timer? _autoDismiss;

  /// 当前计时器看着的那一条：内容被替换（或清空）就重新计 4 秒；
  /// 同一实例原地重建（如进出后台的一帧）不重置。
  BannerItem? _timed;

  /// 本轮拖动累计的纵向位移（向上为负），手势结束才判。
  double _dragDy = 0;

  @override
  void dispose() {
    _autoDismiss?.cancel();
    super.dispose();
  }

  /// （重）起 4 秒计时；null = 没有要计时的东西。
  void _arm(BannerItem? item) {
    _autoDismiss?.cancel();
    _autoDismiss = null;
    _timed = item;
    if (item == null) {
      return;
    }
    _autoDismiss = Timer(_visibleFor, _dismiss);
  }

  /// 唯一的收起动作：把 provider 清成 null——出现与收起只有一个真相源，
  /// 组件里不藏第二份本地状态。
  void _dismiss() {
    ref.read(bannerProvider.notifier).state = null;
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(bannerProvider);
    // 内容替换走这一条（不排队）：入场动画跟着新 key 重播，4 秒从头计。
    if (!identical(item, _timed)) {
      _arm(item);
    }
    if (item == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      // 顶部安全区下沿 + 横向 16：与列表行的左右留白一致。
      padding: EdgeInsets.fromLTRB(
        16,
        MediaQuery.paddingOf(context).top + 8,
        16,
        0,
      ),
      child: GestureDetector(
        // opaque：玻璃面只是画出来的"水面"，本身不参与命中测试（包的交互件都自带
        // 手势层，被动面没有）。不收这一手，横幅在真机上点了没反应——被测出来了。
        // 命中的盒是玻璃卡这一格（app.dart 里 Positioned 的上沿就是它），
        // 上方的安全区留白不吃事件。
        behavior: HitTestBehavior.opaque,
        onTap: () {
          final agentId = item.agentId;
          _dismiss(); // 先收再走：导航一发生，横幅就该不在
          widget.onTap(agentId);
        },
        onVerticalDragStart: (_) => _dragDy = 0,
        onVerticalDragUpdate: (details) => _dragDy += details.delta.dy,
        onVerticalDragCancel: () => _dragDy = 0,
        onVerticalDragEnd: (_) {
          // 屏幕坐标里向上是负；越过判定线才算"上滑消掉"，轻扫不误收。
          if (_dragDy <= -_dismissDragDistance) {
            _dismiss();
          }
          _dragDy = 0;
        },
        child: Semantics(
          button: true,
          child: _reveal(item, _card(context, item)),
        ),
      ),
    );
  }

  /// 入场：从顶部滑入 + 淡入；key 绑条目实例，内容替换时动画重播。
  /// 系统开了"减弱动态效果"就直接出现（login_page.dart 同款口径）。
  Widget _reveal(BannerItem item, Widget child) {
    if (MediaQuery.of(context).disableAnimations) {
      return child;
    }
    return child
        .animate(key: ObjectKey(item))
        .fadeIn(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        )
        .slideY(
          begin: -0.6,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
  }

  /// 玻璃卡：头像（列表同款方图圆角）+ 新消息眉标 + 名称 + 单行摘要。
  /// 横幅在路由视图之上、不在任何玻璃层里，所以自带一层（useOwnLayer）。
  Widget _card(BuildContext context, BannerItem item) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return GlassContainer(
      useOwnLayer: true,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      shape: const LiquidRoundedSuperellipse(borderRadius: 20),
      child: Row(
        children: [
          AppAvatar(
            url: item.avatarUrl,
            cacheKey: item.avatarKey,
            size: 44,
            square: true,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.bannerNewMessage,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  item.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  item.digest,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
