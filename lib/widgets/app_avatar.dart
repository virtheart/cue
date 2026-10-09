import 'package:flutter/material.dart';

import 'app_image.dart';

/// 一张头像：取图交给 [AppImage]，这里只管形状（圆 / 方图圆角）与"没有头像"那两块色块。
///
/// 全站画头像只走这一个件。取不到图一律回落成同一块色块：头像取不到不该把整行抛异常。
///
/// [cacheKey] 是这个件的第二半份头像数据：后端签名直链每次都变，落盘缓存靠 key 才认得出
/// 是同一张图。没有 key 的调用点（老数据、测试替身）传 null 即可，代价只是这一张不缓存。
class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    required this.url,
    required this.cacheKey,
    required this.size,
    this.square = false,
  });

  final String? url;

  /// 与 [url] 成对的对象 key（`avatarKey`），当磁盘缓存的键用；见 [AppImage]。
  final String? cacheKey;

  final double size;

  /// 默认圆形；列表里的智能体头像是方图圆角，传 true。
  final bool square;

  @override
  Widget build(BuildContext context) {
    final radius = square ? 12.0 : size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: _image(context),
    );
  }

  Widget _image(BuildContext context) {
    final source = url;
    // null/空串是"没头像"：后端对老数据（NULL/''）就是回 null，不是给一个坏地址。
    if (source == null || source.isEmpty) {
      return _fallback(context);
    }
    // 取图交给 AppImage：它管磁盘缓存与按显示边长解码；这里只管"这是一块方/圆的头像"。
    // 下载期间先画同一块色块：头像位置不能空一帧，否则列表滚动时满屏在跳。
    return AppImage(
      url: source,
      cacheKey: cacheKey,
      width: size,
      height: size,
      placeholderBuilder: _fallback,
      errorBuilder: _fallback,
    );
  }

  Widget _fallback(BuildContext context) => Container(
    width: size,
    height: size,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
  );
}
