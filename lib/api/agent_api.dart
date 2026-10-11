import '../models/agent.dart';
import '../network/http.dart';

/// `/agent` 端点：当前登录用户名下的智能体。身份由后端从会话取，这里不传 userId。
class AgentApi {
  const AgentApi(this._http);

  final Http _http;

  /// 与后端 `PageLimit.MAX_SIZE` 同值：一页取满，正常一人名下的量一次就够。
  static const _pageSize = 100;

  /// 翻页次数保险上限，防止后端 total 异常时把请求打不完。
  static const _maxPages = 20;

  /// 取本人全部智能体（后端是翻页接口，这里按 total 把后续页补齐，对上层只给整份列表）。
  ///
  /// 列表按 id 倒序，新建在前。新增/删除后的更新走下拉刷新，将来接推送再改成增量。
  Future<List<Agent>> listAll() async {
    final all = <Agent>[];
    var current = 1;
    while (current <= _maxPages) {
      final page = await _page(current);
      all.addAll(page.records);
      if (page.records.isEmpty || all.length >= page.total) break;
      current++;
    }
    return all;
  }

  /// 单个智能体的档案（详情页）。不进列表缓存——列表里可能没有这一条，
  /// 而归属由后端按登录态收口：不存在、已删除、属于别人，一律 404。
  Future<Agent> detail(int id) => _http.get<Agent>(
    '/agent/$id',
    decode: (data) => Agent.fromJson((data as Map).cast<String, dynamic>()),
  );

  Future<_Page> _page(int current) => _http.get(
    '/agent/page',
    query: {'current': current, 'size': _pageSize},
    decode: (data) => _Page(
      records: (data['records'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(Agent.fromJson)
          .toList(),
      total: (data['total'] as num?)?.toInt() ?? 0,
    ),
  );
}

/// MyBatis-Plus `IPage` 在响应里的两个字段：这一页的内容与总条数。
class _Page {
  const _Page({required this.records, required this.total});

  final List<Agent> records;
  final int total;
}
