/// 1 对 1 饭搭子独立领域状态控制器：绑定、今日对比、催打卡冷却、APNs 注册与桌面小组件同步。
library;

import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../cache/local_snapshot_cache.dart';
import '../models/meal_models.dart';
import '../models/profile_models.dart';
import '../network/secure_store.dart';
import '../state/app_state.dart';
import 'buddy_models.dart';
import 'buddy_native_bridge.dart';
import 'buddy_repository.dart';
import 'buddy_state.dart';

/// 饭搭子控制器订阅本人今日饮食变更的最小标量/对象引用元组。
typedef BuddyJournalTuple = (String, DailySummary?, DailyGoals, int);

/// 负责饭搭子绑定、今日对比、催打卡冷却、APNs 注册与桌面小组件同步的独立控制器。
class BuddyController extends StateNotifier<BuddyState> {
  BuddyController({
    required this.repo,
    required this.nativeBridge,
    required this.secureStore,
    required this.nowUtc,
    required this.readJournalTuple,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid(),
       super(const BuddyState());

  final BuddyRepository repo;
  final BuddyNativeBridgeGateway nativeBridge;
  final SecureKeyValueStore secureStore;
  final DateTime Function() nowUtc;
  final BuddyJournalTuple Function() readJournalTuple;
  final Uuid _uuid;

  StreamSubscription<BuddyPushTokenEvent>? _tokenSub;
  StreamSubscription<void>? _remoteSyncSub;
  Timer? _cooldownTimer;
  Timer? _journalDebounce;
  Future<void> _widgetIoQueue = Future<void>.value();
  Future<void> _tokenUploadQueue = Future<void>.value();

  SessionLifecycleSnapshot? _lifecycle;
  String _activeScopeKey = '';
  int _handledSessionEpoch = 0;
  int _handledDataClearEpoch = 0;
  bool _wasAuthenticated = false;
  String? _lastWidgetSignature;
  String? _deviceId;
  String? _activeWidgetToken;
  BuddyPushTokenEvent? _latestPushToken;
  String _detectedApnsEnvironment = 'production';
  String? _uploadedApnsToken;
  int _tokenUploadSeq = 0;
  DateTime? _lastResumeRefreshUtc;

  // 演示模式状态（不污染真实网络）
  bool _demoBound = true;
  BuddyPreferences _demoPrefs = const BuddyPreferences();
  int _demoRemainingToday = 6;
  BuddyNudgeItem? _demoLastSent;

  @visibleForTesting
  Future<void> flushWidgetIoForTest() => _widgetIoQueue;

  static String _computeScopeKey(SessionLifecycleSnapshot lifecycle) {
    if (!lifecycle.isAuthenticated) return '';
    if (lifecycle.isDemo) return 'demo';
    final uid = lifecycle.userId?.trim() ?? '';
    if (uid.isEmpty) return '';
    return 'live:${normalizeSnapshotOrigin(lifecycle.baseUrl)}:$uid';
  }

  /// 初始化原生推送监听并与当前会话对齐。
  void bootstrap(SessionLifecycleSnapshot lifecycle) {
    _tokenSub ??= nativeBridge.onPushToken.listen(_handleIncomingPushToken);
    _remoteSyncSub ??= nativeBridge.onRemoteBuddySync.listen((_) {
      unawaited(refresh(silent: true));
    });
    onLifecycleChanged(lifecycle, isBoot: true);
  }

  /// 响应会话切换、登出、401、清空记录与账号注销边界。
  void onLifecycleChanged(
    SessionLifecycleSnapshot lifecycle, {
    bool isBoot = false,
  }) {
    if (!mounted) return;
    _lifecycle = lifecycle;
    if (lifecycle.mode == AppSessionMode.booting) return;

    if (!lifecycle.isAuthenticated) {
      final shouldClear =
          _wasAuthenticated ||
          lifecycle.sessionEpoch != _handledSessionEpoch ||
          lifecycle.dataClearEpoch != _handledDataClearEpoch ||
          isBoot;
      _resetSessionTracking(lifecycle);
      if (shouldClear) {
        _enqueueWidgetIo(() => nativeBridge.clearBuddyWidget());
      }
      state = const BuddyState();
      return;
    }

    final nextScope = _computeScopeKey(lifecycle);
    final dataCleared =
        !isBoot && lifecycle.dataClearEpoch != _handledDataClearEpoch;
    final switched =
        !isBoot &&
        _wasAuthenticated &&
        _activeScopeKey.isNotEmpty &&
        _activeScopeKey != nextScope;

    _wasAuthenticated = true;
    _activeScopeKey = nextScope;
    _handledSessionEpoch = lifecycle.sessionEpoch;
    _handledDataClearEpoch = lifecycle.dataClearEpoch;

    if (dataCleared || switched) {
      _cancelTimers();
      _clearPushRuntimeCache();
      _enqueueWidgetIo(() => nativeBridge.clearBuddyWidget());
    }

    state = state.copyWith(scopeKey: nextScope, errorMessage: null);
    if (lifecycle.isDemo) {
      _refreshDemoDashboard();
      return;
    }
    unawaited(_bootstrapLiveSession());
  }

  void _resetSessionTracking(SessionLifecycleSnapshot lifecycle) {
    _cancelTimers();
    _wasAuthenticated = false;
    _activeScopeKey = '';
    _handledSessionEpoch = lifecycle.sessionEpoch;
    _handledDataClearEpoch = lifecycle.dataClearEpoch;
    _clearPushRuntimeCache();
  }

  void _clearPushRuntimeCache() {
    _lastWidgetSignature = null;
    _activeWidgetToken = null;
    _uploadedApnsToken = null;
    _tokenUploadSeq++;
    _lastResumeRefreshUtc = null;
  }

  /// 本人今日饮食汇总变更时，防抖刷新搭子看板与桌面小组件右栏。
  void onMyJournalChanged(BuddyJournalTuple next) {
    final lc = _lifecycle;
    if (!mounted || lc == null || !lc.isAuthenticated) return;
    if (lc.isDemo) {
      _refreshDemoDashboard();
      return;
    }
    if (state.dashboard == null) return;
    _journalDebounce?.cancel();
    _journalDebounce = Timer(const Duration(milliseconds: 800), () {
      if (mounted) unawaited(refresh(silent: true));
    });
  }

  Future<void> _bootstrapLiveSession() async {
    await _ensurePushRegistered();
    if (!mounted) return;
    await refresh(silent: true);
  }

  Future<String> _ensureDeviceId() async {
    if (_deviceId != null && _deviceId!.isNotEmpty) return _deviceId!;
    final stored = await secureStore.read(StorageKeys.pushDeviceId);
    if (stored != null && stored.trim().length >= 8) {
      _deviceId = stored.trim();
      return _deviceId!;
    }
    final generated = 'bt-${_uuid.v4()}';
    await secureStore.write(StorageKeys.pushDeviceId, generated);
    _deviceId = generated;
    return generated;
  }

  Future<void> _ensurePushRegistered({bool forceReupload = false}) async {
    if (_lifecycle?.isLive != true) return;
    final probe = await nativeBridge.registerForRemoteNotifications();
    if (probe != null) {
      _detectedApnsEnvironment = probe.environment;
      if (probe.token.isNotEmpty) _latestPushToken = probe;
    }
    await _uploadDeviceToken(_latestPushToken, forceReupload: forceReupload);
  }

  void _handleIncomingPushToken(BuddyPushTokenEvent event) {
    _detectedApnsEnvironment = event.environment;
    if (event.token.isEmpty) return;
    _latestPushToken = event;
    if (_lifecycle?.isLive == true) {
      unawaited(_uploadDeviceToken(event, forceReupload: !state.apnsRegistered));
    }
  }

  /// 严格串行排队上传设备推送令牌，彻底避免无令牌占位请求与异步 APNs 令牌并发竞态乱序。
  Future<void> _uploadDeviceToken(
    BuddyPushTokenEvent? tokenEvent, {
    bool forceReupload = false,
  }) {
    final lc = _lifecycle;
    if (lc == null || !lc.isLive) return Future<void>.value();
    final scopeAtStart = _activeScopeKey;
    final uploadSeq = ++_tokenUploadSeq;

    final queued = _tokenUploadQueue.catchError((Object _) {}).then((_) async {
      if (!mounted || _activeScopeKey != scopeAtStart || uploadSeq != _tokenUploadSeq) {
        return;
      }
      final effectiveToken = (tokenEvent != null && tokenEvent.token.isNotEmpty)
          ? tokenEvent
          : _latestPushToken;
      final alreadySynced =
          !forceReupload &&
          _activeWidgetToken != null &&
          (effectiveToken == null ||
              (state.apnsRegistered && _uploadedApnsToken == effectiveToken.token));
      if (alreadySynced) return;
      try {
        final deviceId = await _ensureDeviceId();
        final platform =
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            ? 'android'
            : 'ios';
        final reg = await repo.registerDevicePushToken(
          deviceId: deviceId,
          platform: platform,
          apnsToken: effectiveToken?.token,
          apnsEnvironment: effectiveToken?.environment ?? _detectedApnsEnvironment,
        );
        if (!mounted || _activeScopeKey != scopeAtStart || uploadSeq != _tokenUploadSeq) {
          return;
        }
        _activeWidgetToken = reg.widgetToken;
        if (effectiveToken != null && reg.hasApnsToken) {
          _uploadedApnsToken = effectiveToken.token;
        }
        state = state.copyWith(
          apnsRegistered: reg.hasApnsToken,
          apnsConfiguredOnServer: reg.apnsConfigured,
        );
        if (state.dashboard != null) {
          _syncDashboardToWidget(state.dashboard!, force: true);
        }
      } catch (_) {}
    });
    _tokenUploadQueue = queued;
    return queued;
  }

  /// 登出或切服前按需触发：仅当本会话已注册推送/小组件令牌时，限时 1.5s 尽力注销，绝不阻塞流程。
  Future<void> unregisterCurrentDeviceBeforeSignOut() async {
    if (_lifecycle?.isLive != true) return;
    if (_activeWidgetToken == null && !state.apnsRegistered) return;
    try {
      final deviceId = await _ensureDeviceId();
      await repo
          .unregisterDevicePushToken(deviceId: deviceId)
          .timeout(const Duration(milliseconds: 1500));
    } catch (_) {}
  }

  /// 进入饭搭子空间时礼貌请求系统通知横幅权限（让对方提醒打卡时能弹锁屏通知），并自愈重传令牌。
  Future<bool> requestPushPermissionIfNeeded() async {
    final granted = await nativeBridge.requestNotificationPermission();
    if (_lifecycle?.isLive == true) {
      unawaited(_ensurePushRegistered(forceReupload: !state.apnsRegistered));
    }
    return granted;
  }

  /// App 回到前台时节流静默刷新（15s 内不重复请求），并在 APNs 未登记时自动重试上报。
  Future<void> refreshOnResume() async {
    if (!mounted || _lifecycle?.isLive != true) return;
    if (!state.apnsRegistered || _activeWidgetToken == null) {
      unawaited(_ensurePushRegistered(forceReupload: true));
    }
    final now = nowUtc();
    if (_lastResumeRefreshUtc != null &&
        now.difference(_lastResumeRefreshUtc!).inSeconds < 15) {
      return;
    }
    _lastResumeRefreshUtc = now;
    await refresh(silent: true);
  }

  /// 拉取最新饭搭子今日食光看板并同步至桌面小组件。
  Future<void> refresh({bool silent = false}) async {
    final lc = _lifecycle;
    if (!mounted || lc == null || !lc.isAuthenticated) return;
    if (lc.isDemo) {
      _refreshDemoDashboard();
      return;
    }

    final scopeAtStart = _activeScopeKey;
    if (!silent) {
      state = state.copyWith(loading: true, errorMessage: null);
    }
    try {
      if (!silent && !state.apnsRegistered) {
        unawaited(_ensurePushRegistered(forceReupload: true));
      }
      final dashboard = await repo.fetchToday();
      if (!mounted || _activeScopeKey != scopeAtStart) return;
      _applyDashboard(dashboard);
    } catch (error) {
      if (!mounted || _activeScopeKey != scopeAtStart) return;
      if (!silent) {
        state = state.copyWith(loading: false, errorMessage: '$error');
      }
    }
  }

  /// 生成新的 6 位绑定邀请码。
  Future<BuddyInviteInfo> createInvite() async {
    final lc = _lifecycle;
    if (lc?.isDemo == true) {
      final code = (100000 + (nowUtc().millisecondsSinceEpoch % 899999))
          .toString();
      final invite = BuddyInviteInfo(
        code: code,
        expiresAt: nowUtc().add(const Duration(hours: 24)).toIso8601String(),
        deepLink: 'bodytrace://buddy/join?code=$code',
      );
      if (state.dashboard != null) {
        state = state.copyWith(
          dashboard: state.dashboard!.copyWith(activeInvite: invite),
        );
      }
      return invite;
    }

    state = state.copyWith(busy: true, errorMessage: null);
    try {
      final invite = await repo.createInvite();
      if (mounted) {
        state = state.copyWith(
          busy: false,
          dashboard: state.dashboard?.copyWith(activeInvite: invite),
        );
      }
      return invite;
    } catch (error) {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    }
  }

  /// 输入 6 位数字邀请码完成 1 对 1 绑定。
  Future<void> bindByCode(String code) async {
    final cleaned = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleaned)) {
      throw const FormatException('请输入 6 位数字邀请码');
    }

    if (_lifecycle?.isDemo == true) {
      _demoBound = true;
      _refreshDemoDashboard();
      return;
    }
    state = state.copyWith(busy: true, errorMessage: null);
    try {
      final dashboard = await repo.bindByCode(cleaned);
      if (!mounted) return;
      _applyDashboard(dashboard);
      state = state.copyWith(busy: false);
    } catch (error) {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    }
  }

