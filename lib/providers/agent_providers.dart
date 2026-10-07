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
