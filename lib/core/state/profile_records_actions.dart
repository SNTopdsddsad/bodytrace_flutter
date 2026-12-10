/// 每日营养目标、个人身体档案、本机外观与拍照偏好保存，以及全量清空记录动作。
///
/// `clearAllRecords()` 在擦除服务端与本机贴纸/快照缓存的同时递增 `dataClearEpoch`，
/// 驱动 `sessionLifecycleProvider` 通知所有外围存储同步清空。
part of 'app_state.dart';

/// 个人资料、偏好设置与全量清空记录内部实现扩展。
extension ProfileRecordsActions on BodyTraceController {
  /// 根据用户配置的默认打开方式解析点击底部中央 `+` 时的初始记录模式。
  CaptureMode _resolveDefaultCaptureModeImpl() =>
      switch (_data.captureDefaultMode) {
        CaptureDefaultMode.lastUsed => _lastCaptureMode,
        CaptureDefaultMode.input => CaptureMode.input,
        CaptureDefaultMode.camera => CaptureMode.camera,
      };

  /// 记忆并持久化最近一次在快捷记录页停留的模式。
  Future<void> _setLastCaptureModeImpl(CaptureMode mode) async {
    _captureModeTouched = true;
    _lastCaptureMode = mode;
    try {
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(
        StorageKeys.lastCaptureMode,
        _lastCaptureMode.name,
      );
    } catch (_) {
      // 非关键界面偏好：磁盘写入异常时仍保留本次内存选择。
    }
  }

  /// 切换并持久化应用外观主题模式（跟随系统 / 浅色 / 深色）。
  Future<void> _setThemeModeImpl(ThemeMode mode) async {
    _themeModeTouched = true;
    _data = _data.copyWith(themeMode: mode);
    try {
      _prefs ??= await AppPreferences.create();
      if (!mounted) return;
      await _prefs!.setString(StorageKeys.themeMode, _data.themeMode.name);
    } catch (_) {
      // 非关键界面偏好：磁盘写入异常时仍保留本次内存选择。
    }
  }

  /// 切换并持久化底部中央 `+` 按钮的默认打开方式。
  Future<void> _setCaptureDefaultModeImpl(CaptureDefaultMode mode) async {
    _captureDefaultTouched = true;
    _data = _data.copyWith(captureDefaultMode: mode);
    try {
      _prefs ??= await AppPreferences.create();
      if (!mounted) return;
      await _prefs!.setString(
        StorageKeys.captureDefaultMode,
        _data.captureDefaultMode.name,
      );
    } catch (_) {
      // 非关键界面偏好：磁盘写入异常时仍保留本次内存选择。
    }
  }

  /// 保存每日热量与三大营养素摄入目标，并刷新当日摘要中的目标基准。
  Future<void> _saveGoalsImpl(DailyGoals nextGoals) async {
    if (_data.mode == AppSessionMode.demo) {
      final summary = _data.summary;
      _data = _data.copyWith(
        goals: nextGoals,
        summary: summary == null
            ? null
            : DailySummary(
                date: summary.date,
                byMeal: summary.byMeal,
                totals: summary.totals,
                goals: MacroTotals(
                  calories: nextGoals.calories.toDouble(),
                  protein: nextGoals.protein.toDouble(),
                  carbs: nextGoals.carbs.toDouble(),
                  fat: nextGoals.fat.toDouble(),
                ),
              ),
      );
      return;
    }

    final session = _sessionEpoch;
    final saved = await _repo.saveGoals(nextGoals);
    if (!_currentSession(session)) return;
    _data = _data.copyWith(goals: saved);
    final day = _dateEpoch;
    final summary = await _repo.getSummary(_data.selectedDate);
    if (_currentDay(session, day)) {
      _data = _data.copyWith(summary: summary);
      unawaited(_persistSnapshot(summaryOverride: summary));
    } else if (_currentSession(session)) {
      unawaited(_persistSnapshot());
    }
  }

  /// 保存个人身体档案（`PUT /api/v1/profile`，由仓储层剥离冲突的 `weightKg`）并同步指标面板目标体重。
  Future<void> _saveProfileImpl(UserProfile nextProfile) async {
    final session = _sessionEpoch;
    if (hasPendingMeasurementDeletion) {
      await flushPendingMeasurementDeletion();
      if (!_currentSession(session)) return;
    }
    if (_data.mode == AppSessionMode.demo) {
      final measurements = _data.measurements;
      _data = _data.copyWith(
        profile: nextProfile,
        measurements: measurements == null
            ? null
            : _buildMeasurementDashboard(
                range: _data.measurementRange,
                today: measurements.today.isNotEmpty
                    ? measurements.today
                    : _data.today,
                allEntries: _demoMeasurements,
                targetWeightKg: nextProfile.targetWeightKg,
                legacyWeightKg: measurements.legacyWeightKg,
                timeZone: measurements.timeZone,
              ),
      );
      return;
    }

    final saved = await _repo.saveProfile(nextProfile);
    if (!_currentSession(session)) return;
    final measurements = await _repo.getMeasurements(
      range: _data.measurementRange,
    );
    if (!_currentSession(session)) return;
    _data = _data.copyWith(profile: saved, measurements: measurements);
    unawaited(_persistSnapshot());
  }

