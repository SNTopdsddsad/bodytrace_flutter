/// 离线账号快照落盘队列、业务跨日同步（`BizDate` UTC+8）、全量刷新与切换日期动作。
///
/// 通过单向队列 [_queueSnapshot] 串行化磁盘快照读写，剥离带签名的临时照片 URL，
/// 并通过 `_dayLoad`、`_fullLoad` 与 `_mealWriteRevision` 防止慢回包覆盖新写入数据。
part of 'app_state.dart';

/// 离线快照与每日面板同步内部实现扩展。
extension SnapshotSyncActions on BodyTraceController {
  /// 将离线快照磁盘操作排入串行队列，保证落盘与清理严格按提交顺序完成。
  Future<T> _queueSnapshot<T>(Future<T> Function() operation) async {
    final previous = _snapshotQueue;
    final done = Completer<void>();
    _snapshotQueue = done.future;
    try {
      if (previous != null) await previous;
      return await operation();
    } finally {
      if (identical(_snapshotQueue, done.future)) {
        _snapshotQueue = null;
      }
      if (!done.isCompleted) done.complete();
    }
  }

  /// 发射离线缓存回退或弱网同步失败的一次性轻量提示。
  void _emitOfflineNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    _data = _data.copyWith(
      offlineNotice: OfflineNotice(
        id: ++_offlineNoticeId,
        message: message,
        isError: isError,
      ),
    );
  }

  /// 在离线缓存态下仅更新内存中的按日摘要与补剂快照（不覆盖磁盘完整快照）。
  void _updateMemorySnapshotDay({
    DailySummary? summary,
    SupplementDashboard? supplements,
  }) {
    final current = _snapshot;
    if (current == null || _data.mode != AppSessionMode.live) return;
    final user = _data.user;
    if (user == null ||
        current.user.id != user.id ||
        current.origin != normalizeSnapshotOrigin(_data.baseUrl)) {
      return;
    }
    final nextSummaries = Map<String, DailySummary>.of(current.summariesByDate);
    if (summary != null && summary.date.isNotEmpty) {
      nextSummaries[summary.date] = AccountSnapshot.stripSummaryPhotoUrls(
        summary,
      );
    }
    final nextSupplements = Map<String, SupplementDashboard>.of(
      current.supplementsByDate,
    );
    if (supplements != null && supplements.date.isNotEmpty) {
      nextSupplements[supplements.date] = supplements;
    }
    _snapshot = current.copyWith(
      today: _data.today,
      summariesByDate: nextSummaries,
      supplementsByDate: nextSupplements,
    );
  }

  /// 后台食物库静默预热完成后仅同步至内存快照，减少无谓磁盘写入。
  void _updateMemorySnapshotFoods() {
    final current = _snapshot;
    if (current == null || _data.mode != AppSessionMode.live) return;
    final user = _data.user;
    if (user == null ||
        current.user.id != user.id ||
        current.origin != normalizeSnapshotOrigin(_data.baseUrl)) {
      return;
    }
    _snapshot = current.copyWith(
      foods: _data.foods,
      recentFoods: _data.recentFoods,
      foodsLoaded: _data.foodsLoaded,
    );
  }

  /// 将当前已验证在线账号的多日摘要、补剂、身体指标、目标与食物库持久化至本机快照。
  ///
  /// 当存在未冲刷的延迟删除或清空进行中时跳过落盘，避免将未提交的乐观删除态固化到磁盘。
  Future<void> _persistSnapshot({
    DailySummary? summaryOverride,
    SupplementDashboard? supplementsOverride,
  }) async {
    if (!mounted ||
        _data.mode != AppSessionMode.live ||
        _data.isOfflineCached ||
        _clearingRecords ||
        _pendingMealDelete != null ||
        _pendingMeasurementDelete != null) {
      return;
    }
    final user = _data.user;
    if (user == null || user.id.trim().isEmpty) return;
    final epoch = _sessionEpoch;
    final origin = normalizeSnapshotOrigin(_data.baseUrl);
    final previous =
        (_snapshot != null &&
            _snapshot!.origin == origin &&
            _snapshot!.user.id == user.id)
        ? _snapshot
        : null;

    final nextSummaries = Map<String, DailySummary>.of(
      previous?.summariesByDate ?? const {},
    );
    final summary = summaryOverride ?? _data.summary;
    if (summary != null && summary.date.isNotEmpty) {
      // 落盘前剥离临时签名 URL，防止过期签名链接被离线快照长期持有。
      nextSummaries[summary.date] = AccountSnapshot.stripSummaryPhotoUrls(
        summary,
      );
    }

    final nextSupplements = Map<String, SupplementDashboard>.of(
      previous?.supplementsByDate ?? const {},
    );
    final supplements = supplementsOverride ?? _data.supplements;
    if (supplements != null && supplements.date.isNotEmpty) {
      nextSupplements[supplements.date] = supplements;
    }

    final nextSnapshot = AccountSnapshot(
      origin: origin,
      user: user,
      today: _data.today,
      savedAtUtc: DateTime.now().toUtc().toIso8601String(),
      summariesByDate: nextSummaries,
      supplementsByDate: nextSupplements,
      goals: _data.goals,
      profile: _data.profile,
      measurements: _data.measurements ?? previous?.measurements,
      foods: _data.foodsLoaded
          ? _data.foods
          : (previous?.foods ?? _data.foods),
      recentFoods: _data.foodsLoaded || _data.recentFoods.isNotEmpty
          ? _data.recentFoods
          : (previous?.recentFoods ?? const []),
      foodsLoaded: _data.foodsLoaded || (previous?.foodsLoaded ?? false),
    );
    _snapshot = nextSnapshot;

    await _queueSnapshot(() async {
      if (!_currentSession(epoch)) return;
      await _snapshotCache.write(origin, user.id, nextSnapshot);
    }).catchError((Object _) {});
  }

  /// 清除账号冷静期自动恢复的一次性欢迎提示。
  void _clearAccountRestoredNoticeImpl() {
    if (!mounted || _data.accountRestoredNotice == null) return;
    _data = _data.copyWith(accountRestoredNotice: null);
  }

  /// 读取并原子清空账号冷静期自动恢复提示。
  String? _consumeAccountRestoredNoticeImpl() {
    final notice = _data.accountRestoredNotice;
    if (notice == null || notice.isEmpty) return null;
    clearAccountRestoredNotice();
    return notice;
  }

  /// 检测 `BizDate`（`Asia/Shanghai`）跨零点变更并自动同步最新业务今日。
  Future<void> _syncTodayIfChangedImpl({
    String? nowToday,
    bool Function()? followToday,
  }) async {
    final previousToday = _data.today;
    final localToday = nowToday ?? BizDate.today();
    if (!_data.isAuthenticated || localToday == previousToday) return;

    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (_data.isDemo) {
      final items = _data.supplements!.supplements;
      _data = _data.copyWith(
        today: localToday,
        supplements: _demoSupplementDashboard(
          _data.selectedDate,
          localToday,
          items,
        ),
      );
    } else {
      // 本机时钟仅作为跨日探测触发器，真实业务日期以服务端返回为准。
      await refreshAll();
    }
    if (_currentDay(session, day) &&
        _data.today != previousToday &&
        _data.selectedDate == previousToday &&
        (followToday?.call() ?? true)) {
      await selectDate(_data.today);
    }
  }

  /// 刷新当前选中日期及全量核心面板；若当前处于离线缓存态则优先尝试重连验签。
  Future<void> _refreshAllImpl() async {
    if (_data.mode != AppSessionMode.live) return;
    if (_data.isOfflineCached && !_reconnecting) {
      await reconnectSession();
      return;
    }
    await _refreshAllInternal(suppressErrorOnOfflineCache: false);
  }

  /// 并发拉取饮食摘要、身体指标、补剂面板、目标与个人资料，并校验版本计数防止旧回包倒灌。
  Future<bool> _refreshAllInternal({
    required bool suppressErrorOnOfflineCache,
  }) async {
    if (_data.mode != AppSessionMode.live) return false;

    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (_data.mode != AppSessionMode.live) return false;
    }
    if (hasPendingMeasurementDeletion) {
      await flushPendingMeasurementDeletion();
      if (_data.mode != AppSessionMode.live) return false;
    }

    final session = _sessionEpoch;
    final load = ++_dayLoad;
    final fullLoad = ++_fullLoad;
    final mealRevision = _mealWriteRevision;
    final priorSupplements = _data.supplements;
    final range = _data.measurementRange;
    _data = _data.copyWith(busy: true, errorMessage: null);
    final history = loadRecentMeals();
    try {
      final date = _data.selectedDate;
      final results = await Future.wait<dynamic>([
        _repo.getSummary(date),
        _repo.getMeasurements(range: range),
        _repo.getSupplements(date),
        _repo.getGoals(),
        _repo.getProfile(),
      ]);
      if (!_currentSession(session) || fullLoad != _fullLoad) return false;
      final measurements = results[1] as MeasurementDashboard;
      // 若拉取期间发生了记餐或补剂写入，则保留本地更新后的最新面板，拒绝慢 GET 覆盖。
      final nextSummary = load == _dayLoad && mealRevision == _mealWriteRevision
          ? results[0] as DailySummary
          : _data.summary;
      final nextSupplements =
          load == _dayLoad && identical(_data.supplements, priorSupplements)
          ? results[2] as SupplementDashboard
          : _data.supplements;
      final nextProfile = results[4] as UserProfile;
      _data = _data.copyWith(
        summary: nextSummary,
        measurements: measurements,
        supplements: nextSupplements,
        goals: results[3] as DailyGoals,
        profile: nextProfile,
        today: measurements.today.isNotEmpty ? measurements.today : _data.today,
        isOfflineCached: false,
        hasSavedSession: false,
        busy: load == _dayLoad ? false : _data.busy,
      );
      if (_pendingRestorationCheckOnFreshLogin) {
        _pendingRestorationCheckOnFreshLogin = false;
        _maybeEmitAccountRestoredNotice(
          userId: _data.user?.id,
          deletionRestoredAt: nextProfile.deletionRestoredAt,
        );
      }
      await _persistSnapshot(
        summaryOverride: nextSummary,
        supplementsOverride: nextSupplements,
      );
      unawaited(_prewarmFoodsIfNeeded(session));
      return true;
    } catch (error) {
      if (!_currentSession(session) || load != _dayLoad) return false;
      if (suppressErrorOnOfflineCache) {
        _data = _data.copyWith(
          busy: false,
          isOfflineCached: true,
          errorMessage: null,
        );
      } else {
        _data = _data.copyWith(busy: false, errorMessage: _err(error));
      }
      return false;
    } finally {
      await history;
    }
  }

  /// 首屏刷新成功后在微任务中低优先级静默预热个人食物库，不阻塞主链路亦不上抛错误。
  Future<void> _prewarmFoodsIfNeeded(int session) async {
    if (!_currentSession(session) ||
        _data.mode != AppSessionMode.live ||
        _data.foodsLoaded ||
        _foodsPrewarming) {
      return;
    }
    _foodsPrewarming = true;
    try {
      await Future<void>.microtask(() async {
        if (!_currentSession(session) || _data.foodsLoaded) return;
        await loadFoods(persistToDisk: false);
      });
    } catch (_) {
      // 静默预热失败不影响后续打开食物查询面板时的按需加载。
    } finally {
      if (_currentSession(session)) {
        _foodsPrewarming = false;
      }
    }
  }

  /// 切换当前查看的业务日期（拒绝未来日期），优先垫入离线快照再异步拉取服务端最新数据。
  Future<void> _selectDateImpl(String ymd) async {
    if (!_data.isAuthenticated) return;
    if (BizDate.isFuture(ymd, referenceToday: _data.today)) return;
    final pendingDate = _pendingMealDelete?.date;
    if (pendingDate == ymd) {
      await flushPendingMealDeletion();
    } else if (_pendingMealDelete != null) {
      unawaited(flushPendingMealDeletion());
    }
    if (!_data.isAuthenticated) return;
    final changed = _data.selectedDate != ymd;
    if (changed) {
      for (final token in _photoRuns.values) {
        token.cancel();
      }
      _dateEpoch++;
      resetAiConversationIfSettled(notify: false);
    }
    if (_data.mode == AppSessionMode.demo) {
      _data = _data.copyWith(
        selectedDate: ymd,
        summary: _demoDays[ymd] ?? _emptyMealSummary(ymd, _data.goals),
        supplements: _data.supplements?.date == ymd
            ? _data.supplements
            : _demoSupplementDashboard(
                ymd,
                _data.today,
                _data.supplements!.supplements,
              ),
        recentMeals: _demoMealHistory(ymd, _demoDays, _data.foods),
        recentMealsDate: ymd,
        recentMealsError: null,
      );
      return;
    }
    final cachedSummary = _snapshot?.summaryFor(ymd);
    final cachedSupplements = _snapshot?.supplementsFor(ymd);
    final session = _sessionEpoch;
    final load = ++_dayLoad;
    _data = _data.copyWith(
      selectedDate: ymd,
      summary: changed ? cachedSummary : (_data.summary ?? cachedSummary),
      supplements: changed
          ? cachedSupplements
          : (_data.supplements ?? cachedSupplements),
      recentMeals: changed ? const [] : _data.recentMeals,
      recentMealsDate: changed ? null : _data.recentMealsDate,
      recentMealsError: null,
      busy: true,
      errorMessage: null,
    );
    final mealRevision = _mealWriteRevision;
    final priorSupplements = _data.supplements;
    final history = loadRecentMeals();
    try {
      final results = await Future.wait<dynamic>([
        _repo.getSummary(ymd),
        _repo.getSupplements(ymd),
      ]);
      if (!_currentSession(session) || load != _dayLoad) return;
      final nextSummary = mealRevision == _mealWriteRevision
          ? results[0] as DailySummary
          : _data.summary;
      final nextSupplements = identical(_data.supplements, priorSupplements)
          ? results[1] as SupplementDashboard
          : _data.supplements;
      _data = _data.copyWith(
        summary: nextSummary,
        supplements: nextSupplements,
        busy: false,
      );
      if (_data.isOfflineCached) {
        _updateMemorySnapshotDay(
          summary: nextSummary,
          supplements: nextSupplements,
        );
      } else {
        await _persistSnapshot(
          summaryOverride: nextSummary,
          supplementsOverride: nextSupplements,
        );
      }
    } catch (error) {
      if (!_currentSession(session) || load != _dayLoad) return;
      final hasCachedDay =
          _data.summary?.date == ymd || _data.supplements?.date == ymd;
      if (hasCachedDay) {
        _data = _data.copyWith(busy: false, errorMessage: null);
        _emitOfflineNotice('暂时无法刷新最新数据');
      } else {
        _data = _data.copyWith(busy: false, errorMessage: _err(error));
      }
    } finally {
      await history;
    }
  }
}
