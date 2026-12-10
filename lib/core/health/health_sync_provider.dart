/// Step 10 · Apple HealthKit 健康同步状态控制器与 Riverpod Provider。
///
/// 协调 `HealthSyncGateway`、`AppPreferences` 账号级隔离存储、`sessionLifecycleProvider`
/// 会话/清场即时清理钩子以及 `bodyTraceControllerProvider` 窄粒度饮食/档案/测量联动。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../models/meal_models.dart';
import '../models/measurement_models.dart';
import '../models/profile_models.dart';
import '../network/api_client.dart';
import '../network/secure_store.dart';
import '../state/app_state.dart';
import 'calorie_balance_calculator.dart';
import 'health_models.dart';
import 'health_sync_gateway.dart';
import 'health_sync_state.dart';

export 'calorie_balance_calculator.dart';
export 'health_models.dart';
export 'health_sync_gateway.dart';
export 'health_sync_state.dart';

part 'health_sync_import_actions.dart';

/// 可注入的健康同步网关 Provider（测试可通过 `overrideWithValue` 替换为内存桩）。
final healthSyncGatewayProvider = Provider<HealthSyncGateway>(
  (ref) => const MethodChannelHealthSyncGateway(),
);

/// 可注入的健康同步 UTC 时钟 Provider（供测试确定性验证前台恢复节流窗口）。
final healthSyncClockProvider = Provider<DateTime Function()>(
  (ref) => () => DateTime.now().toUtc(),
);

/// 健康同步业务输入窄元组（仅包含已有不可变引用与标量，绝不分配新集合）。
typedef _HealthDomainInputs = (
  String today,
  String selectedDate,
  DailySummary? summary,
  UserProfile profile,
  MeasurementDashboard? measurements,
);

/// 全局健康同步状态控制器 Provider。
final healthSyncControllerProvider =
    StateNotifierProvider<HealthSyncController, HealthSyncState>((ref) {
      final gateway = ref.watch(healthSyncGatewayProvider);
      final prefs = ref.watch(appPreferencesProvider);
      final clock = ref.watch(healthSyncClockProvider);
      final controller = HealthSyncController(
        gateway: gateway,
        prefs: prefs,
        nowUtc: clock,
        readBodyState: () => ref.read(bodyTraceControllerProvider),
        readBodyNotifier: () => ref.read(bodyTraceControllerProvider.notifier),
      );

      // 1. 监听会话与数据擦除生命周期钩子：切换账号、登出、清空记录、注销账号时同步清理。
      ref.listen<SessionLifecycleSnapshot>(sessionLifecycleProvider, (
        previous,
        next,
      ) {
        controller.onSessionLifecycleChanged(previous: previous, next: next);
      });

      // 2. 窄粒度监听热量差计算与指标去重所需的 5 个业务字段（零集合分配）。
      ref.listen<_HealthDomainInputs>(
        bodyTraceControllerProvider.select(
          (s) => (s.today, s.selectedDate, s.summary, s.profile, s.measurements),
        ),
        (previous, next) {
          controller._onDomainInputsChanged(previous: previous, next: next);
        },
      );

      controller.bootstrap(
        lifecycle: ref.read(sessionLifecycleProvider),
        bodyState: ref.read(bodyTraceControllerProvider),
      );
      return controller;
    });