  /// 更新餐照/热量隐私共享开关。
  Future<void> updatePreferences({
    bool? sharePhotos,
    bool? shareCalories,
  }) async {
    if (_lifecycle?.isDemo == true) {
      _demoPrefs = _demoPrefs.copyWith(
        sharePhotos: sharePhotos,
        shareCalories: shareCalories,
      );
      _refreshDemoDashboard();
      return;
    }
    state = state.copyWith(busy: true, errorMessage: null);
    try {
      final prefs = await repo.updatePreferences(
        sharePhotos: sharePhotos,
        shareCalories: shareCalories,
      );
      if (!mounted) return;
      state = state.copyWith(
        busy: false,
        dashboard: state.dashboard?.copyWith(myPreferences: prefs),
      );
    } catch (error) {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    }
  }

  /// 解除当前 1 对 1 饭搭子绑定。
  Future<void> unbind() async {
    if (_lifecycle?.isDemo == true) {
      _demoBound = false;
      _demoLastSent = null;
      _cancelTimers();
      _refreshDemoDashboard();
      return;
    }
    state = state.copyWith(busy: true, errorMessage: null);
    try {
      await repo.unbind();
      if (!mounted) return;
      _cancelTimers();
      state = state.copyWith(busy: false);
      await refresh(silent: false);
    } catch (error) {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    }
  }

