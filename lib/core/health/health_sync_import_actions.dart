/// Step 10 · HealthKit 活动拉取、每日热量差重算与身体指标顺序幂等导入内部扩展。
part of 'health_sync_provider.dart';

extension _HealthSyncImportAndRecompute on HealthSyncController {
  Future<void> _disconnectImpl() async {
    final scopeId = _data.scopeId;
    ++_opEpoch;
    _clearInMemoryCaches(resetTodayConsumed: false);
    _data = _data.copyWith(
      connected: false,
      loading: false,
      importing: false,
      todayBalance: null,
      selectedDateBalance: null,
      pendingImportCandidates: const <HealthMeasurementCandidate>[],
      errorMessage: null,
      lastSyncedAt: null,
    );
    if (scopeId.isNotEmpty) {
      final store = await _ensurePrefs();
      await store.remove(HealthSyncScopedPrefs.connectedKey(scopeId));
    }
  }

  Future<void> _dismissCandidatesImpl(
    Iterable<HealthMeasurementCandidate> items,
  ) async {
    final scopeId = _data.scopeId;
    if (scopeId.isEmpty) return;
    var changed = false;
    for (final item in items) {
      if (_dismissedKeys.add(item.requestId)) changed = true;
      if (item.uuid.isNotEmpty && _dismissedKeys.add(item.uuid)) changed = true;
    }
    if (!changed) return;
    _recomputeFromMemory(readBodyState());
    final snapshotToSave = Set<String>.of(_dismissedKeys);
    final store = await _ensurePrefs();
    final persisted = await HealthSyncScopedPrefs.writeBoundedSet(
      store,
      HealthSyncScopedPrefs.dismissedKey(scopeId),
      snapshotToSave,
    );
    if (mounted && _data.scopeId == scopeId) {
      _dismissedKeys = persisted;
    }
  }

