import '../models/usage_stats.dart';
import '../network/http.dart';

/// `/usage/tokens` 端点：当前登录用户的 token 用量聚合。身份由后端从会话取，这里不传 userId。
class UsageApi {
  const UsageApi(this._http);

  final Http _http;

  /// 按范围取聚合结果。range 必传：后端对少传的请求按 400 拒，
  /// 静默兜成某个范围只会让端上的坏请求看起来"一直在正常工作"。
  Future<UsageStats> tokens(UsageRange range) => _http.get(
    '/usage/tokens',
    query: {'range': range.wire},
    decode: (data) => UsageStats.fromJson(data as Map<String, dynamic>),
  );
}