  /// 发送温和预设提醒打卡（带冷却与 APNs 推送）。
  Future<BuddyNudgeSendResult> sendNudge(BuddyNudgePresetKey preset) async {
    if (_lifecycle?.isDemo == true) {
      if (state.cooldownRemainingSeconds > 0) {
        throw const FormatException('刚刚提醒过 TA 啦，稍后再戳吧');
      }
      final item = BuddyNudgeItem(
        id: 'demo-nudge-${nowUtc().millisecondsSinceEpoch}',
        presetKey: preset,
        message: preset.defaultMessage,
        senderName: '我',
        isFromMe: true,
        createdAt: nowUtc().toIso8601String(),
      );
      _demoLastSent = item;
      if (_demoRemainingToday > 0) _demoRemainingToday--;
      state = state.copyWith(cooldownRemainingSeconds: 15 * 60);
      _refreshDemoDashboard();
      return BuddyNudgeSendResult(
        nudge: item,
        cooldownSeconds: 15 * 60,
        remainingToday: _demoRemainingToday,
        pushStatus: 'skipped_unconfigured',
      );
    }

    state = state.copyWith(busy: true, errorMessage: null);
    try {
      final result = await repo.sendNudge(preset);
      if (!mounted) return result;
      _startCooldownTimer(result.cooldownSeconds);
      final updated = state.dashboard?.copyWith(
        latestSentNudge: result.nudge,
        nudgeCooldownSeconds: result.cooldownSeconds,
        nudgeRemainingToday: result.remainingToday,
      );
      state = state.copyWith(
        busy: false,
        dashboard: updated,
        cooldownRemainingSeconds: result.cooldownSeconds,
      );
      if (updated != null) _syncDashboardToWidget(updated, force: true);
      return result;
    } catch (error) {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    }
  }

