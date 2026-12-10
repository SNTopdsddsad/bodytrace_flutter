/// 账号会话销毁、本机安全凭据串行擦除、演示模式进入、登出与 7 天冷静期注销对账动作。
///
/// 统一收口所有退出与擦除边界的 `_sessionEpoch` / `_dataClearEpoch` 推进逻辑，
/// 确保旧请求失效且贴纸原图、安全存储密钥与离线快照无残留。
part of 'app_state.dart';

/// 账号会话销毁、演示切换与注销对账内部实现扩展。
extension AccountLifecycleActions on BodyTraceController {
  /// 串行化安全存储与服务端偏好变更，确保旧登出先删完 Token 后新登录才写入新 Token。
  Future<void> _changeAuthStorage(Future<void> Function() change) {
    final result = _authStorage.then((_) => change());
    _authStorage = result.catchError((Object _) {});
    return result;
  }

  /// 从本机安全存储移除鉴权 Token 与账号绑定的 DeepSeek BYOK 配置。
  Future<void> _deleteSessionKeys() async {
    await _secureStore.delete(StorageKeys.authToken);
    await _secureStore.delete(StorageKeys.deepSeekConfig);
  }

  /// 重置当前内存会话、取消在途任务与延迟删除队列，并推进 `_sessionEpoch`。
  void _resetSession({
    String? baseUrl,
    String? message,
    bool hasSavedSession = false,
    bool clearSnapshots = true,
  }) {
    _cancelPendingMealDeleteLocal();
    _cancelPendingMeasurementDeleteLocal();
    _resetAiMemory();
    _endPhotoSession();
    // 推进会话代数与登录请求序号，使所有旧会话及在途登录请求返回后自动丢弃。
    _sessionEpoch++;
    _loginSeq++;
    _verifySeq++;
    _demoDays.clear();
    _demoIntakes.clear();
    _demoMeasurements.clear();
    _clearCalendarRecordedDatesCache();
    _clearingRecords = false;
    _deletingAccountInFlight = false;
    _pendingRestorationCheckOnFreshLogin = false;
    _reconnecting = false;
    _foodsPrewarming = false;
    _resetSupplementWrites();
    _resetWorkoutSession();
    _api.setBearerToken(null);
    DebugLogStore.instance.clear();
    _snapshot = null;
    if (clearSnapshots) {
      unawaited(
        _queueSnapshot(
          () => _snapshotCache.clearAll(),
        ).catchError((Object _) {}),
      );
    }
    final today = BizDate.today();
    _data = BodyTraceState(
      mode: AppSessionMode.signedOut,
      sessionEpoch: _sessionEpoch,
      dataClearEpoch: _dataClearEpoch,
      aiRevision: _data.aiRevision + 1,
      trendsRevision: _data.trendsRevision + 1,
      workoutRevision: _data.workoutRevision + 1,
      workoutDraftRevision: _data.workoutDraftRevision + 1,
      photoGeneration: _photoGeneration,
      baseUrl: baseUrl ?? _data.baseUrl,
      today: today,
      selectedDate: today,
      hasSavedSession: hasSavedSession,
      isOfflineCached: false,
      themeMode: _data.themeMode,
      captureDefaultMode: _data.captureDefaultMode,
      onboardingCompleted: true,
      errorMessage: message,
    );
  }

