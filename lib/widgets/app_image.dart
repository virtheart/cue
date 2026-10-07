import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// 一张按地址取的图：全站唯一的取图入口。
///
/// 地址以 `http` 开头走网络并落盘缓存，其余当包内资源读——测试替身给的是 `assets/...`
/// 路径，真机数据是 RustFS 直链，两处都要能渲染。取不到图一律交回 [errorBuilder]，
/// 这个件不管占位长什么样（头像要色块、聊天里的图要另一套），只负责"能不能拿到这张图"。
///
/// 为什么是 cached_network_image 而不是 `Image.network`（这条线以前是后者）：
/// - `Image.network` 只有**进程内**的内存缓存，杀掉 App 就没了。同一条直链在首页会话行、
///   聊天页顶部、每条气泡、我的页各画一次，冷启动就要各下一遍；本盘缓存按 URL 存文件
///   （`flutter_cache_manager`，落在 app 私有目录），下次启动直接读盘，列表滚动不再等网络。
/// - 同一 URL 的并发请求会被合并成一次下载；`Image.network` 是每个 widget 各要一份。
/// - 解码宽度仍然收在显示边长上（[memCacheWidth]）：原图直接解进内存会拖累长列表滚动，
///   这条和改造前一样，磁盘缓存不解决内存占用，两件事都得做。
class AppImage extends StatelessWidget {
  const AppImage({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    required this.errorBuilder,
    this.fit = BoxFit.cover,
    this.placeholderBuilder,
  });

  final String url;
  final double width;
  final double height;
  final BoxFit fit;

  /// 拿不到图时的回落（网络失败、404、地址是包内资源但包里已经没有）。
  final WidgetBuilder errorBuilder;

  /// 图还没到（首次下载、或从盘里读那一帧）时画什么。不传就是一块空白。
  final WidgetBuilder? placeholderBuilder;

  @override
  Widget build(BuildContext context) {
    if (!url.startsWith('http')) {
      return Image.asset(
        url,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, _, _) => errorBuilder(context),
      );
    }
    // 解码宽度按设备像素比换算：3x 屏上 44 逻辑像素的头像要解 132，解原图是白占三倍内存。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: (width * dpr).round(),
      placeholder: placeholderBuilder == null
          ? null
          : (context, _) => placeholderBuilder!(context),
      errorWidget: (context, _, _) => errorBuilder(context),
    );
  }
}
