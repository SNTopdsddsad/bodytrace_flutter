/// iOS WidgetKit 小组件实时状态同步与深链唤起控制器（Riverpod Provider）。
///
/// 职责边界：
/// 1. 监听 `sessionLifecycleProvider`：在登出、401 会话过期、账号注销（`!isAuthenticated`）
///    或全量清空记录（`dataClearEpoch` 递增）及跨账号切换时，**立即重置**今日内存缓存并调用
///    `gateway.clearSnapshot()` 擦除 App Group 快照；
/// 2. 通过窄粒度 `.select(...)` 订阅 `bodyTraceControllerProvider` 与
///    `healthSyncControllerProvider.select((s) => s.todayBalance)`（零整对象 `watch`，零集合字面量分配）；
/// 3. 基于不含 `updatedAtUtc` 的可见内容 JSON 签名去重，仅当桌面小组件展示数字真正变化时才触发原生写盘与时间线刷新；
/// 4. 统一承接冷启动 `consumeInitialDeepLink()` 与热启动 `onDeepLink` 流，向 `AppShell` 暴露一次性 `pendingDeepLink`。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../cache/local_snapshot_cache.dart';
import '../health/health_sync_provider.dart';
import '../models/meal_models.dart';
import '../models/profile_models.dart';
import '../models/supplement_models.dart';
import '../state/app_state.dart';
import 'widget_bridge_gateway.dart';
import 'widget_snapshot_models.dart';

export 'widget_bridge_gateway.dart';
export 'widget_snapshot_models.dart';

/// 小组件同步控制器的不可变状态快照。
class WidgetSyncState {
  const WidgetSyncState({
    this.scopeKey = '',
    this.lastPayload,
    this.pendingDeepLink,
    this.deepLinkSequence = 0,
  });

  /// 当前绑定的会话作用域标识（供 `BodyTraceApp` 通过 `.select((s) => s.scopeKey)` 低开销保活）。
  final String scopeKey;

  /// 最近一次已同步至原生 App Group 的脱敏快照（未登录或已擦除时为 `null`）。
  final WidgetSnapshotPayload? lastPayload;

  /// 待 `AppShell` 一次性消费的小组件深链目标。
  final WidgetDeepLinkTarget? pendingDeepLink;

  /// 深链事件单调递增序号。
  final int deepLinkSequence;

