import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:palink/api/user_api.dart';
import 'package:palink/config/theme.dart';
import 'package:palink/l10n/app_localizations.dart';
import 'package:palink/models/user.dart';
import 'package:palink/pages/profile/profile_page.dart';
import 'package:palink/pages/profile/settings_page.dart';
import 'package:palink/providers/app_providers.dart';
import 'package:palink/routes.dart';
import 'package:palink/widgets/app_avatar.dart';

// 我的页重排后的形状：英雄区（头像+昵称+相机角标）、一张四行资料卡、设置行与页脚版本。
// 换头像那条链的完整覆盖仍在 app_test.dart（请求顺序/失败分支/重入），这里只钉新布局。

/// 用户接口替身：`GET /user/profile` 回这一份，不发真请求。
class _FakeUserApi implements UserApi {
  _FakeUserApi(this._user);

  final User _user;

  @override
  Future<User> profile() async => _user;

  @override
  Future<User> updateProfile({required String avatarKey}) =>
      throw UnimplementedError('本文件不点进上传那一段');
}

final _testerUser = User(
  id: 19,
  username: 'tester',
  nickname: '晨晨',
  email: 'tester@example.com',
  phone: '13800000000',
  lastLoginTime: DateTime(2026, 10, 9, 8, 30),
);

GoRouter _router() => GoRouter(
  initialLocation: RoutePath.profile,
  routes: [
    GoRoute(
      path: RoutePath.profile,
      builder: (context, state) => const Scaffold(body: ProfilePage()),
    ),
    // 设置页用真件：这一格验的正是"点设置行真的推进去"。
    GoRoute(
      path: RoutePath.settings,
      builder: (context, state) => const SettingsPage(),
    ),
  ],
);

Widget _host({UserApi? userApi, bool loggedIn = true}) => ProviderScope(
  overrides: [
    if (loggedIn) storedTokenProvider.overrideWithValue('t0kEN'),
    userApiProvider.overrideWithValue(userApi ?? _FakeUserApi(_testerUser)),
    // 版本走包信息插件，测试里没有它；给一个能读的定值。
    appVersionProvider.overrideWith((ref) async => '9.9.9+42'),
  ],
  child: MaterialApp.router(
    theme: buildAppTheme(),
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: _router(),
  ),
);

void main() {
  testWidgets('英雄区：昵称、@用户名与相机角标都在，整块是"头像"语义', (tester) async {
    // 真机比例（360×800）：英雄区与卡片在这个宽度里排得下、不溢出。
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    // 英雄区标题是昵称；资料卡用户名行也有一份 @用户名，所以这里按两处色。
    expect(find.text('晨晨'), findsOneWidget);
    expect(find.text('@tester'), findsNWidgets(2));
    // 相机角标替代了原来悬在行尾的相机图标：现在收在头像右下角。
    expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
    expect(find.byType(AppAvatar), findsOneWidget);
    expect(tester.getSize(find.byType(AppAvatar)), const Size(96, 96));
    // 读屏仍把这一块报成"头像"（点它是去管头像）。英雄区的 Semantics 节点会把
    // 子件文字并进 label（'头像\n晨晨\n@tester'），所以这里用正则匹配开头。
    expect(find.bySemanticsLabel(RegExp('^头像')), findsOneWidget);
    expect(tester.takeException(), isNull);

    handle.dispose();
  });

  testWidgets('动效：默认错峰入场；系统开了"减弱动态效果"就一步到位', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    // 英雄区 + 两张卡各一段 flutter_animate 的淡入上滑。
    expect(find.byType(Animate), findsNWidgets(3));

    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(find.byType(Animate), findsNothing);
    // 内容照旧在，只是不滑不淡。
    expect(find.text('晨晨'), findsOneWidget);
  });

  testWidgets('昵称缺省时英雄区标题退回用户名', (tester) async {
    final user = User(id: 19, username: 'tester');
    await tester.pumpWidget(_host(userApi: _FakeUserApi(user)));
    await tester.pumpAndSettle();

    // 这里是英雄区标题那颗 'tester'，不是 '@tester'。
    expect(find.text('tester'), findsOneWidget);
    expect(find.text('@tester'), findsNWidgets(2));
  });

  testWidgets('点头像进换头像流程：抽屉两个入口都在，点遮罩取消不报错', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppAvatar).first);
    await tester.pumpAndSettle();
    expect(find.text('从相册选择'), findsOneWidget);
    expect(find.text('拍照'), findsOneWidget);

    // 抽屉左上角之外只有遮罩：点它就是把抽屉关掉，谁都不选。
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('资料卡四行都在，昵称不再是其中一行', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('邮箱'), findsOneWidget);
    expect(find.text('手机号'), findsOneWidget);
    expect(find.text('最近登录'), findsOneWidget);
    expect(find.text('tester@example.com'), findsOneWidget);
    expect(find.text('13800000000'), findsOneWidget);
    // 最后登录走 formatDateTime 的口径。
    expect(find.text('2026-10-09 08:30'), findsOneWidget);
    // 昵称是英雄区的标题，不再占一行：字面上不该出现在资料卡里。
    expect(find.text('昵称'), findsNothing);
  });

  testWidgets('设置行仍在、整行 44 高可点，点了进设置页', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    final entry = find.text('设置');
    expect(entry, findsOneWidget);
    expect(
      tester
          .getSize(find.ancestor(of: entry, matching: find.byType(InkWell)))
          .height,
      44,
    );

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('主题'), findsOneWidget);
    expect(find.text('退出登录'), findsOneWidget);
  });

  testWidgets('版本号是底部居中的一行小字', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    final version = find.text('版本 9.9.9+42');
    expect(version, findsOneWidget);
    final style = tester.widget<Text>(version).style!;
    expect(style.fontSize, 12);
    expect(
      style.color,
      Theme.of(tester.element(find.byType(ProfilePage)))
          .colorScheme
          .onSurfaceVariant,
    );
    // 居中：文字块的横向中点就是页面内容区的横向中点。
    final page = tester.getRect(find.byType(ProfilePage));
    expect(tester.getRect(version).center.dx, closeTo(page.center.dx, 0.5));
  });

  testWidgets('未登录仍是"未登录"一句，不摆英雄区与资料卡，设置入口还在', (tester) async {
    await tester.pumpWidget(_host(loggedIn: false));
    await tester.pumpAndSettle();

    expect(find.text('未登录'), findsOneWidget);
    expect(find.byType(AppAvatar), findsNothing);
    expect(find.text('用户名'), findsNothing);
    expect(find.text('设置'), findsOneWidget);
  });
}