  /// 标记收到的未读提醒为已读，并同步清除桌面大号小组件的未读提醒纸条。
  Future<void> markNudgesRead() async {
    final current = state.dashboard;
    if (current == null ||
        (current.unreadNudgeCount <= 0 &&
            current.latestReceivedNudge?.isUnread != true)) {
      return;
    }
    final updated = current.copyWith(
      unreadNudgeCount: 0,
      latestReceivedNudge: current.latestReceivedNudge?.markRead(
        nowUtc().toIso8601String(),
      ),
    );
    state = state.copyWith(dashboard: updated);
    if (_lifecycle?.isLive == true) {
      try {
        await repo.markNudgesRead();
      } catch (_) {}
    }
    _syncDashboardToWidget(updated, force: true);
  }

  void _refreshDemoDashboard() {
    final (today, summary, goals, _) = readJournalTuple();
    final demo = BuddyTodayDashboard.demoSample(
      today: today,
      mySummary: summary,
      myGoals: goals,
      isBound: _demoBound,
      preferences: _demoPrefs,
      cooldownSeconds: state.cooldownRemainingSeconds,
      remainingToday: _demoRemainingToday,
      latestSent: _demoLastSent,
    );
    _applyDashboard(demo);
  }

  void _applyDashboard(BuddyTodayDashboard dashboard) {
    _startCooldownTimer(dashboard.nudgeCooldownSeconds);
    state = state.copyWith(
      loading: false,
      dashboard: dashboard,
      errorMessage: null,
      cooldownRemainingSeconds: dashboard.nudgeCooldownSeconds,
    );
    _syncDashboardToWidget(dashboard);
  }