  /// 进入离线交互式演示预览模式，重置旧会话并播种符合设计规范的完整示例数据。
  void _enterDemoModeImpl() {
    if (_data.mode == AppSessionMode.live) {
      unawaited(_changeAuthStorage(_deleteSessionKeys));
      unawaited(
        _queueSnapshot(
          () => _snapshotCache.clearAll(),
        ).catchError((Object _) {}),
      );
    }
    _snapshot = null;
    _reconnecting = false;
    _verifySeq++;
    _cancelPendingMealDeleteLocal();
    _cancelPendingMeasurementDeleteLocal();
    _resetAiMemory();
    _endPhotoSession();
    _sessionEpoch++;
    _loginSeq++;
    _clearingRecords = false;
    _resetSupplementWrites();
    _resetWorkoutSession();
    _api.setBearerToken(null);
    final today = BizDate.today();
    _demoWorkouts.seed(today);
    final fixtures = _DemoFixtures.build(today);
    _demoDays.clear();
    _demoIntakes.clear();
    _clearCalendarRecordedDatesCache();
    _demoMeasurements
      ..clear()
      ..addAll(fixtures.measurements.entries);
    for (final entry in fixtures.supplements.windowIntakes) {
      _demoIntakes[entry.id] = entry;
    }
    for (final offset in [0, -1, -2, -7]) {
      final date = BizDate.shift(today, offset);
      _demoDays[date] = _DemoFixtures._summaryFor(
        date,
        fixtures.goals,
        isToday: offset == 0,
      );
    }
    final zeroDate = BizDate.shift(today, -6);
    final empty = _emptyMealSummary(zeroDate, fixtures.goals);
    _demoDays[zeroDate] = DailySummary(
      date: zeroDate,
      goals: empty.goals,
      totals: MacroTotals.zero,
      byMeal: [
        for (final g in empty.byMeal)
          if (g.mealType == MealType.snack)
            MealGroup(
              mealType: g.mealType,
              label: g.label,
              photos: const [],
              entries: [
                MealEntry(
                  id: 'demo-water',
                  date: zeroDate,
                  mealType: g.mealType,
                  name: '白水',
                  grams: 250,
                  calories: 0,
                  protein: 0,
                  carbs: 0,
                  fat: 0,
                ),
              ],
            )
          else
            g,
      ],
    );
    _data = BodyTraceState(
      baseUrl: _data.baseUrl,
      mode: AppSessionMode.demo,
      sessionEpoch: _sessionEpoch,
      dataClearEpoch: _dataClearEpoch,
      aiRevision: _data.aiRevision + 1,
      trendsRevision: _data.trendsRevision + 1,
      workoutRevision: _data.workoutRevision + 1,
      workoutDraftRevision: _data.workoutDraftRevision + 1,
      photoGeneration: _photoGeneration,
      today: today,
      selectedDate: today,
      user: const AuthUser(
        id: 'demo-user',
        name: '林小禾',
        phoneNumber: '+8613800138042',
        phoneNumberVerified: true,
      ),
      summary: fixtures.summary,
      foods: _demoFoods,
      recentFoods: [
        for (final id in ['salmon', 'salad', 'bun'])
          _demoFoods.firstWhere((food) => food.id == id),
      ],
      foodsLoaded: true,
      recentMeals: _demoMealHistory(today, _demoDays, _demoFoods),
      recentMealsDate: today,
      measurements: fixtures.measurements,
      supplements: _demoSupplementDashboard(
        today,
        today,
        fixtures.supplements.supplements,
      ),
      goals: fixtures.goals,
      profile: fixtures.profile,
      busy: false,
      themeMode: _data.themeMode,
      captureDefaultMode: _data.captureDefaultMode,
      onboardingCompleted: true,
      errorMessage: null,
    );
    final prefs = _prefs;
    if (prefs != null && prefs.getString(StorageKeys.onboardingSeen) != '1') {
      unawaited(
        prefs
            .setString(StorageKeys.onboardingSeen, '1')
            .catchError((Object _) {}),
      );
    }
  }

  /// 登出当前会话：先冲刷待提交的延迟删除，再吊销服务端 Token 并擦除本机凭据与快照。
  Future<void> _signOutImpl() async {
    final live = _data.mode == AppSessionMode.live;
    if (live) {
      await flushPendingMealDeletion().catchError((Object _) {});
      await flushPendingMeasurementDeletion().catchError((Object _) {});
    } else {
      _cancelPendingMealDeleteLocal();
      _cancelPendingMeasurementDeleteLocal();
    }
    final revoke = live ? _authRepo.signOut().catchError((Object _) {}) : null;
    _resetSession();
    final cacheCleanup = _photoCacheQueue;
    final snapshotCleanup = _snapshotQueue;
    if (live) await _changeAuthStorage(_deleteSessionKeys);
    await revoke;
    await cacheCleanup;
    await snapshotCleanup;
  }