  Future<int> _importCandidatesImpl(
    List<HealthMeasurementCandidate> selected,
  ) async {
    if (selected.isEmpty) return 0;
    final bodyState = readBodyState();
    if (!bodyState.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (_data.importing || bodyState.measurementWriteBusy) {
      throw const ApiException(message: '正在保存指标，请稍候再试。');
    }

    final activeScope = _data.scopeId;
    _data = _data.copyWith(importing: true, errorMessage: null);
    final notifier = readBodyNotifier();
    var importedCount = 0;

    try {
      for (final candidate in selected) {
        if (!mounted || _data.scopeId != activeScope) break;
        await notifier.recordMeasurement(
          candidate.payload,
          requestId: candidate.requestId,
        );
        importedCount++;
        _importedKeys.add(candidate.requestId);
        if (candidate.uuid.isNotEmpty) _importedKeys.add(candidate.uuid);
      }
      if (importedCount > 0 && activeScope.isNotEmpty) {
        final snapshotToSave = Set<String>.of(_importedKeys);
        final store = await _ensurePrefs();
        final persisted = await HealthSyncScopedPrefs.writeBoundedSet(
          store,
          HealthSyncScopedPrefs.importedKey(activeScope),
          snapshotToSave,
        );
        if (mounted && _data.scopeId == activeScope) {
          _importedKeys = persisted;
        }
      }
      if (mounted && _data.scopeId == activeScope) {
        _recomputeFromMemory(readBodyState());
      }
      return importedCount;
    } catch (error) {
      if (importedCount > 0 && activeScope.isNotEmpty) {
        final snapshotToSave = Set<String>.of(_importedKeys);
        final store = await _ensurePrefs();
        final persisted = await HealthSyncScopedPrefs.writeBoundedSet(
          store,
          HealthSyncScopedPrefs.importedKey(activeScope),
          snapshotToSave,
        );
        if (mounted && _data.scopeId == activeScope) {
          _importedKeys = persisted;
        }
      }
      if (mounted && _data.scopeId == activeScope) {
        _recomputeFromMemory(readBodyState());
      }
      rethrow;
    } finally {
      if (mounted) {
        _data = _data.copyWith(importing: false);
      }
    }
  }

  void _captureConsumedCalories(BodyTraceState bodyState) {
    final today = bodyState.today;
    if (today.isEmpty) return;
    if (_cachedTodayDate != today) {
      _cachedTodayDate = today;
      _cachedTodayConsumedKcal = 0;
    }
    final summary = bodyState.summary;
    if (summary != null && summary.date == today) {
      _cachedTodayConsumedKcal = summary.totals.calories;
    }
  }

  void _clearInMemoryCaches({required bool resetTodayConsumed}) {
    _lastResumeRefreshAt = null;
    _cachedTodayActivity = null;
    _cachedSelectedActivity = null;
    _cachedSamples = const <HealthMeasurementSample>[];
    if (resetTodayConsumed) {
      _cachedTodayDate = '';
      _cachedTodayConsumedKcal = 0;
    }
  }

  void _loadScopedSetsSync(AppPreferences? store, String scopeId) {
    _importedKeys = HealthSyncScopedPrefs.readStringSet(
      store,
      HealthSyncScopedPrefs.importedKey(scopeId),
    );
    _dismissedKeys = HealthSyncScopedPrefs.readStringSet(
      store,
      HealthSyncScopedPrefs.dismissedKey(scopeId),
    );
  }

  Future<void> _fetchAndRecompute({
    required int epoch,
    required bool showLoading,
  }) async {
    final bodyState = readBodyState();
    final today = bodyState.today;
    if (!bodyState.isAuthenticated || today.isEmpty) {
      if (mounted && _data.loading) {
        _data = _data.copyWith(loading: false);
      }
      return;
    }
    if (showLoading && mounted) {
      _data = _data.copyWith(loading: true, errorMessage: null);
    }
    final selectedDate = bodyState.selectedDate;
    final needSelected =
        selectedDate.isNotEmpty &&
        selectedDate != today &&
        !BizDate.isFuture(selectedDate, referenceToday: today);

    try {
      final todayFut = gateway.readDailyActivity(today);
      final selFut = needSelected
          ? gateway.readDailyActivity(selectedDate)
          : null;
      final samplesFut = gateway.readRecentMeasurements(days: 30);

      final todayAct = await todayFut;
      final selAct = selFut != null ? await selFut : todayAct;
      final samples = await samplesFut;

      if (!mounted || epoch != _opEpoch) return;
      _cachedTodayActivity = todayAct;
      _cachedSelectedActivity = needSelected ? selAct : null;
      _cachedSamples = samples;
      _recomputeFromMemory(
        readBodyState(),
        clearLoading: true,
        syncedAtUtc: DateTime.now().toUtc(),
      );
    } catch (_) {
      if (mounted && epoch == _opEpoch) {
        _data = _data.copyWith(
          loading: false,
          errorMessage: '读取 Apple 健康数据失败，请稍后重试。',
        );
      }
    }
  }

  Future<void> _fetchActivitiesOnly({
    required int epoch,
    required bool fetchToday,
    required bool fetchSelected,
  }) async {
    final bodyState = readBodyState();
    final today = bodyState.today;
    final selectedDate = bodyState.selectedDate;
    if (!bodyState.isAuthenticated || today.isEmpty) return;

    try {
      if (fetchToday) {
        final act = await gateway.readDailyActivity(today);
        if (!mounted || epoch != _opEpoch) return;
        _cachedTodayActivity = act;
      }
      if (fetchSelected &&
          selectedDate.isNotEmpty &&
          selectedDate != today &&
          !BizDate.isFuture(selectedDate, referenceToday: today)) {
        final act = await gateway.readDailyActivity(selectedDate);
        if (!mounted || epoch != _opEpoch) return;
        _cachedSelectedActivity = act;
      }
      _recomputeFromMemory(readBodyState());
    } catch (_) {
      // 静默保留上次缓存快照。
    }
  }

  void _recomputeFromMemory(
    BodyTraceState bodyState, {
    bool clearLoading = false,
    DateTime? syncedAtUtc,
  }) {
    if (!mounted || !_data.supported || !_data.connected) return;
    final today = bodyState.today;
    if (today.isEmpty || !bodyState.isAuthenticated) return;

    _captureConsumedCalories(bodyState);
    final latestWeightKg =
        bodyState.measurements?.latestWeight?.numericValue ??
        bodyState.profile.weightKg;

    final todayAct = _cachedTodayActivity;
    final nextTodayBalance = todayAct == null
        ? null
        : CalorieBalanceCalculator.calculate(
            date: today,
            today: today,
            consumedKcal: _cachedTodayConsumedKcal,
            activity: todayAct,
            profile: bodyState.profile,
            latestWeightKg: latestWeightKg,
          );

    final selectedDate = bodyState.selectedDate;
    CalorieBalanceSummary? nextSelectedBalance;
    if (selectedDate.isEmpty || selectedDate == today) {
      nextSelectedBalance = nextTodayBalance;
    } else if (!BizDate.isFuture(selectedDate, referenceToday: today)) {
      // 浏览历史日期时，仅当该日的 HealthKit 活动与饮食汇总均已就绪才产出热量差，避免闪烁今日数值或 0 摄入假缺口。
      final selAct = _cachedSelectedActivity;
      final selSummary = bodyState.summary;
      if (selAct != null &&
          selAct.date == selectedDate &&
          selSummary != null &&
          selSummary.date == selectedDate) {
        nextSelectedBalance = CalorieBalanceCalculator.calculate(
          date: selectedDate,
          today: today,
          consumedKcal: selSummary.totals.calories,
          activity: selAct,
          profile: bodyState.profile,
          latestWeightKg: latestWeightKg,
        );
      }
    }

    final userId = bodyState.isDemo
        ? 'demo'
        : (bodyState.user?.id ?? 'anonymous');
    final nextCandidates = CalorieBalanceCalculator.buildImportCandidates(
      samples: _cachedSamples,
      userId: userId,
      today: today,
      dashboard: bodyState.measurements,
      importedKeys: _importedKeys,
      dismissedKeys: _dismissedKeys,
    );

    _data = _data.copyWith(
      loading: clearLoading ? false : _data.loading,
      todayBalance: nextTodayBalance,
      selectedDateBalance: nextSelectedBalance,
      pendingImportCandidates: nextCandidates,
      lastSyncedAt: syncedAtUtc ?? _data.lastSyncedAt,
    );
  }
}
