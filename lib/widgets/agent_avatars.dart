import 'package:flutter/material.dart';

import 'app_avatar.dart';

/// 头像组：一个头像时平铺显示，多个时叠放（最多露出 3 个），用于群组会话。
///
/// 只服务将来的群组会话（见 `models/agent.dart` 里 `avatars` 的备注）：
/// 会话列表行与聊天页顶部现在都是单个头像，直接走 `AppAvatar`，
/// 所以这个件今天**没有任何页面在消费**，只有 `test/app_test.dart` 量它的排布几何。
/// 群组接口落地再回来用；在此之前别往这里加单头像的用法。
/// 取图与占位在 `AppAvatar`，这里只管排布。
class AgentAvatars extends StatelessWidget {
  const AgentAvatars({
    super.key,
    required this.avatars,
    required this.avatarKeys,
    this.size = 52,
    this.square = false,
  });

  final List<String> avatars;

  /// 与 [avatars] 一一对齐的对象 key，当磁盘缓存的键用（见 `AppImage`）。
  /// 短于 `avatars`、或某一项为空，都只表示"那一个没有 key"，不改变排布。
  final List<String> avatarKeys;

  /// 单个头像的边长（非 square 模式下指最外圈那个）。
  final double size;

  /// true 时整组头像收在 size×size 的正方形里（保证与单头像占位 1:1）；
  /// false 时横向叠开放宽。两种模式将来都由群组会话那一处选用。
  final bool square;

  static const _maxStacked = 3;

  /// 第 [index] 个头像的对象 key；没给到就是 null（那一张不落盘缓存，照旧下载）。
  String? _keyAt(int index) =>
      index < avatarKeys.length ? avatarKeys[index] : null;

  @override
  Widget build(BuildContext context) {
    if (avatars.isEmpty) return SizedBox(width: size, height: size);
    if (avatars.length == 1) {
      return AppAvatar(
        url: avatars.first,
        cacheKey: _keyAt(0),
        size: size,
        square: square,
      );
    }

    final shown = avatars.take(_maxStacked).toList();
    // 正方形模式下把每个头像缩到 0.68，剩余宽度均分给叠放间距，总宽正好等于 size。
    final diameter = square ? size * 0.68 : size;
    final step = square
        ? (size - diameter) / (shown.length - 1)
        : diameter * 0.6;
    // 盒子必须等于真实簇宽：否则头像溢出到盒子外，父级按盒子居中就会看着偏右。
    final clusterWidth = diameter + step * (shown.length - 1);

    return SizedBox(
      width: clusterWidth,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: step * i,
              top: square ? (size - diameter) / 2 : 0,
              child: AppAvatar(
                url: shown[i],
                cacheKey: _keyAt(i),
                size: diameter,
                square: square,
              ),
            ),
        ],
      ),
    );
  }
}
