import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/supplement_models.dart';
import '../network/secure_store.dart';
import '../state/app_state.dart';
import 'supplement_reminder_models.dart';
import 'supplement_reminder_planner.dart';
import 'supplement_reminder_service.dart';

/// Immutable UI & lifecycle state for local supplement reminders.
class SupplementReminderState {
  const SupplementReminderState({
    required this.preferences,
    this.scopeId = '',
    this.permissionStatus = ReminderPermissionStatus.unknown,
    this.scheduledCount = 0,
    this.syncing = false,
    this.pendingTap,
    this.lastConsumedTap,
  });

  final String scopeId;
  final SupplementReminderPreferences preferences;
  final ReminderPermissionStatus permissionStatus;
  final int scheduledCount;
  final bool syncing;
  final SupplementReminderTapEvent? pendingTap;
  final SupplementReminderTapEvent? lastConsumedTap;

  bool get isEffectiveEnabled =>
      preferences.masterEnabled &&
      permissionStatus == ReminderPermissionStatus.granted;

  SupplementReminderState copyWith({
    String? scopeId,
    SupplementReminderPreferences? preferences,
    ReminderPermissionStatus? permissionStatus,
    int? scheduledCount,
    bool? syncing,
    Object? pendingTap = _unset,
    Object? lastConsumedTap = _unset,
  }) {
    return SupplementReminderState(
      scopeId: scopeId ?? this.scopeId,
      preferences: preferences ?? this.preferences,
      permissionStatus: permissionStatus ?? this.permissionStatus,
      scheduledCount: scheduledCount ?? this.scheduledCount,
      syncing: syncing ?? this.syncing,
      pendingTap: identical(pendingTap, _unset)
          ? this.pendingTap
          : pendingTap as SupplementReminderTapEvent?,
      lastConsumedTap: identical(lastConsumedTap, _unset)
          ? this.lastConsumedTap
          : lastConsumedTap as SupplementReminderTapEvent?,
    );
  }
}

const Object _unset = Object();

/// Injectable notification gateway provider (overridden in tests).
final localNotificationGatewayProvider = Provider<LocalNotificationGateway>(
  (ref) => IosLocalNotificationGateway(),
);

/// Injectable UTC clock provider for deterministic scheduling tests.
final reminderClockProvider = Provider<DateTime Function()>(
  (ref) => () => DateTime.now().toUtc(),
);

/// Optional injectable [AppPreferences] for tests.
final reminderAppPreferencesProvider = Provider<AppPreferences?>(
  (ref) => null,
);

/// Standalone Riverpod controller observing [bodyTraceControllerProvider] so
/// supplement reminders stay completely decoupled from `app_state.dart` while
/// automatically reacting to login, logout, account switching, check-ins, and
/// supplement library edits.
final supplementReminderControllerProvider =
    StateNotifierProvider<SupplementReminderController, SupplementReminderState>(
      (ref) {
        final gateway = ref.watch(localNotificationGatewayProvider);
        final clock = ref.watch(reminderClockProvider);
        final prefs = ref.watch(reminderAppPreferencesProvider);
        final controller = SupplementReminderController(
          gateway: gateway,
          clock: clock,
          prefs: prefs,
        );

        ref.listen<(AppSessionMode, String, String?)>(
          bodyTraceControllerProvider.select(
            (s) => (s.mode, s.baseUrl, s.user?.id),
          ),
          (previous, next) {
            controller.onSessionChanged(ref.read(bodyTraceControllerProvider));
          },
        );

        ref.listen<(String, SupplementDashboard?)>(
          bodyTraceControllerProvider.select((s) => (s.today, s.supplements)),
          (previous, next) {
            controller.onSupplementsChanged(
              ref.read(bodyTraceControllerProvider),
            );
          },
        );

        controller.bootstrapFromState(ref.read(bodyTraceControllerProvider));
        return controller;
      },
    );

