import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../l10n/app_localizations.dart';
import '../models/message.dart';
import '../network/http.dart';
import '../providers/app_providers.dart';
import '../utils/format.dart';
import '../utils/labels.dart';
import 'app_avatar.dart';
import 'app_image.dart';

/// 版式常量：卡片类的尺寸一律从这几个数减出来，别处不许再写一遍同样的数。
///
/// 一行可用宽 = 屏宽 − 2×（页面左右留白 + 头像列 + 气泡内边距 + 卡片内边距）；
/// 气泡的内容列本来就撑满到这么多（`MessageBubble` 的 `width: double.infinity`），
/// 所以卡片不需要额外的宽度魔数——它继承的就是这条减法的结果。
const double _pagePadding = 12;
const double _bubblePadding = 12;
const double _bubbleVerticalPadding = 8;
const double _bubbleRadius = 14;

/// 卡片自己的内边距与圆角：内嵌面的圆角必须比外层小一档，否则两条弧线打架。
const double _cardPadding = 12;
const double _cardRadius = _bubbleRadius - 4;

/// 徽章的圆角：与订单卡右上角那块、列表未读角标同一档。
const double _badgeRadius = 10;

/// 规则 5「触控目标不小于 44×44」：FilledButton 的默认最小尺寸是 Size(64, 40)
///（filled_button.dart 的 defaultMinimumSize），卡片上两个按钮的高度一起顶到 44。
const Size _touchTarget = Size(64, 44);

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
      padding: const EdgeInsets.symmetric(
        horizontal: _pagePadding,
        vertical: 6,
      ),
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
                    horizontal: _bubblePadding,
                    vertical: _bubbleVerticalPadding,
                  ),
                  decoration: BoxDecoration(
                    color: mine
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(_bubbleRadius),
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
      final AuthorizationPayload payload => _AuthorizationBody(
        payload: payload,
      ),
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

/// 订单卡：标题 + 状态徽章 + 明细行 + 合计 + 一个动作。
///
/// 宽度不写魔数：可用宽就是文件头那条减法的结果（屏宽 − 2×(页面留白 + 头像列 + 气泡内边距)）。
/// 气泡内容列是 `width: double.infinity`，递到这里的约束已经是那个数的 tight，
/// 卡片继承它就够了——与授权卡同一口径（Task 12 立的"卡片不另加 minWidth"）。
/// 原先那句 `BoxConstraints(minWidth: 240)` 是 360 宽下这条减法的结果本身：宽屏时不生效，
/// 窄屏时被父层 maxWidth 夹掉，两头都不承重，留着只会让下一个人以为这张卡最少要 240。
class _OrderBody extends StatelessWidget {
  const _OrderBody({required this.payload});

  final OrderPayload payload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Column(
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(payload.status, style: theme.textTheme.labelSmall),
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
    );
  }
}

/// 授权卡：整块有自己的面（底色 + 描边 + 圆角 + 内边距），与会话行那句"等待你的确认"相配。
///
/// 三段层级：标题行（titleSmall w700 + 状态徽章）/ 字段行（label 与「旧 → 新」按 2:3 分列，
/// 永不互挤）/ 动作区（同意、拒绝）。
///
/// 已处理时按钮整个不出现，而不是留一个 `onPressed: null` 的按钮——
/// 禁用态照样溅水花、照样被读屏报成可点件，然后静默 no-op。
/// 卡片的状态权威是后端那条 `message.updated`：点成功之后不在端上乐观改卡，
/// 在飞态一直撑到事件把整份 content 换掉（端上自改就是造第二份真相）。
class _AuthorizationBody extends ConsumerStatefulWidget {
  const _AuthorizationBody({required this.payload});

  final AuthorizationPayload payload;

  @override
  ConsumerState<_AuthorizationBody> createState() => _AuthorizationBodyState();
}

