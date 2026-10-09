import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/file_api.dart';
import '../../config/metrics.dart';
import '../../l10n/app_localizations.dart';
import '../../models/user.dart';
import '../../network/http.dart';
import '../../providers/app_providers.dart';
import '../../routes.dart';
import '../../utils/avatar_source.dart';
import '../../utils/format.dart';
import '../../utils/labels.dart';
import '../../widgets/app_avatar.dart';

/// 我的页：居中的头像英雄区（点它换头像），下面一张资料卡（@用户名 / 邮箱 / 手机 /
/// 最后登录）、设置入口与页脚版本。
/// 语言和主题都不在这一页改，它们在设置页（`settings_page.dart`）。
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _loadFailed = false;

  /// 换头像的整段流程（开抽屉 → 取图 → 上传 → 写回）只允许一个在跑：
  /// `_changeAvatar` 在第一个 await 之前就置位、`finally` 里收。
  /// 这一把锁现在是**第二道防线**：界面那一层已经把入口禁掉了（上传中英雄区的 `onTap`
  /// 是 null，见 [_Hero]），取图那一段有抽屉的遮罩挡着，第二下本来就落不到头像。
  /// 留着它是因为可重入不由界面状态保证——读屏、语义节点、以后换的可点件都可能绕过那层禁用。
  bool _busy = false;

  /// 上传与写回这两段在路上。只驱动头像上那圈转环，不兼当重入锁——
  /// 取图那一步也在 [_busy] 里，但那时候没有该转的东西。
  bool _uploading = false;

  /// 头像流程的失败槽：null 是没失败；否则是 [Failure]（网络层给的）或
  /// [_AvatarHitch]（本页预检、取图插件失败）。
  /// 存"原因"而不是成品句子：这句要在 build 里按当前语言现取，
  /// 异步回调里缓存下来的 `AppLocalizations` 会跟着界面过期。
  Object? _avatarFailure;

  /// 头像只收图片这五种。后端白名单里还有 pdf/txt/md/docx，那是聊天附件要的：
  /// 头像存进一个 pdf，得到的就是一张永远打不开的头像。
  /// 字节上限不在这页——那是服务端的事实，见 [FileApi.maxUploadBytes]。
  static const _allowedExtensions = {'jpg', 'jpeg', 'png', 'gif', 'webp'};

  @override
  void initState() {
    super.initState();
    // 登录响应里已经带了 user；这里再拉一次 /user/profile，保证看到的是库里的最新值。
    _load();
  }

  Future<void> _load() async {
    final session = ref.read(sessionProvider);
    if (!session.isLoggedIn) return;
    try {
      await ref.read(sessionProvider.notifier).loadProfile();
      if (mounted) setState(() => _loadFailed = false);
    } on Failure {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  /// 取图 → 上传拿 key → 写自助接口 → 用返回的资料盖进会话。
  ///
  /// 三步里任何一步失败都停在那一步，不猜后端状态；用户取消选图不算失败。
  Future<void> _changeAvatar() async {
    if (_busy) return;
    // 三个依赖连同会话写入器都在第一个 await 之前取好：页面被 dispose 之后 `ref` 就不能再用了，
    // 而"服务器已经换上新头像"这件事不该因为用户划走页面就不写进会话。
    try {
      // 置位放在 try 的**里面**：紧跟着那四句 `ref.read` 一旦抛（依赖被换掉、容器已销毁），
      // `finally` 照样收得到这把锁——卡片不会被一次没人看见的异常永久禁用。
      _busy = true;
      final source = ref.read(avatarSourceProvider);
      final files = ref.read(fileApiProvider);
      final users = ref.read(userApiProvider);
      final session = ref.read(sessionProvider.notifier);
      final picked = await _pickAvatar(source);
      // 取消、取图失败、预检不过，全在这里收摊：一次请求都不该发出去。
      if (picked == null) return;
      final hitch = _preflightReject(picked);
      if (hitch != null) {
        // 拦在进上传态之前：这是一句立刻能给出的话，不该转一圈给人看。
        if (mounted) setState(() => _avatarFailure = hitch);
        return;
      }
      if (mounted) {
        setState(() {
          _uploading = true;
          _avatarFailure = null;
        });
      }
      final file = await files.upload(
        bytes: picked.bytes,
        filename: picked.filename,
      );
      // 新头像的地址只认这一份响应：不用上传返回的 URL 自己拼，也不先本地改掉。
      final updated = await users.updateProfile(avatarKey: file.key);
      session.replaceUser(updated);
    } on Failure catch (failure) {
      if (mounted) setState(() => _avatarFailure = failure);
    } finally {
      if (mounted) setState(() => _uploading = false);
      _busy = false;
    }
  }

  /// 抽屉里两个入口 → [AvatarSource] 的两条路。取消返回 null，不报错也不上传。
  ///
  /// 这一步能抛的只有：`PlatformException`（image_picker 的 no_available_camera /
  /// already_active / no_valid_image_uri / camera_access_denied）、`MissingPluginException`、
  /// `readAsBytes` 打不开那个 URI 的 `FileSystemException`，以及该平台没实现时的
  /// `UnimplementedError`。前三样都在 `Exception` 里，最后一样是 `Error`，
  /// `on Exception` 收不到，所以单列一支。
  /// 这些的 message 是写给开发者看的（插件内部码、errno 串），摆到界面上没人看得懂，
  /// 一律折成"没拿到图"，由失败槽那句可重试的话来回答用户。
  /// 刻意不写 catch-all：断言失败与类型错是我自己的 bug，
  /// 把它糊成一次普通的选图失败，真问题就永远查不出来了。
  Future<PickedImage?> _pickAvatar(AvatarSource source) async {
    final fromAlbum = await showModalBottomSheet<bool>(
      context: context,
      // 不用 GlassModalSheet：整屏面积的实时模糊在他机器上卡过。
      // 圆角与通讯录那个新建抽屉一致，两个抽屉看着是同一家族。
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      // 走根 Navigator，抽屉才盖在底部导航之上（默认就是 true，写明是因为踩过一次）。
      useRootNavigator: true,
      builder: (sheetContext) {
        final l10n = AppLocalizations.of(sheetContext)!;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  l10n.profileAvatar,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(l10n.profileAvatarFromGallery),
                onTap: () => Navigator.pop(sheetContext, true),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(l10n.profileAvatarFromCamera),
                onTap: () => Navigator.pop(sheetContext, false),
              ),
            ],
          ),
        );
      },
    );
    // 点遮罩或下滑把抽屉关掉，跟取消算同一件事。
    if (fromAlbum == null) return null;
    try {
      return fromAlbum ? await source.fromGallery() : await source.fromCamera();
    } on Exception {
      return _pickHitched();
    } on UnimplementedError {
      return _pickHitched();
    }
  }

  /// 取图失败的落点：仍然返回 null（没拿到图），但失败槽要有那句可重试的话。
  /// 原因句留空——这一支的原文都是插件内部串，见 [_pickAvatar]。
  PickedImage? _pickHitched() {
    if (mounted) setState(() => _avatarFailure = _AvatarHitch.pickFailed);
    return null;
  }

  /// 上传前的本地预检，只拦他机器上真会撞上的两类，不发那一个必败的请求：
  /// ① 小米/华为/三星开着"高效格式"时拍出来是 `.heic`，后端按扩展名白名单直接拒，
  ///    回的还是一句"不支持的文件类型：heic"；
  /// ② 高像素直出常超 10MB 的 multipart 上限，那次失败连原因都传不回来。
  ///
  /// 判据只用文件名后缀与字节数，不读内容：要在本地判 MIME 就得引一个 magic-number 库，
  /// 只为一句提示不值得。后缀白名单跟后端那五张图片类型对齐，
  /// 不含 pdf/txt/md/docx（见 [_allowedExtensions]）。
  Object? _preflightReject(PickedImage picked) {
    if (!_allowedExtensions.contains(_extensionOf(picked.filename))) {
      return _AvatarHitch.unsupportedType;
    }
    if (picked.bytes.length > FileApi.maxUploadBytes) {
      return _AvatarHitch.oversized;
    }
    return null;
  }

  /// 最后一个点之后的扩展名，转小写；没有点给空串，交给白名单拒掉。
  static String _extensionOf(String filename) {
    final dot = filename.lastIndexOf('.');
    return dot < 0 ? '' : filename.substring(dot + 1).toLowerCase();
  }

  /// 入场动效：淡入 + 轻微上滑，按 [delayMs] 依次落位（错峰入场）。
  /// 系统开了"减弱动态效果"就一步到位（与 `login_page.dart` 的 `_reveal` 同一口径）。
  Widget _reveal(Widget child, int delayMs) {
    if (MediaQuery.of(context).disableAnimations) return child;
    final delay = Duration(milliseconds: delayMs);
    return child
        .animate()
        .fadeIn(
          delay: delay,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOut,
        )
        .slideY(
          begin: 0.06,
          delay: delay,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final session = ref.watch(sessionProvider);
    final user = session.user;
    final theme = Theme.of(context);

    return ListView(
      // 32 是这页原本的收尾留白，另加导航栏占位（body 从玻璃栏底下穿过）。
      padding: EdgeInsets.fromLTRB(
        16,
        24,
        16,
        32 + AppMetrics.bottomInset(context),
      ),
      children: [
        Text(l10n.profileTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 20),
        // 英雄区：头像 + 昵称/用户名，整块可点换头像。
        // 资料还没到（未登录、或在拉 /user/profile）就不占一块位置。
        if (user != null)
          _reveal(
            _Hero(
              user: user,
              uploading: _uploading,
              failure: _avatarFailure,
              onTap: _changeAvatar,
            ),
            0,
          ),
        if (!session.isLoggedIn)
          Text(l10n.profileNotLoggedIn)
        else if (user == null)
          _loadFailed
              ? InkWell(
                  onTap: _load,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      l10n.profileLoadFailed,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                )
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                )
        else
          // 资料卡：四行都在这一张卡里。昵称不占行——它是上面英雄区的标题，
          // 那行重复已经被这次改版收掉了。
          _reveal(_InfoCard(user: user), 70),
        // 设置入口：主题、语言、退出都在那一页改。整行 44 高可点，不是只有那两个字能点。
        _reveal(
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _SettingsRow(onTap: () => context.push(RoutePath.settings)),
          ),
          140,
        ),
        const SizedBox(height: 24),
        // 页脚：底部居中的一行小字。
        Center(
          child: Text(
            '${l10n.profileVersion} ${ref.watch(appVersionProvider).value ?? '—'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// 英雄区：96 的头像（右下角一颗小相机角标）、昵称（缺了退用户名）、`@用户名`；
/// 上传中转环叠在头像上，失败在下面给原因 + 可重试那句话。
/// 整块可点换头像（上传中是禁用的，见 build 里那句 `onTap`）。
class _Hero extends StatelessWidget {
  const _Hero({
    required this.user,
    required this.uploading,
    required this.failure,
    required this.onTap,
  });

  final User user;
  final bool uploading;

  /// 失败槽里的原因（`Failure` 或 [_AvatarHitch]），null 表示没失败。
  final Object? failure;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reason = failure == null ? null : _hitchSentence(failure!, l10n);

    return Semantics(
      // 这整块可点，但它露出来的字是昵称和用户名：读屏得知道点它是去管头像。
      label: l10n.profileAvatar,
      child: InkWell(
        // 上传中是**禁用**而不是"点了没反应"：规格 §3.4 要的是按钮禁用防重复提交。
        // 留着 onTap 的话，这块照样溅水花、照样被读屏报成可点的按钮，然后静默 no-op。
        // [_changeAvatar] 开头那个 `_busy` 检查照旧留着当第二道防线：这一层只管界面状态，
        // 流程本身的可不可入不由它保证。
        onTap: uploading ? null : onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              SizedBox(
                // 96 的头像 + 触控余量：整块远超 44 那条底线。
                width: 96,
                height: 96,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AppAvatar(
                      url: user.avatar,
                      cacheKey: user.avatarKey,
                      size: 96,
                    ),
                    if (uploading)
                      Semantics(
                        // 转环自己不出声：这一句让读屏知道现在是在传，不是卡住了。
                        label: l10n.profileAvatarUploading,
                        child: const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ),
                    // 相机角标：换头像的入口提示。原来在行尾悬着一颗相机图标，
                    // 现在收进头像右下角，和头像一起说明"点这里是换头像"。
                    const Positioned(
                      right: 0,
                      bottom: 0,
                      child: _CameraBadge(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                (user.nickname?.isEmpty ?? true)
                    ? user.username
                    : user.nickname!,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                '@${user.username}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (failure != null) ...[
                const SizedBox(height: 6),
                // 原因一句、可重试那句一句：合成一行就谁都没法原样引用它。
                if (reason != null)
                  Text(
                    reason,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                Text(
                  l10n.profileAvatarFailed,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 头像右下角的小圆角标。只在本页用，所以留在页面文件里。
class _CameraBadge extends StatelessWidget {
  const _CameraBadge();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        // 品牌绿只在这颗"按钮"大小的角标上出现（契约：不做大面积铺色），
        // 外圈一圈页面底色，头像再花也分得开。
        color: colors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: colors.surface, width: 2),
      ),
      child: Icon(
        Icons.photo_camera_outlined,
        size: 14,
        color: colors.onPrimary,
      ),
    );
  }
}

/// 资料卡：`@用户名 / 邮箱 / 手机 / 最后登录` 四行卡，行间是 theme 那条细线。
/// 昵称不在卡里——它是英雄区的标题（这次改版收掉的唯一重复信息）。
class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final rows = [
      _InfoRow(
        icon: Icons.alternate_email,
        label: l10n.profileUsername,
        value: '@${user.username}',
      ),
      _InfoRow(
        icon: Icons.mail_outline_rounded,
        label: l10n.profileEmail,
        value: user.email,
      ),
      _InfoRow(
        icon: Icons.phone_iphone_rounded,
        label: l10n.profilePhone,
        value: user.phone,
      ),
      _InfoRow(
        icon: Icons.schedule_rounded,
        label: l10n.profileLastLogin,
        value: formatDateTime(user.lastLoginTime),
      ),
    ];
    return _Card(
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(),
            rows[i],
          ],
        ],
      ),
    );
  }
}

/// 一行"小图标 + 标签 + 右对齐的值"。只在本页用，所以留在页面文件里。
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, this.value});

  final IconData icon;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              (value == null || value!.isEmpty) ? '—' : value!,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置入口：卡里的一行，设置图标 + 「设置」 + chevron，整行可点。
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // 44 恰好是触控底线：这一行整行可点，不是只有那两个字。
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Icon(
                  Icons.settings_outlined,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.profileSettings,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 本页卡片的共同底：主题 card 面 + 一圈极淡的描边 + 20 圆角。
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// 本页自己判定的"没换成"：后端一次都没被问过，所以不是 `Failure`。
enum _AvatarHitch {
  /// 后缀不在图片白名单里（高效格式给的是 .heic）。
  unsupportedType,

  /// 字节数超过后端 multipart 上限。
  oversized,

  /// 取图那一步抛了：相册/相机没开成。原因句留空，见 `_pickAvatar`。
  pickFailed,
}

/// 失败槽里的原因 → 当前语言的一句话。
///
/// 取图插件抛的那些没有一句能给人看的措辞，返回 null 就让界面只留那句可重试的话。
/// 形状照 `contacts_page.dart` 里 `_ListStatus._reason`：先认 `Failure`，再按本页的原因分派。
String? _hitchSentence(Object failure, AppLocalizations l10n) {
  if (failure is Failure) return describeFailure(failure, l10n);
  return switch (failure as _AvatarHitch) {
    _AvatarHitch.unsupportedType => l10n.profileAvatarUnsupportedType,
    _AvatarHitch.oversized => l10n.profileAvatarTooLarge,
    _AvatarHitch.pickFailed => null,
  };
}
