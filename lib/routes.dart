import 'package:go_router/go_router.dart';

import 'pages/agent/agent_detail_page.dart';
import 'pages/auth/login_page.dart';
import 'pages/chat/chat_page.dart';
import 'pages/contacts/contacts_page.dart';
import 'pages/conversation/conversation_list_page.dart';
import 'pages/profile/profile_page.dart';
import 'pages/profile/settings_page.dart';
import 'pages/shell/home_page.dart';
import 'pages/tokens/tokens_stats_page.dart';

/// 路由 path 的唯一表，跳转只引用这里的常量。
abstract final class RoutePath {
  static const login = '/login';
  static const chat = '/chat';
  static const agents = '/agents';
  static const agentDetail = '/agent-detail';
  static const contacts = '/contacts';
  static const tokens = '/tokens';
  static const profile = '/profile';
  static const settings = '/settings';
}

/// 建路由。[initialLocation] 由 `main.dart` 按本地有没有 token 决定：有就进首页，没有就进登录页。
GoRouter createAppRouter({String initialLocation = RoutePath.agents}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: RoutePath.login,
        builder: (context, state) => const LoginPage(),
      ),
      // 会话页在 ShellRoute 之外：整屏覆盖，不带底部导航。只带 agentId，会话由页面自己 open。
      GoRoute(
        path: RoutePath.chat,
        builder: (context, state) => ChatPage(agentId: state.extra as int),
      ),
      // 详情页也在 shell 之外，只读。入口本轮刻意不接（spec §5：③ 的"点头像进详情"负责），
      // 这一支先把 extra→agentId 的接线钉住，③ 只需 context.push(RoutePath.agentDetail, extra: id)。
      GoRoute(
        path: RoutePath.agentDetail,
        builder: (context, state) =>
            AgentDetailPage(agentId: state.extra as int),
      ),
      // 设置页在 shell 之外：从"我的"推进去，返回时回到原 tab。
      GoRoute(
        path: RoutePath.settings,
        builder: (context, state) => const SettingsPage(),
      ),
      // branch 顺序 = 底部导航 tab 顺序（home_page.dart）：goBranch(index) 按这一列下标跳。
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePath.agents,
                builder: (context, state) => const ConversationListPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePath.contacts,
                builder: (context, state) => const ContactsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePath.tokens,
                builder: (context, state) => const TokensStatsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePath.profile,
                builder: (context, state) => const ProfilePage(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
