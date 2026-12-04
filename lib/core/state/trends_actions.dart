part of 'app_state.dart';

typedef TrendOwner = (AppSessionMode, String?, String, int);
final trendQueryProvider = Provider.autoDispose.family((ref, int days) {
  final ctrl = ref.watch(bodyTraceControllerProvider.notifier);
  final owner = ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (s.mode, s.user?.id, s.baseUrl, ctrl.sessionGeneration),
    ),
  );
  return (days, owner);
});

// 账号与周期分别缓存，离开趋势页后释放；当前周期的数据变更会使旧回包失效。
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

extension TrendDayActions on BodyTraceController {
  Future<void> refreshTrendDay() async {
    if (_data.today == BizDate.today()) return;
    if (!_data.isDemo) {
      await refreshAll();
      return;
    }
    final day = BizDate.today();
    final items = _data.supplements!.supplements;
    _data = _data.copyWith(
      today: day,
      supplements: _demoSupplementDashboard(_data.selectedDate, day, items),
    );
  }
}
