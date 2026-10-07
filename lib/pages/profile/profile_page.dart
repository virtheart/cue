import 'package:flutter/material.dart';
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

/// 我的页：顶部是能换头像的头像卡，下面是当前登录用户的资料，再往下是设置入口与版本。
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
  /// 这一把锁现在是**第二道防线**：界面那一层已经把入口禁掉了（上传中头像卡的 `onTap`
  /// 是 null，见 [_AvatarCard]），取图那一段有抽屉的遮罩挡着，第二下本来就落不到头像。
  /// 留着它是因为可重入不由界面状态保证——读屏、语义节点、以后换的可点件都可能绕过那层禁用。
  bool _busy = false;

  /// 上传与写回这两段在路上。只驱动头像卡上那圈转环，不兼当重入锁——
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
        Text(l10n.profileTitle, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 20),
        _AvatarCard(
          user: user,
          uploading: _uploading,
          failure: _avatarFailure,
          onTap: _changeAvatar,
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
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                )
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                )
        else ...[
          _ProfileRow(label: l10n.profileNickname, value: user.nickname),
          _ProfileRow(label: l10n.profileUsername, value: user.username),
          _ProfileRow(label: l10n.profileEmail, value: user.email),
          _ProfileRow(label: l10n.profilePhone, value: user.phone),
          _ProfileRow(
            label: l10n.profileLastLogin,
            value: formatDateTime(user.lastLoginTime),
          ),
        ],
        // 设置入口：主题、语言、退出都在那一页改。整行 44 高可点，不是只有那两个字能点。
        InkWell(
          onTap: () => context.push(RoutePath.settings),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.profileSettings,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        _ProfileRow(
          label: l10n.profileVersion,
          value: ref.watch(appVersionProvider).value ?? '—',
        ),
      ],
    );
  }
}

/// 头像卡：整块可点换头像（上传中是禁用的，见 build 里那句 `onTap`）；
/// 上传中转环，失败给一句可重试的话。
class _AvatarCard extends StatelessWidget {
  const _AvatarCard({
    required this.user,
    required this.uploading,
    required this.failure,
    required this.onTap,
  });

  final User? user;
  final bool uploading;

  /// 失败槽里的原因（`Failure` 或 [_AvatarHitch]），null 表示没失败。
  final Object? failure;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final user = this.user;
    // 资料还没到（未登录、或在拉 /user/profile）就不占一块位置。
    if (user == null) return const SizedBox.shrink();

    final reason = failure == null ? null : _hitchSentence(failure!, l10n);

    return Semantics(
      // 这行可点，但它露出来的字是昵称和用户名：读屏得知道点它是去管头像。
      label: l10n.profileAvatar,
      child: InkWell(
        // 上传中是**禁用**而不是"点了没反应"：规格 §3.4 要的是按钮禁用防重复提交。
        // 留着 onTap 的话，卡片照样溅水花、照样被读屏报成可点的按钮，然后静默 no-op。
        // [_changeAvatar] 开头那个 `_busy` 检查照旧留着当第二道防线：这一层只管界面状态，
        // 流程本身的可不可入不由它保证。
        onTap: uploading ? null : onTap,
        child: Padding(
          // 上下各 12 加 72 的头像：整块 96 高，远超 44 那条触控底线。
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AppAvatar(url: user.avatar, size: 72),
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
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (user.nickname?.isEmpty ?? true)
                          ? user.username
                          : user.nickname!,
                      style: theme.textTheme.titleMedium?.copyWith(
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
                        ),
                      Text(
                        l10n.profileAvatarFailed,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.photo_camera_outlined,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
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

/// 一行"标签 + 值"。只在本页用，所以留在页面文件里。
///
/// 它原来还有一个 `trailing` 槽，是给"语言"那一行的下拉用的；重复的语言入口删掉后
/// 再没人传它，就一起收了（要挂控件的那一行是设置入口，它自己是一个 InkWell）。
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.label, this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              (value == null || value!.isEmpty) ? '—' : value!,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}