/// 协调 HealthKit 只读网关、账号作用域偏好与每日热量差重算的状态控制器。
class HealthSyncController extends StateNotifier<HealthSyncState> {
  HealthSyncController({
    required this.gateway,
    required this.readBodyState,
    required this.readBodyNotifier,
    AppPreferences? prefs,
    DateTime Function()? nowUtc,
  }) : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc()),
       super(const HealthSyncState()) {
    _prefs = prefs;
  }

  /// 当前绑定的原生或测试健康只读网关。
  final HealthSyncGateway gateway;

  /// 读取最新根状态快照的惰性回调。
  final BodyTraceState Function() readBodyState;

  /// 读取根状态控制器的惰性回调（用于顺序幂等写入测量记录）。
  final BodyTraceController Function() readBodyNotifier;

  /// 可注入的 UTC 时钟回调（用于前台恢复节流测试）。
  final DateTime Function() _nowUtc;

  AppPreferences? _prefs;
  int _opEpoch = 0;
  bool _availabilityResolved = false;
  DateTime? _lastResumeRefreshAt;
  String _cachedTodayDate = '';
  double _cachedTodayConsumedKcal = 0;
  HealthDailyActivity? _cachedTodayActivity;
  HealthDailyActivity? _cachedSelectedActivity;
  List<HealthMeasurementSample> _cachedSamples =
      const <HealthMeasurementSample>[];
  Set<String> _importedKeys = <String>{};
  Set<String> _dismissedKeys = <String>{};

  Future<AppPreferences> _ensurePrefs() async =>
      _prefs ??= await AppPreferences.create();

  // 供同库 `part` 扩展安全读写 StateNotifier 状态，避免触发 protected 成员告警。
  HealthSyncState get _data => state;
  set _data(HealthSyncState value) => state = value;

  /// 冷启动挂载时解析平台可用性、恢复当前账号 `connected` 状态并在已连接时拉取今日数据。
  void bootstrap({
    required SessionLifecycleSnapshot lifecycle,
    required BodyTraceState bodyState,
  }) {
    _captureConsumedCalories(bodyState);
    final scopeId = healthSyncAccountScopeId(
      mode: lifecycle.mode,
      baseUrl: lifecycle.baseUrl,
      userId: lifecycle.userId,
    );
    if (scopeId.isNotEmpty) {
      _loadScopedSetsSync(_prefs, scopeId);
      state = state.copyWith(
        scopeId: scopeId,
        connected: HealthSyncScopedPrefs.readConnected(_prefs, scopeId),
      );
    }
    unawaited(_initializeAsync(expectedScope: scopeId));
  }

  Future<void> _initializeAsync({required String expectedScope}) async {
    final epoch = ++_opEpoch;
    final availability = await gateway.getAvailability();
    if (!mounted || epoch != _opEpoch) return;
    _availabilityResolved = true;

    if (!availability.supported) {
      state = state.copyWith(
        supported: false,
        connected: false,
        loading: false,
        todayBalance: null,
        selectedDateBalance: null,
        pendingImportCandidates: const <HealthMeasurementCandidate>[],
        errorMessage: null,
        lastSyncedAt: null,
      );
      return;
    }

    final store = await _ensurePrefs();
    if (!mounted || epoch != _opEpoch) return;
    final bodyState = readBodyState();
    final activeScope = healthSyncAccountScopeId(
      mode: bodyState.mode,
      baseUrl: bodyState.baseUrl,
      userId: bodyState.user?.id,
    );
    if (activeScope != expectedScope && activeScope.isEmpty) {
      state = state.copyWith(
        supported: true,
        connected: false,
        loading: false,
        scopeId: '',
      );
      return;
    }

    _loadScopedSetsSync(store, activeScope);
    final isConnected = HealthSyncScopedPrefs.readConnected(store, activeScope);
    state = state.copyWith(
      supported: true,
      connected: isConnected,
      scopeId: activeScope,
      errorMessage: null,
    );
    if (isConnected) {
      await _fetchAndRecompute(epoch: epoch, showLoading: true);
    }
  }

  /// 响应 `sessionLifecycleProvider` 变更：同步擦除旧会话或已清空的数据，防止跨账号残留。
  void onSessionLifecycleChanged({
    required SessionLifecycleSnapshot? previous,
    required SessionLifecycleSnapshot next,
  }) {
    final epoch = ++_opEpoch;
    final prevScope = state.scopeId;
    final nextScope = healthSyncAccountScopeId(
      mode: next.mode,
      baseUrl: next.baseUrl,
      userId: next.userId,
    );
    final dataCleared =
        previous != null && next.dataClearEpoch != previous.dataClearEpoch;
    final sessionChanged =
        previous == null ||
        next.sessionEpoch != previous.sessionEpoch ||
        nextScope != prevScope ||
        !next.isAuthenticated;

    if (!sessionChanged && !dataCleared) return;

    // 同步立即清空内存中的热量差、待导入列表与错误态，保证下游 WidgetKit 与测试零延迟观测到干净状态。
    _clearInMemoryCaches(resetTodayConsumed: sessionChanged || dataCleared);

    if (dataCleared && prevScope.isNotEmpty) {
      _importedKeys = <String>{};
      _dismissedKeys = <String>{};
      final removeConnected = !next.isAuthenticated;
      unawaited(() async {
        final store = await _ensurePrefs();
        await HealthSyncScopedPrefs.scrubScope(
          store,
          prevScope,
          removeConnected: removeConnected,
        );
      }());
    }

    if (!next.isAuthenticated || nextScope.isEmpty) {
      state = HealthSyncState(supported: state.supported);
      return;
    }

    _captureConsumedCalories(readBodyState());
    _loadScopedSetsSync(_prefs, nextScope);
    state = HealthSyncState(
      supported: state.supported,
      connected:
          state.supported &&
          HealthSyncScopedPrefs.readConnected(_prefs, nextScope),
      scopeId: nextScope,
    );
    unawaited(_restoreScopeAsync(epoch: epoch, scopeId: nextScope));
  }

  Future<void> _restoreScopeAsync({
    required int epoch,
    required String scopeId,
  }) async {
    if (!_availabilityResolved) {
      final availability = await gateway.getAvailability();
      if (!mounted || epoch != _opEpoch) return;
      _availabilityResolved = true;
      state = state.copyWith(
        supported: availability.supported,
        connected: availability.supported ? state.connected : false,
      );
    }
    if (!state.supported) return;

    final store = await _ensurePrefs();
    if (!mounted || epoch != _opEpoch || state.scopeId != scopeId) return;
    _loadScopedSetsSync(store, scopeId);
    final isConnected = HealthSyncScopedPrefs.readConnected(store, scopeId);
    state = state.copyWith(connected: isConnected, errorMessage: null);
    if (isConnected) {
      await _fetchAndRecompute(epoch: epoch, showLoading: true);
    }
  }

  /// 响应饮食汇总、选中日期、个人档案或测量面板变更。
  void _onDomainInputsChanged({
    required _HealthDomainInputs? previous,
    required _HealthDomainInputs next,
  }) {
    final bodyState = readBodyState();
    _captureConsumedCalories(bodyState);
    if (!state.supported || !state.connected || !bodyState.isAuthenticated) {
      return;
    }

    if (previous == null || previous.$1 != next.$1) {
      _cachedTodayActivity = null;
    }
    if ((previous == null || previous.$2 != next.$2) &&
        next.$2 != next.$1 &&
        _cachedSelectedActivity?.date != next.$2) {
      _cachedSelectedActivity = null;
    }

    _recomputeFromMemory(bodyState);

    final needsTodayFetch = _cachedTodayActivity?.date != next.$1;
    final needsSelectedFetch =
        next.$2.isNotEmpty &&
        next.$2 != next.$1 &&
        !BizDate.isFuture(next.$2, referenceToday: next.$1) &&
        _cachedSelectedActivity?.date != next.$2;

    if (needsTodayFetch || needsSelectedFetch) {
      final epoch = ++_opEpoch;
      unawaited(
        _fetchActivitiesOnly(
          epoch: epoch,
          fetchToday: needsTodayFetch,
          fetchSelected: needsSelectedFetch,
        ),
      );
    }
  }

  /// 用户点击「关联 Apple 健康」胶囊时调用：请求系统只读授权并立即同步今日热量差与近 30 天新指标。
  Future<bool> connect() async {
    final bodyState = readBodyState();
    if (!bodyState.isAuthenticated) return false;

    final epoch = ++_opEpoch;
    if (!_availabilityResolved) {
      final availability = await gateway.getAvailability();
      if (!mounted || epoch != _opEpoch) return false;
      _availabilityResolved = true;
      state = state.copyWith(supported: availability.supported);
    }
    if (!state.supported) return false;

    final scopeId = healthSyncAccountScopeId(
      mode: bodyState.mode,
      baseUrl: bodyState.baseUrl,
      userId: bodyState.user?.id,
    );
    if (scopeId.isEmpty) return false;

    state = state.copyWith(loading: true, errorMessage: null, scopeId: scopeId);
    try {
      final requested = await gateway.requestReadAuthorization();
      if (!mounted || epoch != _opEpoch) return false;
      if (!requested) {
        state = state.copyWith(
          loading: false,
          errorMessage: '未能拉起 Apple 健康授权，请稍后重试。',
        );
        return false;
      }

      final store = await _ensurePrefs();
      if (!mounted || epoch != _opEpoch) return false;
      await store.setString(HealthSyncScopedPrefs.connectedKey(scopeId), '1');
      if (!mounted || epoch != _opEpoch) return false;

      _loadScopedSetsSync(store, scopeId);
      _captureConsumedCalories(readBodyState());
      _lastResumeRefreshAt = null;
      state = state.copyWith(connected: true, errorMessage: null);
      await _fetchAndRecompute(epoch: epoch, showLoading: true);
      return true;
    } catch (_) {
      if (mounted && epoch == _opEpoch) {
        state = state.copyWith(
          loading: false,
          errorMessage: '连接 Apple 健康失败，请稍后重试。',
        );
      }
      return false;
    }
  }

  /// 手动刷新今日（及当前查看日）的 HealthKit 活动消耗与近 30 天待导入指标。
  Future<void> refresh() async {
    final bodyState = readBodyState();
    if (!state.supported || !state.connected || !bodyState.isAuthenticated) {
      return;
    }
    _lastResumeRefreshAt = null;
    _captureConsumedCalories(bodyState);
    final epoch = ++_opEpoch;
    await _fetchAndRecompute(epoch: epoch, showLoading: true);
  }

  /// 应用从后台切回前台（`AppLifecycleState.resumed`）时的静默增量刷新。
  ///
  /// 不展示加载态闪烁，且内置默认 10 秒防抖节流，避免系统通知栏/控制中心短促切出重复查询。
  Future<void> refreshOnResume({
    Duration throttle = const Duration(seconds: 10),
  }) async {
    final bodyState = readBodyState();
    if (!state.supported ||
        !state.connected ||
        state.loading ||
        state.importing ||
        !bodyState.isAuthenticated) {
      return;
    }
    final now = _nowUtc();
    final lastResume = _lastResumeRefreshAt;
    if (lastResume != null &&
        throttle > Duration.zero &&
        now.difference(lastResume) < throttle) {
      return;
    }
    _lastResumeRefreshAt = now;
    _captureConsumedCalories(bodyState);
    final epoch = ++_opEpoch;
    await _fetchAndRecompute(epoch: epoch, showLoading: false);
  }

  /// 清理残留的错误提示横幅（例如用户关闭导入预览弹层而未重试时）。
  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(errorMessage: null);
    }
  }

  /// 断开当前账号的 Apple 健康关联（不影响其他账号作用域）。
  Future<void> disconnect() => _disconnectImpl();

  /// 忽略指定的待导入候选条目（持久化在当前账号作用域下，不再重复提示）。
  Future<void> dismissCandidates(Iterable<HealthMeasurementCandidate> items) =>
      _dismissCandidatesImpl(items);

  /// 按确定性 UUID v5 `requestId` 顺序幂等导入用户勾选的身体指标记录。
  Future<int> importCandidates(List<HealthMeasurementCandidate> selected) =>
      _importCandidatesImpl(selected);

  @visibleForTesting
  int get debugOperationEpoch => _opEpoch;
}