  /// 提交 7 天冷静期账号注销（`DELETE /api/v1/account`），清空本机密钥、贴纸缓存与快照并退回登录页。
  Future<AccountDeletionResult> _requestAccountDeletionImpl() async {
    if (_data.isDemo) {
      throw const ApiException(message: '演示模式无需注销账号。');
    }
    if (_data.mode != AppSessionMode.live) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords ||
        _deletingAccountInFlight ||
        _pendingMealDeleteFlush != null ||
        _pendingMeasurementDeleteFlush != null ||
        _photoRuns.isNotEmpty ||
        _data.activePhotoSlots.isNotEmpty ||
        _data.measurementWriteBusy ||
        _data.workoutWriteBusy ||
        _data.supplementWriteBusy ||
        _data.foodWriteBusy ||
        _data.mealCopyBusy ||
        _data.mealClearBusy ||
        _conversation.writing) {
      throw const ApiException(message: '请等待正在进行的操作完成后再申请注销。');
    }

    // 先在本地无网络撤销未提交的延迟删除，防止若注销请求失败导致本地与服务端不一致。
    undoPendingMealDeletion();
    undoPendingMeasurementDeletion();

    for (final request in _aiRequests.toList()) {
      request.cancel();
    }
    _aiRequests.clear();
    _conversation.generation = null;
    final epoch = _sessionEpoch;
    final owner = photoOwner;
    _clearingRecords = true;
    _deletingAccountInFlight = true;
    _invalidatePhotoWork();
    _data = _data.copyWith(
      activePhotoSlots: const {},
      photoGeneration: _photoGeneration,
    );

    AccountDeletionResult? result;
    try {
      result = await _repo.requestAccountDeletion();
    } on ApiException catch (error) {
      final reconciled = await _reconcileUncertainAccountDeletion(
        error: error,
        epoch: epoch,
      );
      if (!reconciled) {
        if (_currentSession(epoch)) {
          _clearingRecords = false;
          _deletingAccountInFlight = false;
        }
        rethrow;
      }
      result = const AccountDeletionResult(
        graceDays: 7,
        deletionRequestedAt: '',
        effectiveAt: '',
      );
    } catch (_) {
      if (_currentSession(epoch)) {
        _clearingRecords = false;
        _deletingAccountInFlight = false;
      }
      rethrow;
    }

    if (owner != null) {
      await _queuePhotoCache(() async {
        await _stickerCache.clearPending(owner);
        await _stickerCache.clearUser(owner);
      }).catchError((Object _) {});
    }
    // 账号注销同时推进 dataClearEpoch 与 sessionEpoch，通知所有外部扩展擦除本机残留数据。
    _dataClearEpoch++;
    if (_currentSession(epoch)) {
      _resetSession(
        message: '注销申请已提交：7 天内不登录将正式注销，期间重新登录可自动恢复账号。',
      );
    } else {
      _deletingAccountInFlight = false;
      if (mounted) {
        _data = _data.copyWith(dataClearEpoch: _dataClearEpoch);
      }
    }
    await _changeAuthStorage(_deleteSessionKeys);
    await _photoCacheQueue;
    await _snapshotQueue;
    return result;
  }

  /// 对超时、断连、5xx 或重试 401 的注销异常做会话复查，确认服务端是否已完成会话吊销。
  Future<bool> _reconcileUncertainAccountDeletion({
    required ApiException error,
    required int epoch,
  }) async {
    if (error.isUnauthorized) return true;
    final status = error.statusCode;
    if (status != null && status != 408 && status < 500) {
      return false;
    }
    if (!_currentSession(epoch)) return false;
    try {
      final activeUser = await _authRepo.getSession();
      if (!_currentSession(epoch)) return false;
      return activeUser == null;
    } on ApiException catch (probeError) {
      return probeError.isUnauthorized;
    } catch (_) {
      return false;
    }
  }
}