  /// 清空当前账号下的全部业务记录（餐食、餐照、身体指标、补剂打卡与训练打卡）并清理本机贴纸与快照。
  Future<ClearRecordsResult> _clearAllRecordsImpl() async {
    if (_clearingRecords ||
        _data.measurementWriteBusy ||
        _data.workoutWriteBusy ||
        _data.supplementWriteBusy ||
        _data.foodWriteBusy ||
        _data.mealCopyBusy ||
        _data.mealClearBusy ||
        _conversation.writing) {
      throw const ApiException(message: '请等待正在进行的操作完成后再清空。');
    }
    _cancelPendingMealDeleteLocal();
    _cancelPendingMeasurementDeleteLocal();
    final epoch = _sessionEpoch;
    final owner = photoOwner;
    _clearingRecords = true;
    _invalidatePhotoWork();
    _data = _data.copyWith(
      pendingMealDeletion: null,
      pendingMeasurementDeletion: null,
      photoClearing: true,
      photoGeneration: _photoGeneration,
      pendingPhotos: const [],
      activePhotoSlots: const {},
    );
    try {
      if (owner != null) {
        await _queuePhotoCache(
          () => _stickerCache.clearPending(owner),
        ).catchError((Object _) {});
      }
      if (!_currentSession(epoch)) {
        throw const ApiException(message: '会话已变更。');
      }
      final result = await _clearRecords();
      if (owner != null && _currentSession(epoch)) {
        try {
          await _queuePhotoCache(() => _stickerCache.clearUser(owner));
        } catch (_) {
          if (_currentSession(epoch)) {
            _data = _data.copyWith(errorMessage: '记录已清空，本地贴纸缓存清理失败。');
          }
        }
      }
      return result;
    } finally {
      if (_currentSession(epoch)) {
        _clearingRecords = false;
        _data = _data.copyWith(photoClearing: false);
      }
    }
  }

  /// 执行演示或在线模式下的核心记录清空，并递增 `_dataClearEpoch` 广播数据擦除事件。
  Future<ClearRecordsResult> _clearRecords() async {
    if (_data.mode == AppSessionMode.demo) {
      final meals = _demoDays.values.expand((day) => day.byMeal);
      final result = ClearRecordsResult(
        mealEntries: meals.expand((meal) => meal.entries).length,
        mealPhotos: meals.expand((meal) => meal.photos).length,
        measurements: _demoMeasurements.length,
        supplementIntakes: _demoIntakes.length,
        workoutLogs: _demoWorkouts.logs.length,
      );
      _demoDays.clear();
      _demoIntakes.clear();
      _demoMeasurements.clear();
      _clearCalendarRecordedDatesCache();
      _demoWorkouts.logs.clear();
      _discardWorkoutHistory();
      _clearIntakeRequests();
      _invalidateTrends();
      _dataClearEpoch++;
      final dash = _data.supplements;
      final meas = _data.measurements;
      _data = _data.copyWith(
        dataClearEpoch: _dataClearEpoch,
        summary: _emptyMealSummary(_data.selectedDate, _data.goals),
        demoPhotoBytes: const {},
        recentFoods: const [],
        recentMeals: const [],
        recentMealsDate: _data.selectedDate,
        uncertainMealCopy: null,
        measurements: meas == null
            ? null
            : _buildMeasurementDashboard(
                range: _data.measurementRange,
                today: meas.today.isNotEmpty ? meas.today : _data.today,
                allEntries: const [],
                targetWeightKg: _data.profile.targetWeightKg,
                legacyWeightKg: meas.legacyWeightKg,
                timeZone: meas.timeZone,
              ),
        supplements: dash == null
            ? null
            : _demoSupplementDashboard(
                dash.date,
                dash.today,
                dash.supplements,
              ),
      );
      return result;
    }

    final session = _sessionEpoch;
    final origin = normalizeSnapshotOrigin(_data.baseUrl);
    final userId = _data.user?.id;
    final ClearRecordsResult result;
    try {
      result = await _repo.clearAllRecords();
      if (_currentSession(session)) {
        _snapshot = null;
        if (userId != null && userId.isNotEmpty) {
          await _queueSnapshot(
            () => _snapshotCache.clearAccount(origin, userId),
          ).catchError((Object _) {});
        }
        _invalidateTrends();
        _clearCalendarRecordedDatesCache();
        _discardWorkoutHistory();
      }
    } catch (error) {
      final status = error is ApiException ? error.statusCode : null;
      if (!_currentSession(session) ||
          (status != null && status < 500 && status != 408)) {
        rethrow;
      }
      // 超时或 5xx 时服务端可能已提交擦除：先清空本机快照并递增 dataClearEpoch，再拉取最新数据核对。
      _snapshot = null;
      if (userId != null && userId.isNotEmpty) {
        await _queueSnapshot(
          () => _snapshotCache.clearAccount(origin, userId),
        ).catchError((Object _) {});
      }
      _dataClearEpoch++;
      _data = _data.copyWith(dataClearEpoch: _dataClearEpoch);
      _invalidateTrends();
      _clearCalendarRecordedDatesCache();
      _discardWorkoutHistory();
      await refreshAll();
      throw const ApiException(message: '清空结果待核对，请查看最新记录。');
    }
    if (_currentSession(session)) {
      _catalogLoad++;
      _recentsLoad++;
      _historyLoad++;
      _mealWriteRevision++;
      _dataClearEpoch++;
      _data = _data.copyWith(
        dataClearEpoch: _dataClearEpoch,
        summary: null,
        recentFoods: const [],
        recentMeals: const [],
        recentMealsDate: null,
        recentMealsError: null,
        uncertainMealCopy: null,
      );
      _clearIntakeRequests();
      await Future.wait([
        refreshAll(),
        _readRecentFoods(session).catchError((Object _) {}),
      ]);
    }
    return result;
  }
}
