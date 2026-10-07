import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../network/http.dart';
import '../../providers/app_providers.dart';
import '../../providers/settings_providers.dart';
import '../../routes.dart';
import '../../utils/labels.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _submitting = false;
  bool _showPassword = false;
  bool _submittedOnce = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submittedOnce = true;
      _error = null;
    });
    if (!(_formKey.currentState?.validate() ?? false)) {
      if (_username.text.trim().isEmpty) {
        _usernameFocus.requestFocus();
      } else {
        _passwordFocus.requestFocus();
      }
      return;
    }

    FocusScope.of(context).unfocus();
    final l10n = AppLocalizations.of(context)!;
    setState(() => _submitting = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .login(username: _username.text.trim(), password: _password.text);
      if (!mounted) return;
      TextInput.finishAutofillContext();
      context.go(RoutePath.agents);
    } on Failure catch (e) {
      if (!mounted) return;
      setState(() => _error = describeFailure(e, l10n));
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = l10n.failureBadResponse);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _reveal(Widget child, int delayMs) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return child
        .animate()
        .fadeIn(
          delay: Duration(milliseconds: delayMs),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOut,
        )
        .slideY(
          begin: 0.07,
          delay: Duration(milliseconds: delayMs),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(15);
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, size: 21),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: colors.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: colors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: colors.error, width: 1.5),
      ),
    );
  }

  /// hero 上那个语言切换胶囊：底色与描边都从 `onSurface` 的透明度里来，
  /// 这样浅色档（米白底 + 深字）和深色档（暖黑底 + 浅字）用的是同一套关系，
  /// 不再是"只有墨黑底才成立"的写死白。
  Widget _languageMenu(AppLocalizations l10n, Locale locale) {
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<Locale>(
      tooltip: l10n.loginLanguage,
      onSelected: ref.read(localeProvider.notifier).select,
      itemBuilder: (context) => [
        PopupMenuItem(value: const Locale('zh'), child: Text(l10n.languageZh)),
        PopupMenuItem(value: const Locale('en'), child: Text(l10n.languageEn)),
      ],
      child: Semantics(
        button: true,
        label: l10n.loginLanguage,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 72),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.onSurface.withValues(alpha: 0.24)),
            color: colors.onSurface.withValues(alpha: 0.08),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.language_rounded, size: 18, color: colors.onSurface),
              const SizedBox(width: 7),
              Text(
                locale.languageCode == 'zh' ? '中' : 'EN',
                style: TextStyle(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.expand_more, size: 17, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero(AppLocalizations l10n, Locale locale, double height) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final mascot = Container(
      width: 116,
      height: 116,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        // 吉祥物那一圈暖奶油底 → 主题里那档中性面（浅色是暖米白，深色是抬起来的灰面）：
        // logo 自己是深底图，所以这一档在深色档下也得比页面亮一点才分得开。
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: colors.onSurface.withValues(alpha: 0.55),
          width: 2,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Image.asset(
          'assets/branding/palink-logo.png',
          fit: BoxFit.cover,
        ),
      ),
    );

    return Container(
      height: height,
      color: colors.surface,
      padding: EdgeInsets.fromLTRB(
        24,
        MediaQuery.viewPaddingOf(context).top + 14,
        24,
        24,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _reveal(
                Row(
                  children: [
                    Text(
                      'PA联界',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const Spacer(),
                    _languageMenu(l10n, locale),
                  ],
                ),
                0,
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: _reveal(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            l10n.loginHeroEyebrow,
                            // 12px w700 是小正文，AA 要 4.5:1：`primary` 铺在 `surface` 上只有
                            // 3.42:1，吃不下。`onPrimaryContainer` 是 theme.dart 已有的 token
                            // （浅 6.85:1、深 10.91:1），是徽章/浅底绿字那一对里的前景色。
                            style: TextStyle(
                              color: colors.onPrimaryContainer,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.loginWelcome,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: colors.onSurface,
                              height: 1.08,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Text(
                            l10n.loginHeroSubtitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                      90,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (reduceMotion)
                    mascot
                  else
                    mascot
                        .animate(delay: const Duration(milliseconds: 140))
                        .fadeIn(duration: const Duration(milliseconds: 420))
                        .scale(
                          begin: const Offset(0.88, 0.88),
                          duration: const Duration(milliseconds: 520),
                          curve: Curves.easeOutBack,
                        ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w600),
    ),
  );

  Widget _formPanel(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 26),
            child: AutofillGroup(
              child: Form(
                key: _formKey,
                autovalidateMode: _submittedOnce
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _reveal(
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              l10n.loginTitle,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            'CUE / 01',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      120,
                    ),
                    const SizedBox(height: 23),
                    _reveal(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _fieldLabel(context, l10n.loginUsername),
                          TextFormField(
                            controller: _username,
                            focusNode: _usernameFocus,
                            enabled: !_submitting,
                            autofillHints: const [AutofillHints.username],
                            keyboardType: TextInputType.text,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            decoration: _fieldDecoration(
                              context,
                              hint: l10n.loginUsernameHint,
                              icon: Icons.person_outline_rounded,
                            ),
                            onChanged: (_) {
                              if (_error != null) setState(() => _error = null);
                            },
                            onFieldSubmitted: (_) =>
                                _passwordFocus.requestFocus(),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? l10n.loginUsernameRequired
                                : null,
                          ),
                          const SizedBox(height: 18),
                          _fieldLabel(context, l10n.loginPassword),
                          TextFormField(
                            controller: _password,
                            focusNode: _passwordFocus,
                            enabled: !_submitting,
                            obscureText: !_showPassword,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            decoration: _fieldDecoration(
                              context,
                              hint: l10n.loginPasswordHint,
                              icon: Icons.lock_outline_rounded,
                              suffixIcon: IconButton(
                                tooltip: _showPassword
                                    ? l10n.loginHidePassword
                                    : l10n.loginShowPassword,
                                onPressed: _submitting
                                    ? null
                                    : () => setState(
                                        () => _showPassword = !_showPassword,
                                      ),
                                icon: AnimatedSwitcher(
                                  duration: reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 160),
                                  child: Icon(
                                    _showPassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    key: ValueKey(_showPassword),
                                    size: 21,
                                  ),
                                ),
                              ),
                            ),
                            onChanged: (_) {
                              if (_error != null) setState(() => _error = null);
                            },
                            onFieldSubmitted: (_) => _submit(),
                            validator: (value) => value == null || value.isEmpty
                                ? l10n.loginPasswordRequired
                                : null,
                          ),
                        ],
                      ),
                      180,
                    ),
                    AnimatedSize(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      alignment: Alignment.topCenter,
                      child: _error == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Semantics(
                                liveRegion: true,
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: colors.errorContainer,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.error_outline,
                                        color: colors.onErrorContainer,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          _error!,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: colors.onErrorContainer,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: 25),
                    _reveal(
                      SizedBox(
                        height: 58,
                        child: FilledButton(
                          onPressed: _submitting ? null : _submit,
                          // 主按钮的填充面就用品牌那一个：工作区根（`cue/` 之外）的
                          // `docs/brand-palink.md` 里，token 表那行写的是
                          // `| Primary | #5E8F7A | #6FA58D | primary |`——Primary 落到的角色就是
                          // `primary`；Logo 三色那张表又限定青松绿「只在按钮/选中/状态上出现」。
                          // 这颗 CTA 正是那句话说的那个"按钮"位。
                          // 不用 `inverseSurface`：那是 M3 也拿去铺 SnackBar/Tooltip 的反色角色，
                          // 而且它会让默认深色档的主按钮变成米白面，第一眼和改造前不是一个界面。
                          // 文字吃这对角色里的前景 `onPrimary`，按同一份契约的落地约定 1
                          // 「彩色上不用白字」：实测浅 4.95:1、深 6.48:1，过 AA。
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            disabledBackgroundColor: colors.primary.withValues(
                              // 0.56 时深色档的禁用面混出来是 #466456，墨黑标签只剩 2.80:1；
                              // WCAG 豁免非活动控件，但"提交中"是每次登录都会路过的一帧，
                              // 不该糊。0.85 让两档的标签都回到 4.5 以上（浅 6.12、深 4.98）。
                              alpha: 0.85,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              AnimatedSwitcher(
                                duration: reduceMotion
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                child: _submitting
                                    ? Row(
                                        key: const ValueKey('submitting'),
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              // 转圈铺在按钮面上，跟那颗面吃同一对角色（不留半个
                                              // inverse 残影）。
                                              color: colors.onPrimary,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(l10n.loginSubmitting),
                                        ],
                                      )
                                    : Text(
                                        l10n.loginSubmit,
                                        key: const ValueKey('ready'),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                              ),
                              if (!_submitting)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    margin: const EdgeInsets.only(right: 10),
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    // 角块吃 primary，它上面的箭头就吃这对角色里
                                    // 负责前景的那一个（theme.dart 里写明：中调彩色铺底配深墨字）。
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      color: colors.onPrimary,
                                      size: 20,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      240,
                    ),
                    const SizedBox(height: 22),
                    _reveal(
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              l10n.loginFooter,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      280,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = ref.watch(localeProvider);
    final media = MediaQuery.of(context);
    final safeTop = media.viewPadding.top;
    final safeBottom = media.viewPadding.bottom;
    final colors = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        // 系统栏那两档跟着界面档位走：hero 现在是 `surface`（浅色档是米白），
        // 再固定给一套浅色图标，浅色手机上状态栏那几个字就白底白字看不见了。
        statusBarIconBrightness: brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: brightness == Brightness.dark
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor: colors.surface,
        systemNavigationBarIconBrightness: brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: colors.surface,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final heroContentHeight = (constraints.maxHeight * 0.37).clamp(
              250.0,
              330.0,
            );
            final heroHeight = safeTop + heroContentHeight;
            return Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: heroHeight,
                  child: ColoredBox(color: colors.surface),
                ),
                SafeArea(
                  top: false,
                  child: CustomScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverToBoxAdapter(
                        child: _hero(l10n, locale, heroHeight),
                      ),
                      // 不用 SliverFillRemaining(hasScrollBody: false)：它把这一段的高度钉在
                      // 「剩余视口与子件固有高度里较大的那个」上，而表单那个 Column 自己不会滚，
                      // 英文文案在矮画布上就溢出（app_test 里「英文登录页在默认的短画布上…」盯着它）。
                      // 现在按内容定高，多出来的一段由外层这个唯一的 CustomScrollView 滚。
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: safeBottom),
                          child: _formPanel(l10n),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