class _AuthorizationBodyState extends ConsumerState<_AuthorizationBody> {
  /// 点下去到 `message.updated` 回来之间的那段：卡上必须看得出在动，也不许再发第二枪。
  bool _busy = false;

  Future<void> _decide(bool confirmed) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(confirmApiProvider)
          .decide(widget.payload.toolCallId, confirmed: confirmed);
      // 成功：不动卡、不收在飞态——按钮与进度随整卡被换掉一起消失。状态的权威是后端那条
      // `message.updated`（整份 content 替换），事件没来（WS 断着）时 REST 重取也会把它换成已定的。
    } on Failure catch (failure) {
      if (!mounted) {
        return;
      }
      // 与会话页发消息失败那条路同一个形状（`chat_page.dart` 的
      // `'${chatSendFailed}：${describeFailure}'`）：前缀说清是"决策"这件事没成，后面才是原因。
      // 只给原因不行——会话里同时挂着图文、文件、订单好几种卡，光一句"网络连接失败"
      // 用户认不出是自己刚点的那一下失败了。
      setState(() => _busy = false);
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${l10n.confirmDecisionFailed}：${describeFailure(failure, l10n)}',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final payload = widget.payload;
    final settled = !payload.actionable;
    final muted = settled
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.onSurface;
    // 状态句子只出现一次，挂在右上角：待确认那句与会话行取的是同一个键。
    final stateLabel = switch (payload.status) {
      'ALLOWED' => l10n.confirmApproved,
      'DENIED' => l10n.confirmDenied,
      'PENDING' => l10n.msgAuthorization,
      _ => l10n.confirmExpired,
    };

    return Container(
      decoration: BoxDecoration(
        // 气泡是 surfaceContainerHighest（压暗的一档），卡片面用 card 那一档抬起来，
        // 再加描边——两块面不会糊在一起，列表里认出这块也靠它。
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(_cardRadius),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: _cardPadding,
        vertical: _bubbleVerticalPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            // 顶对齐：标题换行时图标与徽章都还贴着第一行，不会跟着往下漂。
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.how_to_reg_outlined,
                color: settled
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  payload.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _AuthStateBadge(label: stateLabel, settled: settled),
            ],
          ),
          // 字段段与动作段各自分段；没有字段（退化提议）时不叠两条线。
          if (payload.fields.isNotEmpty) const Divider(height: 16),
          for (final field in payload.fields)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                // 两列按 2:3 分：列宽由可用宽分出来，谁也不按内容收——
                // 这是"旧 → 新 不许被挤成一坨"的结构保证（可用宽见文件头的减法）。
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      field.label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    // 旧值与新值同一段文本：箭头与两个值永远同行，不会被拆到两行去。
                    child: Text(
                      '${field.oldValue}  →  ${field.newValue}',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ),
          if (payload.actionable) ...[
            const Divider(height: 16),
            Row(
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: _touchTarget),
                  onPressed: _busy ? null : () => _decide(true),
                  child: Text(l10n.confirmApprove),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: _touchTarget),
                  onPressed: _busy ? null : () => _decide(false),
                  child: Text(l10n.confirmDeny),
                ),
                if (_busy) ...[
                  const SizedBox(width: 12),
                  // 这仓里"在飞"的既有表达就是这个（`_OlderButton`、输入条同一件）。
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 授权卡右上角那块状态徽章：形状沿用订单卡右上角，颜色按"未决 / 已定"分两档。
class _AuthStateBadge extends StatelessWidget {
  const _AuthStateBadge({required this.label, required this.settled});

  final String label;
  final bool settled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        // 未决才有底色：浅底绿字那档（secondaryContainer）是仓里"等你处理"的面。
        // 已定的那张不铺底，只留描边——它不再要任何人做决定。
        color: settled ? null : theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(_badgeRadius),
        border: settled
            ? Border.all(color: theme.colorScheme.outlineVariant)
            : null,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: settled
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.onSecondaryContainer,
        ),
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
