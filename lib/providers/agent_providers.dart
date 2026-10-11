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
final agentDetailProvider = FutureProvider.family.autoDispose<Agent, int>(
  (ref, agentId) => ref.watch(agentApiProvider).detail(agentId),
);
