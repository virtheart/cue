import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../l10n/app_localizations.dart';
import '../models/message.dart';
import '../utils/format.dart';
import 'app_avatar.dart';
import 'app_image.dart';

/// 一条消息。渲染按 `MessagePayload` 的具体类型 switch 分派，加新类型只动一处。
///
/// 气泡本体只负责"两侧对齐 + 头像 + 时间"，具体内容交给 [_messageBody]：
/// 这样图文、文件、订单卡各自是一块独立的小部件，谁改样式都不会牵连别人。
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.avatarKey,
    this.avatar,
    this.senderName,
  });

  final Message message;

  /// 发的那一侧的头像：对方是会话里的 Agent，自己是会话里我的那份资料。
  /// 两侧共用这一个槽位——`textDirection` 会把它翻到右边，不需要各写一套。
  final String? avatar;

  /// 与 [avatar] 成对的对象 key：签名直链每次都变，缓存只认这个（见 `AppImage`）。
  final String? avatarKey;

  /// 气泡上方那行发送者名称。取法与 [avatar] 同一条：对方是会话里的 Agent 名，
  /// 自己是会话里我的那份资料（显示名规则在 `utils/labels.dart`）。
  final String? senderName;

  static const double _avatarSize = 28;
  static const double _avatarGap = 8;

  /// 一个头像列占掉的宽。两侧各让出这么多：对面那条不画头像也要留位，
  /// 否则长文本、宽表格、正文里嵌的图会一路顶到屏幕边，两侧看着不对称。
  static const double _avatarColumn = _avatarSize + _avatarGap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = message.fromMe;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        // 顶对齐：头像与名称落在同一行（底对齐会让头像沉到气泡底下，两者对不上）。
        crossAxisAlignment: CrossAxisAlignment.start,
        textDirection: mine ? TextDirection.rtl : TextDirection.ltr,
        children: [
          AppAvatar(url: avatar, cacheKey: avatarKey, size: _avatarSize),
          const SizedBox(width: _avatarGap),
          Expanded(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (senderName != null && senderName!.isNotEmpty) ...[
                  Text(
                    senderName!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                // 内容列 = 整行宽剪掉两侧头像列，默认撑满：Agent 的正文是文档，
                // 一行该占满能占的宽，而不是按字数缩成一坨。
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: mine
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: _messageBody(context, message),
                ),
                const SizedBox(height: 2),
                Text(
                  formatRelativeTime(
                    message.time,
                    AppLocalizations.of(context)!,
                  ),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: _avatarColumn),
        ],
      ),
    );
  }
}

/// 类型 → 渲染分支。分支覆盖不到时编译器会直接报错，这正是用 sealed class 换来的东西。
Widget _messageBody(BuildContext context, Message message) =>
    switch (message.payload) {
      final TextPayload payload => _TextBody(
        text: payload.text,
        streaming: message.isStreaming,
        // 对方发回来的是 Markdown 文档，用户手打的是纯文本：一侧按文档排，一侧照原样。
        markdown: !message.fromMe,
      ),
      final MediaPayload payload => _MediaBody(payload: payload),
      final FilePayload payload => _FileBody(payload: payload),
      final OrderPayload payload => _OrderBody(payload: payload),
      final UnknownPayload payload => _UnknownBody.fromPayload(payload),
    };

/// 按地址取图：网络图走 [AppImage]（磁盘缓存 + 按显示边长解码），取不到回落成一块底色。
/// [cacheKey] 是这条消息 content 里的那个对象 key——直链每次响应都不同，只有它能认出同一张图。
Widget _image(
  String url,
  String? cacheKey,
  double width,
  double height,
  Color Function(BuildContext) onError,
) => AppImage(
  url: url,
  cacheKey: cacheKey,
  width: width,
  height: height,
  errorBuilder: (context) =>
      Container(width: width, height: height, color: onError(context)),
);

class _TextBody extends StatelessWidget {
  const _TextBody({
    required this.text,
    required this.streaming,
    required this.markdown,
  });

  final String text;
  final bool streaming;

  /// 这条正文要不要按 Markdown 排。Agent 的产出是文档，用户输入是纯文本。
  final bool markdown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Agent 还在往里写时挂个光标，而不是等定稿才出现——否则用户以为没在动。
    final body = streaming ? '$text ▍' : text;
    if (markdown) {
      // 字号必须显式交给它：不传 style 就落回渲染器自己的默认档，气泡会一眼看出偏小。
      return GptMarkdown(
        body,
        style: theme.textTheme.bodyLarge,
        // 正文里嵌的图不许用渲染器自己的取图：交回 [AppImage]。宽取内容列的净宽（正文自己
        // 写了宽就用那个数），高交给原图比例，解码宽度因此能收在显示边长上。Agent 写进正文
        // 的是外链或签名直链，没有对象 key 可配对，缓存就退回按整条 URL 存（口径见 `AppImage`）。
        imageBuilder: (context, url, width, height) => LayoutBuilder(
          builder: (context, constraints) {
            final imageWidth = width ?? constraints.maxWidth;
            return AppImage(
              url: url,
              cacheKey: null,
              width: imageWidth,
              height: height,
              fit: BoxFit.contain,
              errorBuilder: (context) => Container(
                width: imageWidth,
                height: 120,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
            );
          },
        ),
      );
    }
    return Text(body, style: theme.textTheme.bodyLarge);
  }
}

class _MediaBody extends StatelessWidget {
  const _MediaBody({required this.payload});

  final MediaPayload payload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    if (payload.url.isEmpty) {
      return Text(
        payload.caption.isEmpty
            ? l10n.msgUnknown(payload.kind.name)
            : payload.caption,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: _image(
            payload.url,
            payload.key,
            240,
            160,
            (context) => Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
        if (payload.caption.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(payload.caption, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}

class _FileBody extends StatelessWidget {
  const _FileBody({required this.payload});

  final FilePayload payload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => _notWired(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.description_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  payload.name.isEmpty ? 'file' : payload.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (payload.size != null)
                  Text(
                    formatFileSize(payload.size),
                    style: theme.textTheme.labelSmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderBody extends StatelessWidget {
  const _OrderBody({required this.payload});

  final OrderPayload payload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 240),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  payload.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (payload.status.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    payload.status,
                    style: theme.textTheme.labelSmall,
                  ),
                ),
            ],
          ),
          if (payload.items.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final item in payload.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(item.name, style: theme.textTheme.bodySmall),
                    ),
                    Text(item.price, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            const Divider(height: 16),
          ],
          if (payload.amount.isNotEmpty)
            Row(
              children: [
                Text(l10n.orderTotal, style: theme.textTheme.bodySmall),
                const SizedBox(width: 6),
                Text(
                  payload.amount,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
              onPressed: () => _notWired(context),
              child: Text(l10n.orderAction),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnknownBody extends StatelessWidget {
  const _UnknownBody({required this.code, required this.raw});

  _UnknownBody.fromPayload(UnknownPayload payload)
    : code = payload.code ?? 'unknown',
      raw = payload.raw;

  final String code;
  final String raw;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.msgUnknown(code),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
        if (raw.isNotEmpty)
          Text(
            raw,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

void _notWired(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.msgActionSoon)),
    );
}