class SupplementReminderController
    extends StateNotifier<SupplementReminderState> {
  SupplementReminderController({
    required LocalNotificationGateway gateway,
    required this._clock,
    this._prefs,
  }) : _gateway = gateway,
       super(
         SupplementReminderState(
           preferences: SupplementReminderPreferences.defaults(),
           permissionStatus: gateway.isSupported
               ? ReminderPermissionStatus.unknown
               : ReminderPermissionStatus.unsupported,
         ),
       );

  final LocalNotificationGateway _gateway;
  final DateTime Function() _clock;
  AppPreferences? _prefs;

  Future<void> _queue = Future<void>.value();
  int _sessionGen = 0;
  int _tapSeq = 0;
  bool _gatewayInitialized = false;
  bool _launchPayloadChecked = false;
  bool _previouslyPrompted = false;

  AppSessionMode _latestMode = AppSessionMode.booting;
  String _latestToday = '';
  SupplementDashboard? _latestSupplements;
  String _cachedTodayDate = '';
  List<SupplementIntake> _cachedTodayIntakes = const [];
  final Map<int, String> _lastSyncedSignatures = <int, String>{};

  bool get isPlatformSupported => _gateway.isSupported;

  @visibleForTesting
  Future<void> flushQueueForTest() => _queue;

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _queue = _queue
        .catchError((Object _) {})
        .then((_) async {
          try {
            final result = await operation();
            if (!completer.isCompleted) completer.complete(result);
          } catch (error, stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          }
        });
    return completer.future;
  }

  Future<AppPreferences> _ensurePrefs() async {
    return _prefs ??= await AppPreferences.create();
  }

  Future<void> _ensureGatewayInitialized() async {
    if (!_gatewayInitialized) {
      await _gateway.initialize(onNotificationTap: _handleRawTapPayload);
      _gatewayInitialized = true;
    }
    if (!_launchPayloadChecked) {
      final launchPayload = await _gateway.getLaunchPayload();
      _launchPayloadChecked = true;
      if (launchPayload != null) {
        _handleRawTapPayload(launchPayload);
      }
    }
  }

  void _handleRawTapPayload(String? payload) {
    if (!mounted) return;
    final parsed = tryParseSupplementReminderPayload(payload);
    if (parsed == null) return;
    // Ignore stale tap payloads if the user has already signed out.
    if (_latestMode == AppSessionMode.signedOut) return;
    state = state.copyWith(
      pendingTap: SupplementReminderTapEvent(
        id: ++_tapSeq,
        mode: parsed.mode,
        slot: parsed.slot,
        isTest: parsed.isTest,
      ),
    );
  }

  /// Consumes a pending notification tap once [AppShell] is mounted.
  SupplementReminderTapEvent? consumePendingTap() {
    final pending = state.pendingTap;
    if (pending == null) return null;
    state = state.copyWith(pendingTap: null, lastConsumedTap: pending);
    return pending;
  }

  /// Attaches initial state when the provider is first created.
  void bootstrapFromState(BodyTraceState bodyState) {
    _captureBodySnapshot(bodyState);
    unawaited(_enqueue(() => _syncSessionChange(bodyState, isBoot: true)));
  }

  /// Triggered whenever `(mode, baseUrl, user?.id)` changes.
  void onSessionChanged(BodyTraceState bodyState) {
    _captureBodySnapshot(bodyState);
    unawaited(_enqueue(() => _syncSessionChange(bodyState, isBoot: false)));
  }

  /// Triggered whenever `(today, supplements)` changes.
  void onSupplementsChanged(BodyTraceState bodyState) {
    _captureBodySnapshot(bodyState);
    if (!bodyState.isAuthenticated || bodyState.supplements == null) return;
    final gen = _sessionGen;
    unawaited(
      _enqueue(() async {
        if (!mounted || gen != _sessionGen) return;
        await _reconcileInternal(forceInspectPending: false);
      }),
    );
  }

  /// Refreshes OS permission status and reconciles reminders on app resume
  /// (catches returning from iOS Settings and crossing midnight).
  Future<void> refreshOnResume(BodyTraceState bodyState) {
    _captureBodySnapshot(bodyState);
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen) return;
      await _ensureGatewayInitialized();
      if (!mounted || gen != _sessionGen) return;
      await _refreshPermissionInternal();
      if (!mounted || gen != _sessionGen) return;
      if (_latestMode == AppSessionMode.live ||
          _latestMode == AppSessionMode.demo) {
        await _reconcileInternal(forceInspectPending: true);
      }
    });
  }

  void _captureBodySnapshot(BodyTraceState bodyState) {
    _latestMode = bodyState.mode;
    if (_latestToday != bodyState.today) {
      _latestToday = bodyState.today;
      if (_cachedTodayDate != bodyState.today) {
        _cachedTodayDate = '';
        _cachedTodayIntakes = const [];
      }
    }
    final dash = bodyState.supplements;
    _latestSupplements = dash;
    if (dash != null && bodyState.today.isNotEmpty) {
      if (dash.date == bodyState.today) {
        _cachedTodayDate = bodyState.today;
        _cachedTodayIntakes = dash.intakes;
      } else {
        final fromWindow = dash.windowIntakes
            .where((e) => e.date == bodyState.today)
            .toList();
        if (fromWindow.isNotEmpty) {
          _cachedTodayDate = bodyState.today;
          _cachedTodayIntakes = fromWindow;
        } else {
          final todaySummary = dash.recentDays
              .where((d) => d.date == bodyState.today)
              .firstOrNull;
          if (todaySummary != null && todaySummary.taken == 0) {
            _cachedTodayDate = bodyState.today;
            _cachedTodayIntakes = const [];
          }
        }
      }
    }
  }

  Future<void> _syncSessionChange(
    BodyTraceState bodyState, {
    required bool isBoot,
  }) async {
    if (!mounted) return;
    await _ensureGatewayInitialized();
    if (!mounted) return;

    final prefsStore = await _ensurePrefs();
    _previouslyPrompted =
        prefsStore.getString(kReminderPermissionPromptedKey) == '1';
    if (!mounted) return;

    if (bodyState.mode == AppSessionMode.booting) {
      await _refreshPermissionInternal();
      return;
    }

    if (bodyState.mode == AppSessionMode.signedOut) {
      _sessionGen++;
      _cachedTodayDate = '';
      _cachedTodayIntakes = const [];
      _lastSyncedSignatures.clear();
      await _gateway.cancelAll();
      if (!mounted) return;
      final perm = await _gateway.checkPermission(
        previouslyPrompted: _previouslyPrompted,
      );
      if (!mounted) return;
      state = SupplementReminderState(
        scopeId: '',
        preferences: SupplementReminderPreferences.defaults(),
        permissionStatus: perm,
        scheduledCount: 0,
        syncing: false,
        pendingTap: null,
        lastConsumedTap: state.lastConsumedTap,
      );
      return;
    }

    final nextScope = supplementReminderScopeId(
      isDemo: bodyState.isDemo,
      baseUrl: bodyState.baseUrl,
      userId: bodyState.user?.id,
    );
    if (nextScope.isEmpty) return;

    final scopeChanged = nextScope != state.scopeId;
    if (scopeChanged) {
      _sessionGen++;
      final hadPreviousScope = state.scopeId.isNotEmpty;
      _lastSyncedSignatures.clear();
      if (hadPreviousScope && !isBoot) {
        // Switching accounts/origin/demo: scrub previous account's OS notifications.
        await _gateway.cancelAll();
        if (!mounted) return;
      }
      final raw = prefsStore.getString(supplementReminderStorageKey(nextScope));
      final loaded = SupplementReminderPreferences.fromJsonString(raw);
      final perm = await _gateway.checkPermission(
        previouslyPrompted: _previouslyPrompted,
      );
      if (!mounted) return;
      state = state.copyWith(
        scopeId: nextScope,
        preferences: loaded,
        permissionStatus: perm,
        scheduledCount: 0,
      );
    } else {
      await _refreshPermissionInternal();
      if (!mounted) return;
    }

    await _reconcileInternal(forceInspectPending: true);
  }

  Future<void> _refreshPermissionInternal() async {
    final perm = await _gateway.checkPermission(
      previouslyPrompted: _previouslyPrompted,
    );
    if (!mounted) return;
    if (perm != state.permissionStatus) {
      state = state.copyWith(permissionStatus: perm);
    }
  }

  /// Explicitly refreshes OS permission status (e.g. from Settings banner CTA).
  Future<ReminderPermissionStatus> refreshPermissionStatus() {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen) return state.permissionStatus;
      await _ensureGatewayInitialized();
      await _refreshPermissionInternal();
      if (!mounted || gen != _sessionGen) return state.permissionStatus;
      await _reconcileInternal(forceInspectPending: true);
      return state.permissionStatus;
    });
  }

  /// Opens the system notification settings screen for this app.
  Future<bool> openSystemNotificationSettings() =>
      _gateway.openSystemSettings();

  Future<void> _savePreferences(SupplementReminderPreferences next) async {
    final scope = state.scopeId;
    if (scope.isEmpty) return;
    final store = await _ensurePrefs();
    await store.setString(
      supplementReminderStorageKey(scope),
      next.toJsonString(),
    );
  }

  /// Toggles master supplement reminders on or off. Requests OS notification
  /// permission lazily on the first opt-in.
  Future<bool> setMasterEnabled(bool enabled) {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen || state.scopeId.isEmpty) return false;
      await _ensureGatewayInitialized();
      if (!mounted || gen != _sessionGen) return false;

      if (!enabled) {
        final next = state.preferences.copyWith(masterEnabled: false);
        state = state.copyWith(preferences: next, scheduledCount: 0);
        await _savePreferences(next);
        _lastSyncedSignatures.clear();
        await _gateway.cancelAll();
        return true;
      }

      if (_gateway.isSupported) {
        final ok = await _ensurePermissionGrantedInternal();
        if (!mounted || gen != _sessionGen) return false;
        if (!ok) return false;
      }

      var next = state.preferences.copyWith(masterEnabled: true);
      if (next.mode == SupplementReminderMode.bySlot) {
        next = next.seedBySlotIfNeeded(
          _latestSupplements?.supplements ?? const <SupplementItem>[],
        );
      }
      state = state.copyWith(preferences: next);
      await _savePreferences(next);
      await _reconcileInternal(forceInspectPending: true);
      return true;
    });
  }

  /// Switches between [SupplementReminderMode.eveningDigest] and
  /// [SupplementReminderMode.bySlot]. Seeds only active routine slots on the
  /// first transition into [SupplementReminderMode.bySlot].
  Future<void> setMode(SupplementReminderMode mode) {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen || state.scopeId.isEmpty) return;
      var next = state.preferences.copyWith(mode: mode);
      if (mode == SupplementReminderMode.bySlot) {
        next = next.seedBySlotIfNeeded(
          _latestSupplements?.supplements ?? const <SupplementItem>[],
        );
      }
      if (next == state.preferences) return;
      state = state.copyWith(preferences: next);
      await _savePreferences(next);
      await _reconcileInternal(forceInspectPending: false);
    });
  }

  /// Updates the clock time for [SupplementReminderMode.eveningDigest].
  Future<void> setEveningTime(ReminderTimeOfDay time) {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen || state.scopeId.isEmpty) return;
      final normalized = time.normalized();
      if (normalized == state.preferences.eveningTime) return;
      final next = state.preferences.copyWith(eveningTime: normalized);
      state = state.copyWith(preferences: next);
      await _savePreferences(next);
      await _reconcileInternal(forceInspectPending: false);
    });
  }

  /// Toggles an individual circadian slot. Enabling a slot when master is off
  /// also requests permission and turns master on for single-step ergonomics.
  Future<bool> setSlotEnabled(SupplementSlot slot, bool enabled) {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen || state.scopeId.isEmpty) return false;
      await _ensureGatewayInitialized();
      if (!mounted || gen != _sessionGen) return false;

      var next = state.preferences;
      if (enabled && !next.masterEnabled) {
        if (_gateway.isSupported) {
          final ok = await _ensurePermissionGrantedInternal();
          if (!mounted || gen != _sessionGen) return false;
          if (!ok) return false;
        }
        next = next.copyWith(masterEnabled: true);
      }

      next = next.updateSlot(slot, (c) => c.copyWith(enabled: enabled));
      state = state.copyWith(preferences: next);
      await _savePreferences(next);
      await _reconcileInternal(forceInspectPending: false);
      return true;
    });
  }

  /// Updates the clock time for one circadian slot.
  Future<void> setSlotTime(SupplementSlot slot, ReminderTimeOfDay time) {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen || state.scopeId.isEmpty) return;
      final normalized = time.normalized();
      if (state.preferences.configFor(slot).time == normalized) return;
      final next = state.preferences.updateSlot(
        slot,
        (c) => c.copyWith(time: normalized),
      );
      state = state.copyWith(preferences: next);
      await _savePreferences(next);
      await _reconcileInternal(forceInspectPending: false);
    });
  }

  /// Schedules a one-shot test reminder 1 minute from now for device verification.
  Future<({bool ok, String message})> scheduleTestReminder({
    Duration delay = const Duration(minutes: 1),
  }) {
    final gen = _sessionGen;
    return _enqueue(() async {
      if (!mounted || gen != _sessionGen) {
        return (ok: false, message: '当前会话已变更，请重试。');
      }
      if (!_gateway.isSupported) {
        return (ok: false, message: '当前设备暂未开启系统本地推送，请在 iOS 真机测试。');
      }
      await _ensureGatewayInitialized();
      if (!mounted || gen != _sessionGen) {
        return (ok: false, message: '当前会话已变更，请重试。');
      }
      final ok = await _ensurePermissionGrantedInternal();
      if (!mounted || gen != _sessionGen) {
        return (ok: false, message: '当前会话已变更，请重试。');
      }
      if (!ok) {
        return (ok: false, message: '系统通知未开启，请先前往系统设置允许 BodyTrace 通知。');
      }
      final testItem = SupplementReminderPlanner.buildTestNotification(
        mode: state.preferences.mode,
        nowUtc: _clock(),
        delay: delay,
      );
      await _gateway.schedule(testItem);
      return (ok: true, message: '已安排 1 分钟后测试提醒，锁屏即可查看。');
    });
  }

  Future<bool> _ensurePermissionGrantedInternal() async {
    final current = await _gateway.checkPermission(
      previouslyPrompted: _previouslyPrompted,
    );
    if (!mounted) return false;
    if (current == ReminderPermissionStatus.granted) {
      if (state.permissionStatus != current) {
        state = state.copyWith(permissionStatus: current);
      }
      return true;
    }

    final store = await _ensurePrefs();
    _previouslyPrompted = true;
    await store.setString(kReminderPermissionPromptedKey, '1');
    final granted = await _gateway.requestPermission();
    if (!mounted) return false;
    final resolved = granted
        ? ReminderPermissionStatus.granted
        : ReminderPermissionStatus.denied;
    state = state.copyWith(permissionStatus: resolved);
    return granted;
  }

  Future<void> _reconcileInternal({required bool forceInspectPending}) async {
    if (!mounted || state.scopeId.isEmpty) return;
    if (_latestMode != AppSessionMode.live &&
        _latestMode != AppSessionMode.demo) {
      return;
    }

    if (!_gateway.isSupported) {
      if (state.scheduledCount != 0) {
        state = state.copyWith(scheduledCount: 0);
      }
      return;
    }

    final prefs = state.preferences;
    if (!prefs.masterEnabled ||
        state.permissionStatus != ReminderPermissionStatus.granted) {
      await _cancelManagedNotifications(
        forceInspectPending: forceInspectPending,
      );
      if (mounted && state.scheduledCount != 0) {
        state = state.copyWith(scheduledCount: 0);
      }
      return;
    }

    final dash = _latestSupplements;
    if (dash == null || _latestToday.isEmpty) {
      // Wait for initial supplement dashboard load before touching existing alarms.
      return;
    }

    final todayIntakes = SupplementReminderPlanner.extractTodayIntakes(
      dashboard: dash,
      todayYmd: _latestToday,
      cachedTodayIntakes: _cachedTodayDate == _latestToday
          ? _cachedTodayIntakes
          : null,
    );

    final plan = SupplementReminderPlanner.buildPlan(
      preferences: prefs,
      supplements: dash.supplements,
      todayIntakes: todayIntakes,
      todayYmd: _latestToday,
      nowUtc: _clock(),
    );

    final desiredById = <int, ScheduledSupplementNotification>{
      for (final item in plan) item.id: item,
    };

    Set<int> existingManagedIds;
    if (forceInspectPending) {
      final osPending = await _gateway.pendingIds();
      existingManagedIds = {
        ..._lastSyncedSignatures.keys,
        ...osPending.where(SupplementReminderIds.isManagedScheduleId),
      };
    } else {
      existingManagedIds = Set<int>.of(_lastSyncedSignatures.keys);
    }

    final toCancel = <int>[
      for (final id in existingManagedIds)
        if (!desiredById.containsKey(id)) id,
    ];
    final toSchedule = <ScheduledSupplementNotification>[
      for (final item in plan)
        if (forceInspectPending ||
            _lastSyncedSignatures[item.id] != item.signature)
          item,
    ];

    if (toCancel.isEmpty && toSchedule.isEmpty) {
      if (mounted && state.scheduledCount != plan.length) {
        state = state.copyWith(scheduledCount: plan.length);
      }
      return;
    }

    if (mounted) state = state.copyWith(syncing: true);
    try {
      for (final id in toCancel) {
        await _gateway.cancel(id);
        _lastSyncedSignatures.remove(id);
      }
      for (final item in toSchedule) {
        await _gateway.schedule(item);
        _lastSyncedSignatures[item.id] = item.signature;
      }
    } finally {
      if (mounted) {
        state = state.copyWith(syncing: false, scheduledCount: plan.length);
      }
    }
  }

  Future<void> _cancelManagedNotifications({
    required bool forceInspectPending,
  }) async {
    final ids = <int>{..._lastSyncedSignatures.keys};
    if (forceInspectPending) {
      final osPending = await _gateway.pendingIds();
      ids.addAll(osPending.where(SupplementReminderIds.isManagedScheduleId));
    }
    for (final id in ids) {
      await _gateway.cancel(id);
    }
    _lastSyncedSignatures.clear();
  }
}
