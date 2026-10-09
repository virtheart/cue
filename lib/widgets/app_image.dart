import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// 一张按地址取的图：全站唯一的取图入口。
///
/// 地址以 `http` 开头走网络并落盘缓存，其余当包内资源读——测试替身给的是 `assets/...`
/// 路径，真机数据是 RustFS 签名直链，两处都要能渲染。取不到图一律交回 [errorBuilder]，
/// 这个件不管占位长什么样（头像要色块、聊天里的图要另一套），只负责"能不能拿到这张图"。
///
/// 为什么是 cached_network_image 而不是 `Image.network`（这条线以前是后者）：
/// - `Image.network` 只有**进程内**的内存缓存，杀掉 App 就没了。同一条直链在首页会话行、
///   聊天页顶部、每条气泡、我的页各画一次，冷启动就要各下一遍；本盘缓存按 [cacheKey] 存文件
///   （`flutter_cache_manager`，落在 app 私有目录），下次启动直接读盘，列表滚动不再等网络。
/// - 同一 URL 的并发请求会被合并成一次下载；`Image.network` 是每个 widget 各要一份。
/// - 解码宽度仍然收在显示边长上（[memCacheWidth]）：原图直接解进内存会拖累长列表滚动，
///   这条和改造前一样，磁盘缓存不解决内存占用，两件事都得做。
///
/// **签名直链必须配 [cacheKey]，否则上面前两条一起作废**：桶是私有的，`url` 每次响应都不一样
/// （查询串里带着时效签名），而落盘的键就是这一个字符串——不传、或把 URL 原样传进来，
/// 等于每次启动都当新图重下一遍：磁盘缓存静默失效，界面一切照常、一行报错都不会有。
///
/// 键的实际形状是 **对象 key + 链接上的处理档**（`avatarKey` 加上 `imageView2/…` 那段，去掉
/// `e` 与 `token` 两段签名）。只认对象 key 不够：同一个 key 现在会出两档——头像取 216 宽、
/// 聊天图取 1280 宽，一旦做全屏看图（同 key 再出原图），只按 key 存就会**串图**：
/// 列表里存进去的 216 小图会被全屏页当原图读出来。把处理档并进键里，换档自动当成另一张图，
/// 而后端改宽度（216→256）也自然让旧缓存失效。
/// [cacheKey] 为空（null 或空串）时退回 null，让包自己按整条 URL 存——那种地址是测试替身
/// 或外来外链，只取路径当键会把不同域名下的同名对象并成一张。
class AppImage extends StatelessWidget {
  const AppImage({
    super.key,
    required this.url,
    required this.cacheKey,
    required this.width,
    this.height,
    required this.errorBuilder,
    this.fit = BoxFit.cover,
    this.placeholderBuilder,
  });

  final String url;

  /// 落盘缓存的键：对象 key（`users/1/202610/abc.png`），不是 [url]。
  /// 包内资源那条分支用不到它——那边根本没有缓存这一说。
  final String? cacheKey;

  final double width;

  /// 高不给就按原图比例走（Markdown 正文里嵌的图只有宽是确定的）。
  final double? height;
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
    // 空串当"没给"：所有图共用一个空串键，比不传键更糟——那会把不同头像缓存成同一张。
    return CachedNetworkImage(
      imageUrl: url,
      cacheKey: _diskKey(url, cacheKey),
      width: width,
      height: height,
      fit: fit,
      // 宽是无限（"占满父级"）时不限制解码：那个数还不是显示边长，硬转 int 会当场崩。
      memCacheWidth: width.isFinite ? (width * dpr).round() : null,
      placeholder: placeholderBuilder == null
          ? null
          : (context, _) => placeholderBuilder!(context),
      errorWidget: (context, _, _) => errorBuilder(context),
    );
  }

  /// 落盘键 = 对象 key + 链接上的处理档，去掉 `e` 与 `token` 两段签名。
  ///
  /// 处理档要留在键里：同一个对象 key 会被取成两档（头像 216、聊天图 1280），
  /// 只按 key 存就会让全屏页读出列表存的那张小图。签名两段必须去掉——它们每次都变。
  ///
  /// 没给 [cacheKey] 就退回 null（让包自己按整条 URL 存）：那种地址是测试替身或外来外链，
  /// 只取路径当键会把不同域名下的同名对象并成一张，不如不接管。
  static String? _diskKey(String url, String? cacheKey) {
    if (cacheKey == null || cacheKey.isEmpty) {
      return null;
    }
    final process = Uri.parse(url).query
        .split('&')
        .where(
          (part) =>
              part.isNotEmpty &&
              !part.startsWith('e=') &&
              !part.startsWith('token='),
        )
        .join('&');
    return process.isEmpty ? cacheKey : '$cacheKey|$process';
  }
}
