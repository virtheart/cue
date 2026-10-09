import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;

import '../models/usage_stats.dart';
import 'app_providers.dart';

/// Tokens 页当前选中的统计范围。切档即换 key 重取，见 [usageStatsProvider]。
final usageRangeProvider = StateProvider<UsageRange>((ref) => UsageRange.today);

/// 按范围取用量聚合；family 参数是范围本身，切档就是换一个 provider 重拉。
///
/// autoDispose：这份数据只有 Tokens 页在看，离开再回来重取一次，
/// 期间 Agent 烧掉的量才看得到（与 conversationOfAgentProvider 同一口径）。
final usageStatsProvider = FutureProvider.family
    .autoDispose<UsageStats, UsageRange>(
      (ref, range) => ref.watch(usageApiProvider).tokens(range),
    );