  WidgetSyncState copyWith({
    String? scopeKey,
    Object? lastPayload = _widgetStateUnset,
    Object? pendingDeepLink = _widgetStateUnset,
    int? deepLinkSequence,
  }) {
    return WidgetSyncState(
      scopeKey: scopeKey ?? this.scopeKey,
      lastPayload: identical(lastPayload, _widgetStateUnset)
          ? this.lastPayload
          : lastPayload as WidgetSnapshotPayload?,
      pendingDeepLink: identical(pendingDeepLink, _widgetStateUnset)
          ? this.pendingDeepLink
          : pendingDeepLink as WidgetDeepLinkTarget?,
      deepLinkSequence: deepLinkSequence ?? this.deepLinkSequence,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WidgetSyncState &&
          scopeKey == other.scopeKey &&
          lastPayload == other.lastPayload &&
          pendingDeepLink == other.pendingDeepLink &&
          deepLinkSequence == other.deepLinkSequence;

  @override
  int get hashCode =>
      Object.hash(scopeKey, lastPayload, pendingDeepLink, deepLinkSequence);
}

const Object _widgetStateUnset = Object();

/// 小组件所需的 `BodyTraceState` 窄粒度业务输入元组（仅含标量与稳定不可变对象引用，零集合分配）。
typedef WidgetBodyDomainInputs = (
  AppSessionMode mode,
  bool busy,
  String today,
  String selectedDate,
  DailySummary? summary,
  DailyGoals goals,
  SupplementDashboard? supplements,
  double? targetWeightKg,
  String? latestWeightValue,
);

/// 从全局状态提取小组件同步所需的最小字段元组。
WidgetBodyDomainInputs _selectWidgetBodyInputs(BodyTraceState s) => (
  s.mode,
  s.busy,
  s.today,
  s.selectedDate,
  s.summary,
  s.goals,
  s.supplements,
  s.profile.targetWeightKg ?? s.measurements?.targetWeightKg,
  s.measurements?.latestWeight?.value,
);

/// 可注入 UTC 时钟 Provider，便于测试确定性校验 `updatedAtUtc`。
final widgetClockProvider = Provider<DateTime Function()>(
  (ref) => () => DateTime.now().toUtc(),
);

/// 全局小组件状态同步与深链控制器 Provider。
final widgetSyncControllerProvider =
    StateNotifierProvider<WidgetSyncController, WidgetSyncState>((ref) {
      final gateway = ref.watch(widgetBridgeGatewayProvider);
      final nowUtc = ref.watch(widgetClockProvider);
      final controller = WidgetSyncController(gateway, nowUtc);

      WidgetBodyDomainInputs readDomainInputs() =>
          _selectWidgetBodyInputs(ref.read(bodyTraceControllerProvider));
      CalorieBalanceSummary? readTodayBalance() =>
          ref.read(healthSyncControllerProvider).todayBalance;

      // 1. 监听会话与清库生命周期边界（登出、401、注销账号、清空全部记录、切换账号）。
      ref.listen<SessionLifecycleSnapshot>(sessionLifecycleProvider, (
        previous,
        next,
      ) {
        controller.reconcile(
          lifecycle: next,
          inputs: readDomainInputs(),
          todayBalance: readTodayBalance(),
        );
      });

      // 2. 窄粒度监听饮食汇总、每日目标、补剂看板与最新/目标体重变更。
      ref.listen<WidgetBodyDomainInputs>(
        bodyTraceControllerProvider.select(_selectWidgetBodyInputs),
        (previous, next) {
          controller.reconcile(
            lifecycle: ref.read(sessionLifecycleProvider),
            inputs: next,
            todayBalance: readTodayBalance(),
          );
        },
      );

      // 3. 窄粒度监听 HealthKit 今日热量差汇总变更。
      ref.listen<CalorieBalanceSummary?>(
        healthSyncControllerProvider.select((s) => s.todayBalance),
        (previous, next) {
          controller.reconcile(
            lifecycle: ref.read(sessionLifecycleProvider),
            inputs: readDomainInputs(),
            todayBalance: next,
          );
        },
      );

      controller.bootstrap(
        lifecycle: ref.read(sessionLifecycleProvider),
        inputs: readDomainInputs(),
        todayBalance: readTodayBalance(),
      );
      return controller;
    });

/// 负责驱动小组件脱敏快照同步、防抖去重与深链消费的核心状态控制器。
class WidgetSyncController extends StateNotifier<WidgetSyncState> {
  WidgetSyncController(this._gateway, this._nowUtc)
    : super(const WidgetSyncState());

  final WidgetBridgeGateway _gateway;
  final DateTime Function() _nowUtc;

  StreamSubscription<WidgetDeepLinkTarget>? _deepLinkSub;
  Future<void> _ioQueue = Future<void>.value();

  CachedTodayWidgetData _todayCache = const CachedTodayWidgetData();
  String? _lastSyncedSignature;
  int _handledSessionEpoch = 0;
  int _handledDataClearEpoch = 0;
  String _activeScopeKey = '';
  bool _wasAuthenticated = false;
  AppSessionMode _latestMode = AppSessionMode.booting;
  int _deepLinkSeq = 0;

  /// 测试辅助：等待后台串行通道写盘/擦除队列全部落盘。
  @visibleForTesting
  Future<void> flushQueueForTest() => _ioQueue;

  /// 初始化订阅热启动深链流、拉取冷启动初始深链并执行首次快照对齐。
  void bootstrap({
    required SessionLifecycleSnapshot lifecycle,
    required WidgetBodyDomainInputs inputs,
    required CalorieBalanceSummary? todayBalance,
  }) {
    _latestMode = lifecycle.mode;
    _deepLinkSub ??= _gateway.onDeepLink.listen(_onIncomingDeepLink);
    unawaited(_consumeInitialDeepLinkInternal());
    reconcile(
      lifecycle: lifecycle,
      inputs: inputs,
      todayBalance: todayBalance,
      isBoot: true,
    );
  }

  /// 读取冷启动阶段由原生层缓存的初始 `bodytrace://` 深链。
  Future<void> _consumeInitialDeepLinkInternal() async {
    final target = await _gateway.consumeInitialDeepLink();
    if (!mounted || target == null) return;
    _onIncomingDeepLink(target);
  }

  /// 接收单个深链目标并挂载为待消费状态（处于 `signedOut` 登录页时直接丢弃，防止后续手动登录被劫持跳转）。
  void _onIncomingDeepLink(WidgetDeepLinkTarget target) {
    if (!mounted || _latestMode == AppSessionMode.signedOut) return;
    state = state.copyWith(
      pendingDeepLink: target,
      deepLinkSequence: ++_deepLinkSeq,
    );
  }

  /// 测试辅助：直接模拟原生发入一条小组件深链。
  @visibleForTesting
  void handleDeepLinkForTest(WidgetDeepLinkTarget target) =>
      _onIncomingDeepLink(target);

  /// 供 `AppShell` 一次性消费当前挂起的深链目标；无挂起深链时返回 `null`。
  WidgetDeepLinkTarget? consumePendingDeepLink() {
    final pending = state.pendingDeepLink;
    if (pending == null) return null;
    state = state.copyWith(pendingDeepLink: null);
    return pending;
  }

  /// 消费伴随 `bodytrace://buddy/join?code=XXXXXX` 传入的 6 位绑定邀请码。
  String? consumePendingBuddyInviteCode() {
    final gw = _gateway;
    if (gw is MethodChannelWidgetBridgeGateway) {
      return gw.consumePendingBuddyInviteCode();
    }
    return null;
  }

  /// 将通道 I/O 操作串行入队，确保 `clearSnapshot` 与 `updateSnapshot` 严格按因果顺序执行。
  void _enqueueIo(Future<void> Function() task) {
    _ioQueue = _ioQueue.catchError((Object _) {}).then((_) async {
      try {
        await task();
      } catch (_) {
        // 原生通道已在网关层兜底，此处确保队列永不中断。
      }
    });
  }

  /// 计算当前会话的隔离作用域标识。
  static String _computeScopeKey(SessionLifecycleSnapshot lifecycle) {
    if (!lifecycle.isAuthenticated) return '';
    if (lifecycle.isDemo) return 'demo';
    final uid = lifecycle.userId?.trim() ?? '';
    if (uid.isEmpty) return '';
    final origin = normalizeSnapshotOrigin(lifecycle.baseUrl);
    return 'live:$origin:$uid';
  }

  /// 统一对齐会话生命周期、今日业务缓存与小组件快照输出。
  void reconcile({
    required SessionLifecycleSnapshot lifecycle,
    required WidgetBodyDomainInputs inputs,
    required CalorieBalanceSummary? todayBalance,
    bool isBoot = false,
  }) {
    if (!mounted) return;
    _latestMode = lifecycle.mode;

    // 冷启动瞬态校验期（booting）：暂不擦除桌面现有快照，并保留冷启动深链直至鉴权结果揭晓。
    if (lifecycle.mode == AppSessionMode.booting) {
      return;
    }

    // 1. 未认证状态（含 `booting -> signedOut`、登出、401 失效、注销账号）：
    //    立即清空内存缓存、无条件丢弃挂起深链，并擦除 App Group 快照。
    if (!lifecycle.isAuthenticated) {
      final shouldClearNative =
          _wasAuthenticated ||
          lifecycle.sessionEpoch != _handledSessionEpoch ||
          lifecycle.dataClearEpoch != _handledDataClearEpoch ||
          isBoot;

      _todayCache = const CachedTodayWidgetData();
      _lastSyncedSignature = null;
      _wasAuthenticated = false;
      _activeScopeKey = '';
      _handledSessionEpoch = lifecycle.sessionEpoch;
      _handledDataClearEpoch = lifecycle.dataClearEpoch;

      if (shouldClearNative) {
        _enqueueIo(() async {
          await _gateway.clearSnapshot();
        });
      }

      state = state.copyWith(
        scopeKey: '',
        lastPayload: null,
        pendingDeepLink: null,
      );
      return;
    }

    // 2. 已认证状态（在线或演示模式）：检测是否发生了全量清空记录或直接跨账号切换。
    final nextScopeKey = _computeScopeKey(lifecycle);
    final dataCleared =
        !isBoot && lifecycle.dataClearEpoch != _handledDataClearEpoch;
    final accountSwitched =
        !isBoot &&
        _wasAuthenticated &&
        _activeScopeKey.isNotEmpty &&
        _activeScopeKey != nextScopeKey;

    _wasAuthenticated = true;
    _activeScopeKey = nextScopeKey;
    _handledSessionEpoch = lifecycle.sessionEpoch;
    _handledDataClearEpoch = lifecycle.dataClearEpoch;

    if (dataCleared || accountSwitched) {
      _todayCache = const CachedTodayWidgetData();
      _lastSyncedSignature = null;
      _enqueueIo(() async {
        await _gateway.clearSnapshot();
      });
    }

    final nextPendingDeepLink =
        accountSwitched ? null : state.pendingDeepLink;

    final (
      _,
      busy,
      today,
      selectedDate,
      summary,
      goals,
      supplements,
      targetWeightKg,
      latestWeightValue,
    ) = inputs;

    if (today.isEmpty) {
      if (state.scopeKey != nextScopeKey || accountSwitched) {
        state = state.copyWith(
          scopeKey: nextScopeKey,
          pendingDeepLink: nextPendingDeepLink,
        );
      }
      return;
    }

    // 在线清空记录瞬间（summary 已置 null，refreshAll 尚在拉取中）不吸收旧补剂残留，等待刷新完成后再落盘。
    if (dataCleared && summary == null) {
      state = state.copyWith(
        scopeKey: nextScopeKey,
        lastPayload: null,
        pendingDeepLink: nextPendingDeepLink,
      );
      return;
    }

    // 3. 更新「仅今日」缓存（若当前正在浏览历史日期，_todayCache 自动锁定保留既有今日数据）。
    _todayCache = _todayCache.absorb(
      today: today,
      summary: summary,
      supplements: supplements,
    );

    // 等待核心日记/看板首轮加载就绪后再推送首帧小组件快照，防止本地 HealthKit 4ms 抢先返回导致闪出 `consumedKcal: 0`。
    final hasCoreBodyData =
        _todayCache.todaySummary != null ||
        summary != null ||
        supplements != null ||
        latestWeightValue != null;
    final coreJournalReady =
        _todayCache.todaySummary != null ||
        summary != null ||
        (!busy && (hasCoreBodyData || todayBalance != null));
    if (!coreJournalReady) {
      if (state.scopeKey != nextScopeKey || accountSwitched) {
        state = state.copyWith(
          scopeKey: nextScopeKey,
          pendingDeepLink: nextPendingDeepLink,
        );
      }
      return;
    }

    final payload = WidgetSnapshotPayload.compose(
      today: today,
      selectedDate: selectedDate,
      todayCache: _todayCache,
      goals: goals,
      supplements: supplements,
      latestWeightValue: latestWeightValue,
      targetWeightKg: targetWeightKg,
      todayBalance: todayBalance,
      nowUtc: _nowUtc(),
    );

    // 4. 排除 `updatedAtUtc` 后比对可见内容签名：展示数值未变时跳过冗余原生通道写盘与时间线刷新。
    final nextSignature = payload.toContentSignatureJson();
    if (nextSignature == _lastSyncedSignature) {
      if (state.scopeKey != nextScopeKey || accountSwitched) {
        state = state.copyWith(
          scopeKey: nextScopeKey,
          pendingDeepLink: nextPendingDeepLink,
        );
      }
      return;
    }

    _lastSyncedSignature = nextSignature;
    final rawJson = payload.toRawJson();
    _enqueueIo(() async {
      await _gateway.updateSnapshot(rawJson);
    });

    state = state.copyWith(
      scopeKey: nextScopeKey,
      lastPayload: payload,
      pendingDeepLink: nextPendingDeepLink,
    );
  }

  @override
  void dispose() {
    unawaited(_deepLinkSub?.cancel());
    _deepLinkSub = null;
    super.dispose();
  }
}