  void _syncDashboardToWidget(
    BuddyTodayDashboard dashboard, {
    bool force = false,
  }) {
    final payload = dashboard.toWidgetSnapshot(nowUtc());
    final sig = payload.toContentSignatureJson();
    if (!force && sig == _lastWidgetSignature) return;
    _lastWidgetSignature = sig;

    final buddy = dashboard.buddy;
    final shareBuddyPhoto = buddy?.photosShared == true;
    final isLive = _lifecycle?.isLive == true;
    _enqueueWidgetIo(
      () => nativeBridge.syncBuddyWidget(
        snapshotJson: payload.toRawJson(),
        buddyThumbUrl: shareBuddyPhoto ? buddy?.latestMeal?.thumbUrl : null,
        buddyThumbKey: shareBuddyPhoto ? buddy?.latestMeal?.thumbKey : null,
        meThumbUrl: dashboard.me.latestMeal?.thumbUrl,
        meThumbKey: dashboard.me.latestMeal?.thumbKey,
        baseUrl: isLive ? _lifecycle!.baseUrl : null,
        widgetToken: isLive ? _activeWidgetToken : null,
      ),
    );
  }

  void _startCooldownTimer(int seconds) {
    _cooldownTimer?.cancel();
    if (seconds <= 0) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final next = state.cooldownRemainingSeconds - 1;
      if (next <= 0) timer.cancel();
      state = state.copyWith(cooldownRemainingSeconds: next > 0 ? next : 0);
    });
  }

  void _cancelTimers() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _journalDebounce?.cancel();
    _journalDebounce = null;
  }

  void _enqueueWidgetIo(Future<void> Function() task) {
    _widgetIoQueue = _widgetIoQueue.catchError((Object _) {}).then((_) async {
      try {
        await task();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _cancelTimers();
    unawaited(_tokenSub?.cancel());
    unawaited(_remoteSyncSub?.cancel());
    super.dispose();
  }
}
