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

/// 日历弹窗「当天有记录圆点」的数据查询与会话隔离缓存扩展。
extension CalendarRecordedDatesActions on BodyTraceController {
  /// 同步提取当前内存已掌握的有饮食记录（或餐照）的业务日期集合，供日历首帧零延迟渲染圆点。
  Set<String> peekRecordedMealDates() {
    final s = _data;
    if (s.mode == AppSessionMode.demo) {
      return {
        for (final entry in _demoDays.entries)
          if (_summaryHasAnyRecord(entry.value)) entry.key,
        for (final photo in s.pendingPhotos) photo.slot.date,
      };
    }
    final dates = <String>{};
    final cache = _mealRecordedDatesCache;
    if (cache != null && _matchesMealDatesCache(cache, s)) {
      dates.addAll(cache.dates);
    }
    for (final meal in s.recentMeals) {
      dates.add(meal.date);
    }
    for (final photo in s.pendingPhotos) {
      dates.add(photo.slot.date);
    }
    final summary = s.summary;
    if (summary != null) {
      if (_summaryHasAnyRecord(summary)) {
        dates.add(summary.date);
      } else {
        // 当日条目与餐照均已清空时立即擦除旧缓存中的当日标记。
        final hasPendingForDay = s.pendingPhotos.any(
          (p) => p.slot.date == summary.date,
        );
        if (!hasPendingForDay) dates.remove(summary.date);
      }
    }
    return dates;
  }

  /// 异步补齐近 [days] 天（默认 180 天，服务端上限）有饮食记录的业务日期集合；
  /// 在离线或网络抖动时静默降级为 [peekRecordedMealDates]，绝不阻断选日流程。
  Future<Set<String>> loadRecordedMealDates({int days = 180}) async {
    final s = _data;
    if (s.mode != AppSessionMode.live) {
      return peekRecordedMealDates();
    }
    final existing = _mealRecordedDatesCache;
    if (existing != null && _matchesMealDatesCache(existing, s)) {
      return peekRecordedMealDates();
    }
    final clampedDays = days.clamp(7, 180);
    final epoch = _sessionEpoch;
    final clearEpoch = _dataClearEpoch;
    final rev = s.trendsRevision;
    final userId = s.user?.id;
    final baseUrl = s.baseUrl;
    final today = s.today;
    try {
      final response = await _repo.getTrends(days: clampedDays);
      if (!_currentSession(epoch) ||
          _dataClearEpoch != clearEpoch ||
          _data.trendsRevision != rev ||
          _data.today != today) {
        return peekRecordedMealDates();
      }
      final fetched = <String>{
        for (final p in response.trends)
          if (p.hasMealEntries) p.date,
      };
      _mealRecordedDatesCache = (
        mode: AppSessionMode.live,
        userId: userId,
        baseUrl: baseUrl,
        sessionEpoch: epoch,
        dataClearEpoch: clearEpoch,
        today: today,
        trendsRevision: rev,
        dates: fetched,
      );
    } catch (_) {
      // 网络异常或离线态静默回退到本地已知日期。
    }
    return peekRecordedMealDates();
  }

  /// 同步提取当前内存已掌握的指定身体指标 [kind] 有记录日期集合。
  Set<String> peekRecordedMeasurementDates(MeasurementKind kind) {
    final s = _data;
    if (s.mode == AppSessionMode.demo) {
      return {
        for (final entry in _demoMeasurements)
          if (entry.kind == kind) entry.date,
      };
    }
    final dates = <String>{};
    final cache = _measurementRecordedDatesCache;
    if (cache != null && _matchesMeasurementDatesCache(cache, s)) {
      dates.addAll(cache.byKind[kind] ?? const <String>{});
    }
    final dash = s.measurements;
    if (dash != null) {
      for (final entry in dash.entries) {
        if (entry.kind == kind) dates.add(entry.date);
      }
      final latest = dash.latestFor(kind);
      if (latest != null) dates.add(latest.date);
      final prev = dash.previousFor(kind);
      if (prev != null) dates.add(prev.date);
    }
    return dates;
  }

  /// 异步补齐全部历史（`range=all`）中指定身体指标 [kind] 的测量记录日期；
  /// 若当前已在 `all` 窗口、处于演示模式或缓存命中则零网络开销。
  Future<Set<String>> loadRecordedMeasurementDates(MeasurementKind kind) async {
    final s = _data;
    if (s.mode != AppSessionMode.live || s.measurementRange == 'all') {
      return peekRecordedMeasurementDates(kind);
    }
    final existing = _measurementRecordedDatesCache;
    if (existing != null && _matchesMeasurementDatesCache(existing, s)) {
      return peekRecordedMeasurementDates(kind);
    }
    final epoch = _sessionEpoch;
    final clearEpoch = _dataClearEpoch;
    final userId = s.user?.id;
    final baseUrl = s.baseUrl;
    final today = s.today;
    final snapshotRef = s.measurements;
    try {
      final allDash = await _repo.getMeasurements(range: 'all');
      if (!_currentSession(epoch) ||
          _dataClearEpoch != clearEpoch ||
          !identical(_data.measurements, snapshotRef)) {
        return peekRecordedMeasurementDates(kind);
      }
      final byKind = <MeasurementKind, Set<String>>{
        for (final k in MeasurementKind.values) k: <String>{},
      };
      for (final entry in allDash.entries) {
        byKind[entry.kind]!.add(entry.date);
      }
      for (final k in MeasurementKind.values) {
        final latest = allDash.latestFor(k);
        if (latest != null) byKind[k]!.add(latest.date);
        final prev = allDash.previousFor(k);
        if (prev != null) byKind[k]!.add(prev.date);
      }
      _measurementRecordedDatesCache = (
        mode: AppSessionMode.live,
        userId: userId,
        baseUrl: baseUrl,
        sessionEpoch: epoch,
        dataClearEpoch: clearEpoch,
        today: today,
        source: snapshotRef,
        byKind: byKind,
      );
    } catch (_) {
      // 网络异常时静默保留当前窗口已加载记录日期。
    }
    return peekRecordedMeasurementDates(kind);
  }

  bool _summaryHasAnyRecord(DailySummary summary) =>
      summary.allEntries.isNotEmpty ||
      summary.byMeal.any((group) => group.photos.isNotEmpty);

  bool _matchesMealDatesCache(
    ({
      AppSessionMode mode,
      String? userId,
      String baseUrl,
      int sessionEpoch,
      int dataClearEpoch,
      String today,
      int trendsRevision,
      Set<String> dates,
    })
    cache,
    BodyTraceState s,
  ) =>
      cache.mode == s.mode &&
      cache.userId == s.user?.id &&
      cache.baseUrl == s.baseUrl &&
      cache.sessionEpoch == _sessionEpoch &&
      cache.dataClearEpoch == _dataClearEpoch &&
      cache.today == s.today &&
      cache.trendsRevision == s.trendsRevision;

  bool _matchesMeasurementDatesCache(
    ({
      AppSessionMode mode,
      String? userId,
      String baseUrl,
      int sessionEpoch,
      int dataClearEpoch,
      String today,
      MeasurementDashboard? source,
      Map<MeasurementKind, Set<String>> byKind,
    })
    cache,
    BodyTraceState s,
  ) =>
      cache.mode == s.mode &&
      cache.userId == s.user?.id &&
      cache.baseUrl == s.baseUrl &&
      cache.sessionEpoch == _sessionEpoch &&
      cache.dataClearEpoch == _dataClearEpoch &&
      cache.today == s.today &&
      identical(cache.source, s.measurements);
}
