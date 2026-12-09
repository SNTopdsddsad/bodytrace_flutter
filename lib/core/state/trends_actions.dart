/// 饮食营养趋势（`GET /api/v1/trends`）按账号会话与统计周期自动缓存及写后失效 Provider。
///
/// 通过绑定 `sessionEpoch` 与 `trendsRevision`，保证切号立即隔离、离开趋势页自动释放（`autoDispose`），
/// 且任何记餐、改克数、删餐或清空记录都会自动使旧趋势回包失效重拉。
part of 'app_state.dart';

/// 饮食趋势缓存归属签名：`(会话模式, 用户ID, 服务端地址, 会话代数)`。
typedef TrendOwner = (AppSessionMode, String?, String, int);

/// 按统计天数 [days] 派生带账号会话归属签名的趋势查询键 Provider。
final trendQueryProvider = Provider.autoDispose.family((ref, int days) {
  final owner = ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (s.mode, s.user?.id, s.baseUrl, s.sessionEpoch),
    ),
  );
  return (days, owner);
});

/// 按 `(统计天数, 账号归属)` 拉取近 N 天热量与营养素摄入趋势序列（缺失记录以 `hasRecords: false` 标识）。
final dietTrendsProvider = FutureProvider.autoDispose
    .family<DietTrendsResponse, (int, TrendOwner)>((ref, query) {
      final (days, owner) = query;
      final ctrl = ref.read(bodyTraceControllerProvider.notifier);
      final current = ref.watch(trendQueryProvider(days));
      ref.watch(
        bodyTraceControllerProvider.select(
          (s) => (s.today, s.trendsRevision, s.goals.calories),
        ),
      );
      if (current != query) throw const ApiException(message: '账号已切换。');
      if (owner.$1 == AppSessionMode.demo) {
        final dates = windowDates(BizDate.today(), days);
        return DietTrendsResponse(days, [
          for (final date in dates)
            TrendPoint(
              date,
              ctrl._demoDays[date]?.totals ?? MacroTotals.zero,
              ctrl._demoDays[date]?.allEntries.isNotEmpty ?? false,
              ctrl._data.goals.calories.toDouble(),
            ),
        ]);
      }
      if (owner.$1 != AppSessionMode.live) {
        throw const ApiException(message: '请先登录。');
      }
      return ctrl._repo.getTrends(days: days);
    });
