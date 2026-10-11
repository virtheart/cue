import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/agent.dart';
import 'app_providers.dart';

/// 本人智能体列表（进首页时拉一次）。
///
/// `AgentApi.listAll()` 已经把翻页收在里面，所以这里就是一份完整列表，界面不必关心 total。
/// 更新走下拉刷新（`ref.refresh(agentListProvider.future)`）；将来有推送通道时改成按事件增量合并，
/// 而不是加定时轮询——分页和"能不能及时看到新内容"是两件事。
final agentListProvider = FutureProvider<List<Agent>>(
  (ref) => ref.watch(agentApiProvider).listAll(),
);

/// 单个智能体的档案（详情页）。family 参数是 agentId，key 变了就是换一个人重取。
///
/// autoDispose：离开就丢、回来重取——这四个值 Agent 自己可能刚改过（授权卡那条路），
/// 详情页留着旧的一份反而是在报旧账（与 usageStatsProvider 同一口径）。
///
/// `retry: null` 关掉 riverpod 的默认重试，只关这一族：详情页最常见的失败是 404
/// （不存在 / 已删除 / 不在你名下，后端一律收成 404），那是终态，重试对它没有意义。
/// 默认那套（`ProviderContainer.defaultRetry`：200ms 起翻倍、最多 10 次）会把一次 404
/// 打成 11 次请求，而且每次重试都 `invalidateSelf` 把状态退回"带着错误的 loading"，
/// 屏幕上就是"这一页没有这个智能体"和转圈交替闪半分钟（用例钉住次数：只发一次）。
/// 别的 provider 不动——列表与聊天的失败多半是暂时的，那套默认值在那儿是对的。
/// 失败面分两支（见 `agent_detail_page.dart` 里 `if (!notFound)` 那一句）：404 是终态，只给
/// "这一页没有这个智能体"那句话、不给按钮——重试对一个已经判了终态的 404 没有意义；其余失败才
/// 给"点一次再取一次"那个按钮，它走 `ref.invalidate`。这里关掉的是"失败了它自己再试"，
/// 手动那一下本来就是有意为之。
final agentDetailProvider = FutureProvider.family.autoDispose<Agent, int>(
  (ref, agentId) => ref.watch(agentApiProvider).detail(agentId),
  retry: (_, _) => null,
);
