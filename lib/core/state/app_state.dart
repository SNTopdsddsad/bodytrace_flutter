import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../cache/local_snapshot_cache.dart';
import '../config/app_config.dart';
import '../ai/deepseek_config.dart';
import '../ai/deepseek_client.dart';
import '../ai/nutrition_drafts.dart';
import '../domain/reference_food_helper.dart';
import '../domain/supplement_helper.dart';
import '../domain/workout_helper.dart';
import '../models/workout_models.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, listEquals, visibleForTesting;
import 'package:flutter/material.dart' show ThemeMode;
import '../models/trend_models.dart';
import '../media/meal_sticker_regeneration.dart';
import '../media/sticker_cache_store.dart';
import '../native/sticker_cutout_service.dart';
import '../models/auth_models.dart';
import '../models/meal_models.dart';
import '../models/measurement_models.dart';
import '../models/profile_models.dart';
import '../models/supplement_models.dart';
import '../network/api_client.dart';
import '../network/debug_log_store.dart';
import '../network/secure_store.dart';
import '../repositories/auth_repository.dart';
import '../repositories/bodytrace_repository.dart';

part 'ai_actions.dart';
part 'supplement_library_actions.dart';
part 'trends_actions.dart';
part 'workout_actions.dart';
part 'demo_workouts.dart';
part 'food_library_actions.dart';
part 'meal_copy_actions.dart';
part 'meal_delete_actions.dart';
part 'meal_photo_actions.dart';
part 'measurement_actions.dart';
part 'demo_food_library.dart';

class MealSaveUnconfirmed extends ApiException {
  MealSaveUnconfirmed(String date, MealType mealType)
      : super(message: '记餐结果待确认，请先在日记中核对 $date 的${mealType.label}记录。');
}

/// Thrown when moving a meal entry succeeds in creating the new target-meal
/// record, but fails while removing the original entry.
class MealMovePartialException extends ApiException {
  const MealMovePartialException({
    required this.createdEntry,
    required super.message,
  });

  final MealEntry createdEntry;
}

enum AppSessionMode {
  booting,
  signedOut,
  demo,
  live,
}

ThemeMode? parseThemeMode(String? raw) => switch (raw) {
  'system' => ThemeMode.system,
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => null,
};

/// Lightweight one-shot feedback for offline cache fallbacks and reconnect attempts.
class OfflineNotice {
  const OfflineNotice({
    required this.id,
    required this.message,
    this.isError = false,
  });

  final int id;
  final String message;
  final bool isError;
}

/// Unified client state across all 4 tabs, supporting both Live BodyTrace API
/// mode and rich interactive offline Demo Preview mode.
class BodyTraceState {
  const BodyTraceState({
    required this.mode,
    required this.baseUrl,
    required this.selectedDate,
    required this.today,
    this.user,
    this.summary,
    this.measurements,
    this.supplements,
    this.goals = DailyGoals.defaults,
    this.profile = const UserProfile(),
    this.deepSeekKeyConfigured = false,
    this.busy = false,
    this.measurementRange = '30',
    this.measurementWriteBusy = false,
    this.measurementRangeBusy = false,
    this.pendingMeasurementDeletion,
    this.measurementNotice,
    this.supplementWriteBusy = false,
    this.trendsRevision = 0,
    this.workoutRevision = 0,
    this.workoutWriteBusy = false,
    this.foods = const [],
    this.recentFoods = const [],
    this.foodsLoaded = false,
    this.foodWriteBusy = false,
    this.recentMeals = const [],
    this.recentMealsDate,
    this.recentMealsError,
    this.mealCopyBusy = false,
    this.uncertainMealCopy,
    this.pendingMealDeletion,
    this.mealClearBusy = false,
    this.mealNotice,
    this.pendingPhotos = const [],
    this.activePhotoSlots = const {},
    this.photoGeneration = 0,
    this.photoClearing = false,
    this.demoPhotoBytes = const {},
    this.isOfflineCached = false,
    this.hasSavedSession = false,
    this.offlineNotice,
    this.accountRestoredNotice,
    this.themeMode = ThemeMode.system,
    this.captureDefaultMode = CaptureDefaultMode.lastUsed,
    this.errorMessage,
  });

  final AppSessionMode mode;
  final String baseUrl;
  final String selectedDate;
  final String today;
  final AuthUser? user;
  final DailySummary? summary;
  final MeasurementDashboard? measurements;
  final SupplementDashboard? supplements;
  final DailyGoals goals;
  final UserProfile profile;
  final bool deepSeekKeyConfigured;
  final bool busy;
  final String measurementRange;
  final bool measurementWriteBusy;
  final bool measurementRangeBusy;
  final PendingMeasurementDeletion? pendingMeasurementDeletion;
  final MeasurementNotice? measurementNotice;
  final bool supplementWriteBusy;
  final int trendsRevision;
  final int workoutRevision;
  final bool workoutWriteBusy;
  final List<FoodItem> foods;
  final List<FoodItem> recentFoods;
  final bool foodsLoaded;
  final bool foodWriteBusy;
  final List<RecentMealSummary> recentMeals;
  final String? recentMealsDate;
  final String? recentMealsError;
  final bool mealCopyBusy;
  final UncertainMealCopy? uncertainMealCopy;
  final PendingMealDeletion? pendingMealDeletion;
  final bool mealClearBusy;
  final MealNotice? mealNotice;
  final List<PendingMealPhoto> pendingPhotos;
  final Set<(String, MealType)> activePhotoSlots;
  final int photoGeneration;
  final bool photoClearing;
  final Map<String, Uint8List> demoPhotoBytes;
  final bool isOfflineCached;
  final bool hasSavedSession;
  final OfflineNotice? offlineNotice;
  final String? accountRestoredNotice;
  final ThemeMode themeMode;
  final CaptureDefaultMode captureDefaultMode;

  List<PendingMealPhoto> pendingPhotosFor(String date, MealType type) =>
      pendingPhotos.where((p) => p.slot.date == date && p.slot.mealType == type).toList();
  bool photosBusyFor(String date, MealType type) => activePhotoSlots.contains((date, type));
  int remainingPhotoCapacity(String date, MealType type) {
    if (summary == null || summary!.date != date) return 0;
    final group = summary!.byMeal.where((g) => g.mealType == type).firstOrNull;
    return (6 - (group?.photos.length ?? 0)).clamp(0, 6);
  }
  final String? errorMessage;

  bool get isDemo => mode == AppSessionMode.demo;
  bool get isAuthenticated =>
      mode == AppSessionMode.demo || mode == AppSessionMode.live;

  BodyTraceState copyWith({
    AppSessionMode? mode,
    String? baseUrl,
    String? selectedDate,
    String? today,
    Object? user = _unset,
    Object? summary = _unset,
    Object? measurements = _unset,
    Object? supplements = _unset,
    DailyGoals? goals,
    UserProfile? profile,
    bool? deepSeekKeyConfigured,
    bool? busy,
    String? measurementRange,
    bool? measurementWriteBusy,
    bool? measurementRangeBusy,
    Object? pendingMeasurementDeletion = _unset,
    Object? measurementNotice = _unset,
    bool? supplementWriteBusy,
    int? trendsRevision,
    int? workoutRevision,
    bool? workoutWriteBusy,
    List<FoodItem>? foods,
    List<FoodItem>? recentFoods,
    bool? foodsLoaded,
    bool? foodWriteBusy,
    List<RecentMealSummary>? recentMeals,
    Object? recentMealsDate = _unset,
    Object? recentMealsError = _unset,
    bool? mealCopyBusy,
    Object? uncertainMealCopy = _unset,
    Object? pendingMealDeletion = _unset,
    bool? mealClearBusy,
    Object? mealNotice = _unset,
    List<PendingMealPhoto>? pendingPhotos,
    Set<(String, MealType)>? activePhotoSlots,
    int? photoGeneration,
    bool? photoClearing,
    Map<String, Uint8List>? demoPhotoBytes,
    bool? isOfflineCached,
    bool? hasSavedSession,
    Object? offlineNotice = _unset,
    Object? accountRestoredNotice = _unset,
    ThemeMode? themeMode,
    CaptureDefaultMode? captureDefaultMode,
    Object? errorMessage = _unset,
  }) {
    return BodyTraceState(
      mode: mode ?? this.mode,
      baseUrl: baseUrl ?? this.baseUrl,
      selectedDate: selectedDate ?? this.selectedDate,
      today: today ?? this.today,
      user: identical(user, _unset) ? this.user : user as AuthUser?,
      summary:
          identical(summary, _unset) ? this.summary : summary as DailySummary?,
      measurements: identical(measurements, _unset)
          ? this.measurements
          : measurements as MeasurementDashboard?,
      supplements: identical(supplements, _unset)
          ? this.supplements
          : supplements as SupplementDashboard?,
      goals: goals ?? this.goals,
      profile: profile ?? this.profile,
      deepSeekKeyConfigured:
          deepSeekKeyConfigured ?? this.deepSeekKeyConfigured,
      busy: busy ?? this.busy,
      measurementRange: measurementRange ?? this.measurementRange,
      measurementWriteBusy: measurementWriteBusy ?? this.measurementWriteBusy,
      measurementRangeBusy: measurementRangeBusy ?? this.measurementRangeBusy,
      pendingMeasurementDeletion: identical(pendingMeasurementDeletion, _unset)
          ? this.pendingMeasurementDeletion
          : pendingMeasurementDeletion as PendingMeasurementDeletion?,
      measurementNotice: identical(measurementNotice, _unset)
          ? this.measurementNotice
          : measurementNotice as MeasurementNotice?,
      supplementWriteBusy: supplementWriteBusy ?? this.supplementWriteBusy,
      trendsRevision: trendsRevision ?? this.trendsRevision,
      workoutRevision: workoutRevision ?? this.workoutRevision,
      workoutWriteBusy: workoutWriteBusy ?? this.workoutWriteBusy,
      foods: foods ?? this.foods,
      recentFoods: recentFoods ?? this.recentFoods,
      foodsLoaded: foodsLoaded ?? this.foodsLoaded,
      foodWriteBusy: foodWriteBusy ?? this.foodWriteBusy,
      recentMeals: recentMeals ?? this.recentMeals,
      recentMealsDate: identical(recentMealsDate, _unset)
          ? this.recentMealsDate : recentMealsDate as String?,
      recentMealsError: identical(recentMealsError, _unset)
          ? this.recentMealsError : recentMealsError as String?,
      mealCopyBusy: mealCopyBusy ?? this.mealCopyBusy,
      uncertainMealCopy: identical(uncertainMealCopy, _unset)
          ? this.uncertainMealCopy : uncertainMealCopy as UncertainMealCopy?,
      pendingMealDeletion: identical(pendingMealDeletion, _unset)
          ? this.pendingMealDeletion
          : pendingMealDeletion as PendingMealDeletion?,
      mealClearBusy: mealClearBusy ?? this.mealClearBusy,
      mealNotice: identical(mealNotice, _unset)
          ? this.mealNotice
          : mealNotice as MealNotice?,
      pendingPhotos: pendingPhotos ?? this.pendingPhotos,
      activePhotoSlots: activePhotoSlots ?? this.activePhotoSlots,
      photoGeneration: photoGeneration ?? this.photoGeneration,
      photoClearing: photoClearing ?? this.photoClearing,
      demoPhotoBytes: demoPhotoBytes ?? this.demoPhotoBytes,
      isOfflineCached: isOfflineCached ?? this.isOfflineCached,
      hasSavedSession: hasSavedSession ?? this.hasSavedSession,
      offlineNotice: identical(offlineNotice, _unset)
          ? this.offlineNotice
          : offlineNotice as OfflineNotice?,
      accountRestoredNotice: identical(accountRestoredNotice, _unset)
          ? this.accountRestoredNotice
          : accountRestoredNotice as String?,
      themeMode: themeMode ?? this.themeMode,
      captureDefaultMode: captureDefaultMode ?? this.captureDefaultMode,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

const Object _unset = Object();

final secureStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

final localSnapshotCacheProvider = Provider<LocalSnapshotCache>(
  (ref) => LocalSnapshotCache(),
);

/// Optional preloaded [AppPreferences] injected in `main()` so persisted UI
/// preferences like [ThemeMode] take effect from the very first frame.
final appPreferencesProvider = Provider<AppPreferences?>((ref) => null);

final bodyTraceControllerProvider =
    StateNotifierProvider<BodyTraceController, BodyTraceState>((ref) {
  final store = ref.watch(secureStoreProvider);
  final snapshotCache = ref.watch(localSnapshotCacheProvider);
  final prefs = ref.watch(appPreferencesProvider);
  return BodyTraceController(
    secureStore: store,
    prefs: prefs,
    snapshotCache: snapshotCache,
  );
});

class BodyTraceController extends StateNotifier<BodyTraceState> {
  BodyTraceController({
    required this._secureStore,
    this._prefs,
    BodyTraceApiClient? apiClient,
    DeepSeekClient? aiClient,
    StickerCacheStore? stickerCache,
    StickerCutoutService? stickerCutout,
    StickerSourceBytesFetcher? stickerSourceFetcher,
    bool? debugHttpStickerRegenOverride,
    LocalSnapshotCache? snapshotCache,
    DateTime Function()? nowUtc,
    this.mealDeleteUndoWindow = const Duration(milliseconds: 4500),
    bool autoBootstrap = true,
  })  : _stickerCache = stickerCache ?? StickerCacheStore(),
        _stickerCutout = stickerCutout ?? const StickerCutoutService(),
        _snapshotCache = snapshotCache ?? LocalSnapshotCache(),
        _nowUtc = nowUtc ?? (() => DateTime.now().toUtc()),
        // ignore: prefer_initializing_formals
        _stickerSourceFetcher = stickerSourceFetcher,
        // ignore: prefer_initializing_formals
        _debugHttpStickerRegenOverride = debugHttpStickerRegenOverride,
        _uuid = const Uuid(),
        super(
          BodyTraceState(
            mode: autoBootstrap
                ? AppSessionMode.booting
                : AppSessionMode.signedOut,
            baseUrl: AppConfig.defaultBaseUrl(),
            selectedDate: BizDate.today(),
            today: BizDate.today(),
            themeMode:
                parseThemeMode(_prefs?.getString(StorageKeys.themeMode)) ??
                ThemeMode.system,
            captureDefaultMode:
                CaptureDefaultMode.tryParse(
                  _prefs?.getString(StorageKeys.captureDefaultMode),
                ) ??
                CaptureDefaultMode.lastUsed,
          ),
        ) {
    _aiClient = aiClient ?? DeepSeekClient();
    _api = apiClient ?? BodyTraceApiClient(baseUrl: state.baseUrl);
    _api.onUnauthorized = _handleUnauthorized;
    _authRepo = AuthRepository(_api);
    _repo = BodyTraceRepository(_api, uuid: _uuid);
    final savedCaptureMode = CaptureMode.tryParse(
      _prefs?.getString(StorageKeys.lastCaptureMode),
    );
    if (savedCaptureMode != null) {
      _lastCaptureMode = savedCaptureMode;
    }
    if (autoBootstrap) {
      Future<void>.microtask(bootstrap);
    }
  }

  final SecureKeyValueStore _secureStore;
  late final DeepSeekClient _aiClient;
  DeepSeekConfig? _aiConfig;
  final _aiRequests = <CancelToken>{};
  AiConversation _conversation = AiConversation();
  bool _legacyAiKey = false;
  final StickerCacheStore _stickerCache;
  final StickerCutoutService _stickerCutout;
  final StickerSourceBytesFetcher? _stickerSourceFetcher;
  final bool? _debugHttpStickerRegenOverride;
  final LocalSnapshotCache _snapshotCache;
  final DateTime Function() _nowUtc;
  AccountSnapshot? _snapshot;
  Future<void>? _snapshotQueue;
  int _offlineNoticeId = 0;
  int _verifySeq = 0;
  bool _reconnecting = false;
  final Duration mealDeleteUndoWindow;
  Timer? _pendingMealDeleteTimer;
  PendingMealDeletion? _pendingMealDelete;
  Future<void>? _pendingMealDeleteFlush;
  int _pendingMealDeleteToken = 0;
  int _mealNoticeId = 0;
  int _measurementRangeLoad = 0;
  Timer? _pendingMeasurementDeleteTimer;
  PendingMeasurementDeletion? _pendingMeasurementDelete;
  Future<void>? _pendingMeasurementDeleteFlush;
  int _pendingMeasurementDeleteToken = 0;
  int _measurementNoticeId = 0;
  ({String fingerprint, String requestId})? _pendingMeasurementCreate;
  final _demoMeasurements = <MeasurementEntry>[];
  final _stickerWrites = StreamController<String>.broadcast();
  final _photoRuns = <(String, MealType), CancelToken>{};
  final _stickerRegenQueue = <String, MealPhoto>{};
  final _failedStickerRegenIds = <String>{};
  final _inFlightStickerRegen =
      <String, ({int dateEpoch, Future<Uint8List?> task})>{};
  bool _stickerRegenDraining = false;
  Future<void> _photoCacheQueue = Future.value();
  int _photoGeneration = 0;
  AppPreferences? _prefs;
  CaptureMode _lastCaptureMode = CaptureMode.camera;
  bool _captureModeTouched = false;
  bool _themeModeTouched = false;
  bool _captureDefaultTouched = false;
  CaptureMode get lastCaptureMode => _lastCaptureMode;

  /// Resolves the initial mode when opening `QuickCaptureScreen` from the
  /// center `+` button without an explicit target mode.
  CaptureMode resolveDefaultCaptureMode() => switch (state.captureDefaultMode) {
    CaptureDefaultMode.lastUsed => _lastCaptureMode,
    CaptureDefaultMode.input => CaptureMode.input,
    CaptureDefaultMode.camera => CaptureMode.camera,
  };

  Future<void> setLastCaptureMode(CaptureMode mode) async {
    _captureModeTouched = true;
    _lastCaptureMode = mode;
    try {
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(
        StorageKeys.lastCaptureMode,
        _lastCaptureMode.name,
      );
    } catch (_) {
      // Non-critical UI preference; keep in-memory choice even if persistence fails.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeModeTouched = true;
    state = state.copyWith(themeMode: mode);
    try {
      _prefs ??= await AppPreferences.create();
      if (!mounted) return;
      await _prefs!.setString(StorageKeys.themeMode, state.themeMode.name);
    } catch (_) {
      // Non-critical UI preference; keep in-memory choice even if persistence fails.
    }
  }

  Future<void> setCaptureDefaultMode(CaptureDefaultMode mode) async {
    _captureDefaultTouched = true;
    state = state.copyWith(captureDefaultMode: mode);
    try {
      _prefs ??= await AppPreferences.create();
      if (!mounted) return;
      await _prefs!.setString(
        StorageKeys.captureDefaultMode,
        state.captureDefaultMode.name,
      );
    } catch (_) {
      // Non-critical UI preference; keep in-memory choice even if persistence fails.
    }
  }
  final Uuid _uuid;
  late final BodyTraceApiClient _api;
  late final AuthRepository _authRepo;
  late final BodyTraceRepository _repo;
  static const String _kLastRestoredNoticeAckKey =
      'bodytrace.account.last_restored_ack';

  int _sessionEpoch = 0;
  int _dateEpoch = 0;
  int _dayLoad = 0;
  int _fullLoad = 0;
  int _historyLoad = 0;
  int _catalogLoad = 0;
  int _recentsLoad = 0;
  bool _foodsPrewarming = false;
  bool _clearingRecords = false;
  bool _deletingAccountInFlight = false;
  bool _pendingRestorationCheckOnFreshLogin = false;
  final Set<String> _acknowledgedRestorationKeys = <String>{};
  final _demoDays = <String, DailySummary>{};
  final _demoIntakes = <String, SupplementIntake>{};
  final _demoWorkouts = _DemoWorkouts();
  _PendingExercise? _pendingWorkoutExercise;
  final _pendingWorkoutLogs = <(String,String),_PendingWorkoutLog>{};
  final _uncertainExerciseFields = <String,Set<String>>{};
  int _workoutLogGeneration = 0;
  int get workoutLogGeneration => _workoutLogGeneration;
  PendingSupplementCreate? _pendingCreate;
  final _uncertainSupplementFields = <String, Set<String>>{};
  final _pendingAsNeeded = <(String, String), ({String requestId, double quantity})>{};
  int get sessionGeneration => _sessionEpoch;
  void _invalidateTrends() =>
      state = state.copyWith(trendsRevision: state.trendsRevision + 1);
  // Only the controller's library (including its food and reuse actions) writes state.
  BodyTraceState get _data => state;
  set _data(BodyTraceState value) => state = value;
  Future<void> _authStorage = Future.value();

  bool _currentSession(int epoch) => mounted && _sessionEpoch == epoch;
  bool _currentDay(int session, int day) =>
      _currentSession(session) && _dateEpoch == day;

  @override
  void dispose() {
    _cancelPendingMealDeleteLocal();
    _cancelPendingMeasurementDeleteLocal();
    _resetAiMemory();
    _aiClient.close();
    _invalidatePhotoWork();
    unawaited(_stickerWrites.close());
    super.dispose();
  }

  // An old logout must finish deleting the token before a new login saves one.
  Future<void> _changeAuthStorage(Future<void> Function() change) {
    final result = _authStorage.then((_) => change());
    _authStorage = result.catchError((Object _) {});
    return result;
  }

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

  @visibleForTesting
  Future<void> flushSnapshotQueueForTest() =>
      _snapshotQueue ?? Future<void>.value();

  void _emitOfflineNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    state = state.copyWith(
      offlineNotice: OfflineNotice(
        id: ++_offlineNoticeId,
        message: message,
        isError: isError,
      ),
    );
  }

  void _updateMemorySnapshotDay({
    DailySummary? summary,
    SupplementDashboard? supplements,
  }) {
    final current = _snapshot;
    if (current == null || state.mode != AppSessionMode.live) return;
    final user = state.user;
    if (user == null ||
        current.user.id != user.id ||
        current.origin != normalizeSnapshotOrigin(state.baseUrl)) {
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
      today: state.today,
      summariesByDate: nextSummaries,
      supplementsByDate: nextSupplements,
    );
  }

  void _updateMemorySnapshotFoods() {
    final current = _snapshot;
    if (current == null || state.mode != AppSessionMode.live) return;
    final user = state.user;
    if (user == null ||
        current.user.id != user.id ||
        current.origin != normalizeSnapshotOrigin(state.baseUrl)) {
      return;
    }
    _snapshot = current.copyWith(
      foods: state.foods,
      recentFoods: state.recentFoods,
      foodsLoaded: state.foodsLoaded,
    );
  }

  Future<void> _persistSnapshot({
    DailySummary? summaryOverride,
    SupplementDashboard? supplementsOverride,
  }) async {
    if (!mounted ||
        state.mode != AppSessionMode.live ||
        state.isOfflineCached ||
        _clearingRecords ||
        _pendingMealDelete != null ||
        _pendingMeasurementDelete != null) {
      return;
    }
    final user = state.user;
    if (user == null || user.id.trim().isEmpty) return;
    final epoch = _sessionEpoch;
    final origin = normalizeSnapshotOrigin(state.baseUrl);
    final previous =
        (_snapshot != null &&
            _snapshot!.origin == origin &&
            _snapshot!.user.id == user.id)
        ? _snapshot
        : null;

    final nextSummaries = Map<String, DailySummary>.of(
      previous?.summariesByDate ?? const {},
    );
    final summary = summaryOverride ?? state.summary;
    if (summary != null && summary.date.isNotEmpty) {
      nextSummaries[summary.date] = AccountSnapshot.stripSummaryPhotoUrls(
        summary,
      );
    }

    final nextSupplements = Map<String, SupplementDashboard>.of(
      previous?.supplementsByDate ?? const {},
    );
    final supplements = supplementsOverride ?? state.supplements;
    if (supplements != null && supplements.date.isNotEmpty) {
      nextSupplements[supplements.date] = supplements;
    }

    final nextSnapshot = AccountSnapshot(
      origin: origin,
      user: user,
      today: state.today,
      savedAtUtc: DateTime.now().toUtc().toIso8601String(),
      summariesByDate: nextSummaries,
      supplementsByDate: nextSupplements,
      goals: state.goals,
      profile: state.profile,
      measurements: state.measurements ?? previous?.measurements,
      foods: state.foodsLoaded ? state.foods : (previous?.foods ?? state.foods),
      recentFoods: state.foodsLoaded || state.recentFoods.isNotEmpty
          ? state.recentFoods
          : (previous?.recentFoods ?? const []),
      foodsLoaded: state.foodsLoaded || (previous?.foodsLoaded ?? false),
    );
    _snapshot = nextSnapshot;

    await _queueSnapshot(() async {
      if (!_currentSession(epoch)) return;
      await _snapshotCache.write(origin, user.id, nextSnapshot);
    }).catchError((Object _) {});
  }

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
    _sessionEpoch++;
    _verifySeq++;
    _demoDays.clear();
    _demoIntakes.clear();
    _demoMeasurements.clear();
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
        _queueSnapshot(() => _snapshotCache.clearAll()).catchError((Object _) {}),
      );
    }
    final today = BizDate.today();
    state = BodyTraceState(
      mode: AppSessionMode.signedOut,
      photoGeneration: _photoGeneration,
      baseUrl: baseUrl ?? state.baseUrl,
      today: today,
      selectedDate: today,
      hasSavedSession: hasSavedSession,
      isOfflineCached: false,
      themeMode: state.themeMode,
      captureDefaultMode: state.captureDefaultMode,
      errorMessage: message,
    );
  }

  Future<void> bootstrap() async {
    final session = _sessionEpoch;
    _prefs ??= await AppPreferences.create();
    if (!_currentSession(session)) return;
    if (!_captureModeTouched) {
      final savedCaptureMode = CaptureMode.tryParse(
        _prefs?.getString(StorageKeys.lastCaptureMode),
      );
      if (savedCaptureMode != null) {
        _lastCaptureMode = savedCaptureMode;
      }
    }
    var restoredThemeMode = state.themeMode;
    if (!_themeModeTouched) {
      final savedTheme = parseThemeMode(
        _prefs?.getString(StorageKeys.themeMode),
      );
      if (savedTheme != null) {
        restoredThemeMode = savedTheme;
      }
    }
    var restoredCaptureDefault = state.captureDefaultMode;
    if (!_captureDefaultTouched) {
      final savedDefault = CaptureDefaultMode.tryParse(
        _prefs?.getString(StorageKeys.captureDefaultMode),
      );
      if (savedDefault != null) {
        restoredCaptureDefault = savedDefault;
      }
    }
    if (restoredThemeMode != state.themeMode ||
        restoredCaptureDefault != state.captureDefaultMode) {
      state = state.copyWith(
        themeMode: restoredThemeMode,
        captureDefaultMode: restoredCaptureDefault,
      );
    }
    final savedUrl = _prefs?.getString(StorageKeys.apiBaseUrl);
    final invalidSavedUrl =
        savedUrl != null && AppConfig.serverUri(savedUrl) == null;
    final baseUrl = (savedUrl != null && !invalidSavedUrl)
        ? AppConfig.normalizeBaseUrl(savedUrl)
        : AppConfig.defaultBaseUrl();
    _api.setBaseUrl(baseUrl);

    await _removeLegacyAiKeys();
    final token = await _secureStore.read(StorageKeys.authToken);
    if (!_currentSession(session)) return;
    final today = BizDate.today();

    state = state.copyWith(
      baseUrl: baseUrl,
      today: today,
      selectedDate: today,
      deepSeekKeyConfigured: false,
    );

    if (invalidSavedUrl) {
      _resetSession(message: '之前保存的服务端地址无效，请确认地址后重新登录。');
      await _changeAuthStorage(() async {
        await _deleteSessionKeys();
        await _prefs!.remove(StorageKeys.apiBaseUrl);
      });
      await _snapshotQueue;
      return;
    }
    if (token == null || token.trim().isEmpty) {
      _snapshot = null;
      state = state.copyWith(
        mode: AppSessionMode.signedOut,
        busy: false,
        hasSavedSession: false,
        isOfflineCached: false,
      );
      return;
    }

    _api.setBearerToken(token);
    final origin = normalizeSnapshotOrigin(baseUrl);
    final cached = await _queueSnapshot(
      () => _snapshotCache.readLatestForOrigin(origin),
    ).catchError((Object _) => null);
    if (!_currentSession(session)) return;

    final hasCachedSnapshot = cached != null;
    if (hasCachedSnapshot) {
      final pending = await _recoverPendingMealPhotos(baseUrl, cached.user.id);
      if (!_currentSession(session)) return;
      _snapshot = cached;
      state = state.copyWith(
        mode: AppSessionMode.live,
        user: cached.user,
        summary: cached.summaryFor(today),
        measurements: cached.measurements,
        supplements: cached.supplementsFor(today),
        goals: cached.goals,
        profile: cached.profile,
        foods: cached.foods,
        recentFoods: cached.recentFoods,
        foodsLoaded: cached.foodsLoaded,
        pendingPhotos: pending,
        isOfflineCached: true,
        hasSavedSession: false,
        busy: false,
        errorMessage: null,
      );
    }

    await _verifySessionAndSync(
      token: token,
      baseUrl: baseUrl,
      session: session,
      hadSnapshot: hasCachedSnapshot,
      emitOfflineFailureNotice: false,
    );
  }

  Future<bool> _verifySessionAndSync({
    required String token,
    required String baseUrl,
    required int session,
    required bool hadSnapshot,
    required bool emitOfflineFailureNotice,
  }) async {
    var activeVerify = ++_verifySeq;
    var activeSession = session;
    var canKeepOfflineSnapshot = hadSnapshot;
    bool isCurrentVerify() =>
        _currentSession(activeSession) && activeVerify == _verifySeq;

    _api.setBearerToken(token);
    try {
      final user = await _authRepo.getSession();
      if (!isCurrentVerify()) return false;
      if (user == null) {
        _resetSession();
        await _changeAuthStorage(_deleteSessionKeys);
        await _snapshotQueue;
        return false;
      }
      if (state.user != null && state.user!.id != user.id) {
        _resetSession(baseUrl: baseUrl);
        activeSession = _sessionEpoch;
        activeVerify = _verifySeq;
        canKeepOfflineSnapshot = false;
        await _snapshotQueue;
        if (!isCurrentVerify()) return false;
        _api.setBearerToken(token);
      }
      final pending = await _recoverPendingMealPhotos(baseUrl, user.id);
      if (!isCurrentVerify()) return false;
      await _restoreAiConfig(user.id, activeSession);
      if (!isCurrentVerify()) return false;
      state = state.copyWith(
        mode: AppSessionMode.live,
        user: user,
        pendingPhotos: pending,
        deepSeekKeyConfigured: _aiConfig != null,
        hasSavedSession: false,
        errorMessage: null,
      );
      final synced = await _refreshAllInternal(
        suppressErrorOnOfflineCache: state.isOfflineCached,
      );
      if (!isCurrentVerify()) return false;
      if (!synced && emitOfflineFailureNotice) {
        _emitOfflineNotice('暂未连上服务器，已继续展示上次同步内容。');
      }
      return synced;
    } catch (error) {
      if (!isCurrentVerify()) return false;
      if (error is ApiException && error.isUnauthorized) {
        _resetSession(message: '会话已过期，请重新登录。');
        await _changeAuthStorage(_deleteSessionKeys);
        await _snapshotQueue;
        return false;
      }
      // Keep token and cached snapshot on transient network/server errors.
      if (canKeepOfflineSnapshot ||
          (state.mode == AppSessionMode.live && state.isOfflineCached)) {
        state = state.copyWith(
          busy: false,
          isOfflineCached: true,
          hasSavedSession: false,
        );
        if (emitOfflineFailureNotice) {
          _emitOfflineNotice('暂未连上服务器，已继续展示上次同步内容。');
        }
        return false;
      }
      _resetSession(
        baseUrl: baseUrl,
        message: '暂未连上服务器，请检查网络后重试连接。',
        hasSavedSession: true,
        clearSnapshots: false,
      );
      return false;
    }
  }

  /// Retries connecting an offline-cached session or a saved signed-out token.
  Future<bool> reconnectSession() async {
    if (_reconnecting) return false;
    if (state.mode == AppSessionMode.signedOut) {
      if (!state.hasSavedSession) return false;
      _reconnecting = true;
      state = state.copyWith(busy: true, errorMessage: null);
      try {
        await bootstrap();
        return state.mode == AppSessionMode.live && !state.isOfflineCached;
      } finally {
        _reconnecting = false;
      }
    }
    if (state.mode != AppSessionMode.live) return false;
    if (!state.isOfflineCached) {
      await refreshAll();
      return state.errorMessage == null;
    }
    final session = _sessionEpoch;
    final token = await _secureStore.read(StorageKeys.authToken);
    if (!_currentSession(session)) return false;
    if (token == null || token.trim().isEmpty) {
      _resetSession(message: '会话已过期，请重新登录。');
      await _changeAuthStorage(_deleteSessionKeys);
      await _snapshotQueue;
      return false;
    }
    _reconnecting = true;
    state = state.copyWith(busy: true, errorMessage: null);
    try {
      return await _verifySessionAndSync(
        token: token,
        baseUrl: state.baseUrl,
        session: session,
        hadSnapshot: true,
        emitOfflineFailureNotice: true,
      );
    } finally {
      _reconnecting = false;
    }
  }

  Future<void> _handleUnauthorized() async {
    if (state.mode != AppSessionMode.live) return;
    // Let an in-flight `DELETE /api/v1/account` handle 401 so pending raw
    // photos are scrubbed and the 7-day grace-period notice is preserved.
    if (_deletingAccountInFlight) return;
    _resetSession(message: '会话已过期，请重新登录。');
    await _changeAuthStorage(_deleteSessionKeys);
    await _snapshotQueue;
  }

  Future<void> updateBaseUrl(String rawUrl) async {
    final normalized = AppConfig.normalizeBaseUrl(rawUrl);
    final uri = AppConfig.serverUri(normalized);
    if (uri == null) {
      throw const ApiException(message: '请输入完整的 HTTP 或 HTTPS 服务端地址。');
    }
    if (normalized == state.baseUrl) return;
    final changedOrigin = uri.origin != Uri.parse(state.baseUrl).origin;
    if (changedOrigin) {
      _resetSession(baseUrl: normalized);
    }
    _api.setBaseUrl(normalized);
    if (!changedOrigin) state = state.copyWith(baseUrl: normalized);
    await _changeAuthStorage(() async {
      if (changedOrigin) await _deleteSessionKeys();
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(StorageKeys.apiBaseUrl, normalized);
    });
    if (changedOrigin) await _snapshotQueue;
  }

  Future<void> _deleteSessionKeys() async {
    await _secureStore.delete(StorageKeys.authToken);
    await _secureStore.delete(StorageKeys.deepSeekConfig);
  }

  Future<void> sendPhoneOtp(String phone) async {
    await _authRepo.sendPhoneOtp(phone);
  }

  Future<void> signInWithPhoneOtp({
    required String phone,
    required String code,
  }) async {
    final epoch = ++_sessionEpoch;
    state = state.copyWith(busy: true, errorMessage: null);
    try {
      final session = await _authRepo.verifyPhoneOtp(
        phoneNumber: phone,
        code: code,
      );
      await _activateLiveSession(session, epoch);
    } catch (error) {
      if (!_currentSession(epoch)) return;
      state = state.copyWith(busy: false, errorMessage: _err(error));
      rethrow;
    }
  }

  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final epoch = ++_sessionEpoch;
    state = state.copyWith(busy: true, errorMessage: null);
    try {
      final session = await _authRepo.signInWithEmail(
        email: email,
        password: password,
      );
      await _activateLiveSession(session, epoch);
    } catch (error) {
      if (!_currentSession(epoch)) return;
      state = state.copyWith(busy: false, errorMessage: _err(error));
      rethrow;
    }
  }

  Future<void> _activateLiveSession(AuthSession session, int epoch) async {
    if (!_currentSession(epoch)) return;
    final url = state.baseUrl;
    await _changeAuthStorage(() async {
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(StorageKeys.apiBaseUrl, url);
      await _secureStore.write(StorageKeys.authToken, session.token);
    });
    if (!_currentSession(epoch)) return;
    _resetAiMemory();
    _resetSupplementWrites();
    _resetWorkoutSession();
    _snapshot = null;
    await _queueSnapshot(
      () => _snapshotCache.clearAll(),
    ).catchError((Object _) {});
    if (!_currentSession(epoch)) return;
    await _restoreAiConfig(session.user.id, epoch);
    if (!_currentSession(epoch)) return;
    _endPhotoSession();
    _clearingRecords = false;
    _deletingAccountInFlight = false;
    _pendingRestorationCheckOnFreshLogin = true;
    final pending = await _recoverPendingMealPhotos(url, session.user.id);
    if (!_currentSession(epoch)) return;
    _api.setBearerToken(session.token);
    final today = BizDate.today();
    state = BodyTraceState(
      mode: AppSessionMode.live,
      photoGeneration: _photoGeneration,
      baseUrl: url,
      today: today,
      selectedDate: today,
      deepSeekKeyConfigured: _aiConfig != null,
      user: session.user,
      pendingPhotos: pending,
      themeMode: state.themeMode,
      captureDefaultMode: state.captureDefaultMode,
    );
    await refreshAll();
  }

  void _maybeEmitAccountRestoredNotice({
    required String? userId,
    required String? deletionRestoredAt,
  }) {
    if (!mounted || userId == null || userId.trim().isEmpty) return;
    if (!isRecentAccountRestoration(deletionRestoredAt, nowUtc: _nowUtc())) {
      return;
    }
    final normalizedTs = deletionRestoredAt!.trim();
    final ackKey =
        '${normalizeSnapshotOrigin(state.baseUrl)}|${userId.trim()}|$normalizedTs';
    if (_acknowledgedRestorationKeys.contains(ackKey) ||
        _prefs?.getString(_kLastRestoredNoticeAckKey) == ackKey) {
      return;
    }
    _acknowledgedRestorationKeys.add(ackKey);
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(
        prefs
            .setString(_kLastRestoredNoticeAckKey, ackKey)
            .catchError((Object _) {}),
      );
    }
    state = state.copyWith(
      accountRestoredNotice: '欢迎回来，已自动撤销注销申请',
    );
  }

  /// Checks whether [deletionRestoredAt] from `GET /api/v1/profile` reflects a
  /// fresh grace-period cancellation restoration upon the current sign-in.
  static bool isRecentAccountRestoration(
    String? deletionRestoredAt, {
    DateTime? nowUtc,
  }) {
    if (deletionRestoredAt == null || deletionRestoredAt.trim().isEmpty) {
      return false;
    }
    final parsed = DateTime.tryParse(deletionRestoredAt.trim())?.toUtc();
    if (parsed == null) return false;
    final reference = (nowUtc ?? DateTime.now()).toUtc();
    final age = reference.difference(parsed);
    return age >= const Duration(minutes: -2) &&
        age <= const Duration(minutes: 10);
  }

  void clearAccountRestoredNotice() {
    if (!mounted || state.accountRestoredNotice == null) return;
    state = state.copyWith(accountRestoredNotice: null);
  }

  String? consumeAccountRestoredNotice() {
    final notice = state.accountRestoredNotice;
    if (notice == null || notice.isEmpty) return null;
    clearAccountRestoredNotice();
    return notice;
  }

  /// Launches rich interactive demo preview matching `docs/design.md`.
  void enterDemoMode() {
    if (state.mode == AppSessionMode.live) {
      unawaited(_changeAuthStorage(_deleteSessionKeys));
      unawaited(
        _queueSnapshot(() => _snapshotCache.clearAll()).catchError((Object _) {}),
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
    _clearingRecords = false;
    _resetSupplementWrites();
    _resetWorkoutSession();
    _api.setBearerToken(null);
    final today = BizDate.today();
    _demoWorkouts.seed(today);
    final fixtures = _DemoFixtures.build(today);
    _demoDays.clear();
    _demoIntakes.clear();
    _demoMeasurements
      ..clear()
      ..addAll(fixtures.measurements.entries);
    for (final entry in fixtures.supplements.windowIntakes) {
      _demoIntakes[entry.id] = entry;
    }
    for (final offset in [0, -1, -2, -7]) {
      final date = BizDate.shift(today, offset);
      _demoDays[date] = _DemoFixtures._summaryFor(date, fixtures.goals, isToday: offset == 0);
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
    state = BodyTraceState(
      baseUrl: state.baseUrl,
      mode: AppSessionMode.demo,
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
      recentFoods: [for (final id in ['salmon', 'salad', 'bun'])
        _demoFoods.firstWhere((food) => food.id == id)],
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
      themeMode: state.themeMode,
      captureDefaultMode: state.captureDefaultMode,
      errorMessage: null,
    );
  }

  Future<void> signOut() async {
    final live = state.mode == AppSessionMode.live;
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

  /// Submits a 7-day grace-period account deletion (`DELETE /api/v1/account`),
  /// wipes on-device tokens, BYOK AI keys, sticker cache, and offline snapshots,
  /// and returns to [LoginScreen] with a clear grace-period notice.
  Future<AccountDeletionResult> requestAccountDeletion() async {
    if (state.isDemo) {
      throw const ApiException(message: '演示模式无需注销账号。');
    }
    if (state.mode != AppSessionMode.live) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords ||
        _deletingAccountInFlight ||
        _pendingMealDeleteFlush != null ||
        _pendingMeasurementDeleteFlush != null ||
        _photoRuns.isNotEmpty ||
        state.activePhotoSlots.isNotEmpty ||
        state.measurementWriteBusy ||
        state.workoutWriteBusy ||
        state.supplementWriteBusy ||
        state.foodWriteBusy ||
        state.mealCopyBusy ||
        state.mealClearBusy ||
        _conversation.writing) {
      throw const ApiException(message: '请等待正在进行的操作完成后再申请注销。');
    }

    // Restore any staged Undo deletions locally (0 network writes) so a failed
    // deletion attempt never leaves local UI out of sync with the server.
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
    state = state.copyWith(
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
    if (_currentSession(epoch)) {
      _resetSession(
        message: '注销申请已提交：7 天内不登录将正式注销，期间重新登录可自动恢复账号。',
      );
    } else {
      _deletingAccountInFlight = false;
    }
    await _changeAuthStorage(_deleteSessionKeys);
    await _photoCacheQueue;
    await _snapshotQueue;
    return result;
  }

  /// Checks whether an uncertain `DELETE /api/v1/account` failure (`401` retry,
  /// `408` timeout, `5xx`, or dropped connection) actually succeeded in
  /// revoking the session on the server.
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
      // `null` means the server revoked our session token (`DELETE /api/v1/account` committed).
      return activeUser == null;
    } on ApiException catch (probeError) {
      return probeError.isUnauthorized;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncTodayIfChanged({
    String? nowToday,
    bool Function()? followToday,
  }) async {
    final previousToday = state.today;
    final localToday = nowToday ?? BizDate.today();
    if (!state.isAuthenticated || localToday == previousToday) return;

    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (state.isDemo) {
      final items = state.supplements!.supplements;
      state = state.copyWith(
        today: localToday,
        supplements: _demoSupplementDashboard(
          state.selectedDate,
          localToday,
          items,
        ),
      );
    } else {
      // The local clock signals a rollover. Only the server sets the live business date.
      await refreshAll();
    }
    if (_currentDay(session, day) &&
        state.today != previousToday &&
        state.selectedDate == previousToday &&
        (followToday?.call() ?? true)) {
      await selectDate(state.today);
    }
  }

  Future<void> refreshAll() async {
    if (state.mode != AppSessionMode.live) return;
    if (state.isOfflineCached && !_reconnecting) {
      await reconnectSession();
      return;
    }
    await _refreshAllInternal(suppressErrorOnOfflineCache: false);
  }

  Future<bool> _refreshAllInternal({
    required bool suppressErrorOnOfflineCache,
  }) async {
    if (state.mode != AppSessionMode.live) return false;

    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (state.mode != AppSessionMode.live) return false;
    }
    if (hasPendingMeasurementDeletion) {
      await flushPendingMeasurementDeletion();
      if (state.mode != AppSessionMode.live) return false;
    }

    final session = _sessionEpoch;
    final load = ++_dayLoad;
    final fullLoad = ++_fullLoad;
    final mealRevision = _mealWriteRevision;
    final priorSupplements = state.supplements;
    final range = state.measurementRange;
    state = state.copyWith(busy: true, errorMessage: null);
    final history = loadRecentMeals();
    try {
      final date = state.selectedDate;
      final results = await Future.wait<dynamic>([
        _repo.getSummary(date),
        _repo.getMeasurements(range: range),
        _repo.getSupplements(date),
        _repo.getGoals(),
        _repo.getProfile(),
      ]);
      if (!_currentSession(session) || fullLoad != _fullLoad) return false;
      final measurements = results[1] as MeasurementDashboard;
      final nextSummary = load == _dayLoad && mealRevision == _mealWriteRevision
          ? results[0] as DailySummary
          : state.summary;
      final nextSupplements =
          load == _dayLoad && identical(state.supplements, priorSupplements)
          ? results[2] as SupplementDashboard
          : state.supplements;
      final nextProfile = results[4] as UserProfile;
      state = state.copyWith(
        summary: nextSummary,
        measurements: measurements,
        supplements: nextSupplements,
        goals: results[3] as DailyGoals,
        profile: nextProfile,
        today: measurements.today.isNotEmpty ? measurements.today : state.today,
        isOfflineCached: false,
        hasSavedSession: false,
        busy: load == _dayLoad ? false : state.busy,
      );
      if (_pendingRestorationCheckOnFreshLogin) {
        _pendingRestorationCheckOnFreshLogin = false;
        _maybeEmitAccountRestoredNotice(
          userId: state.user?.id,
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
        state = state.copyWith(
          busy: false,
          isOfflineCached: true,
          errorMessage: null,
        );
      } else {
        state = state.copyWith(busy: false, errorMessage: _err(error));
      }
      return false;
    } finally {
      await history;
    }
  }

  Future<void> _prewarmFoodsIfNeeded(int session) async {
    if (!_currentSession(session) ||
        state.mode != AppSessionMode.live ||
        state.foodsLoaded ||
        _foodsPrewarming) {
      return;
    }
    _foodsPrewarming = true;
    try {
      await Future<void>.microtask(() async {
        if (!_currentSession(session) || state.foodsLoaded) return;
        await loadFoods(persistToDisk: false);
      });
    } catch (_) {
      // Best-effort low-priority background prewarm; never surface errors.
    } finally {
      if (_currentSession(session)) {
        _foodsPrewarming = false;
      }
    }
  }

  Future<void> selectDate(String ymd) async {
    if (!state.isAuthenticated) return;
    if (BizDate.isFuture(ymd, referenceToday: state.today)) return;
    final pendingDate = _pendingMealDelete?.date;
    if (pendingDate == ymd) {
      await flushPendingMealDeletion();
    } else if (_pendingMealDelete != null) {
      unawaited(flushPendingMealDeletion());
    }
    if (!state.isAuthenticated) return;
    final changed = state.selectedDate != ymd;
    if (changed) {
      for (final token in _photoRuns.values) { token.cancel(); }
      _dateEpoch++;
      resetAiConversationIfSettled(notify: false);
    }
    if (state.mode == AppSessionMode.demo) {
      state = state.copyWith(
        selectedDate: ymd,
        summary: _demoDays[ymd] ?? _emptyMealSummary(ymd, state.goals),
        supplements: state.supplements?.date == ymd
            ? state.supplements
            : _demoSupplementDashboard(
                ymd,
                state.today,
                state.supplements!.supplements,
              ),
        recentMeals: _demoMealHistory(ymd, _demoDays, state.foods),
        recentMealsDate: ymd,
        recentMealsError: null,
      );
      return;
    }
    final cachedSummary = _snapshot?.summaryFor(ymd);
    final cachedSupplements = _snapshot?.supplementsFor(ymd);
    final session = _sessionEpoch;
    final load = ++_dayLoad;
    state = state.copyWith(
      selectedDate: ymd,
      summary: changed ? cachedSummary : (state.summary ?? cachedSummary),
      supplements: changed
          ? cachedSupplements
          : (state.supplements ?? cachedSupplements),
      recentMeals: changed ? const [] : state.recentMeals,
      recentMealsDate: changed ? null : state.recentMealsDate,
      recentMealsError: null,
      busy: true,
      errorMessage: null,
    );
    final mealRevision = _mealWriteRevision;
    final priorSupplements = state.supplements;
    final history = loadRecentMeals();
    try {
      final results = await Future.wait<dynamic>([
        _repo.getSummary(ymd),
        _repo.getSupplements(ymd),
      ]);
      if (!_currentSession(session) || load != _dayLoad) return;
      final nextSummary = mealRevision == _mealWriteRevision
          ? results[0] as DailySummary
          : state.summary;
      final nextSupplements = identical(state.supplements, priorSupplements)
          ? results[1] as SupplementDashboard
          : state.supplements;
      state = state.copyWith(
        summary: nextSummary,
        supplements: nextSupplements,
        busy: false,
      );
      if (state.isOfflineCached) {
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
          state.summary?.date == ymd || state.supplements?.date == ymd;
      if (hasCachedDay) {
        state = state.copyWith(busy: false, errorMessage: null);
        _emitOfflineNotice('暂时无法刷新最新数据');
      } else {
        state = state.copyWith(busy: false, errorMessage: _err(error));
      }
    } finally {
      await history;
    }
  }

  // ---------------------------------------------------------------------------
  // Meal Actions
  // ---------------------------------------------------------------------------

  int _mealWriteRevision = 0;

  Future<MealEntry> _submitMealEntry(
    String date,
    MealType mealType,
    Future<MealEntry> request,
  ) async {
    final session = _sessionEpoch;
    try {
      final entry = await request;
      if (_currentSession(session)) _invalidateTrends();
      return entry;
    } on ApiException catch (error) {
      final status = error.statusCode;
      if (!_currentSession(session) ||
          (status != null && status != 408 && status < 500)) {
        rethrow;
      }
      _invalidateTrends();
      if (state.selectedDate == date) {
        _mealWriteRevision++;
        await _refreshAfterMealWrite(date, session, _dateEpoch, '记餐结果待确认');
      }
      throw MealSaveUnconfirmed(date, mealType);
    }
  }

  Future<void> logQuickSnapshotMeal({
    required MealType mealType,
    required String name,
    required double grams,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double carbsPer100g,
    required double fatPer100g,
  }) async {
    if (!state.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords) {
      throw const ApiException(message: '当前正在清空记录，请稍后再试。');
    }
    if (BizDate.isFuture(state.selectedDate, referenceToday: state.today)) {
      throw const ApiException(message: '不能记录未来日期的饮食。');
    }
    if (!grams.isFinite || grams < 1 || grams > 5000) {
      throw const ApiException(message: '请填写 1–5000 之间的克数。');
    }

    final date = state.selectedDate;
    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '请先登录。');
      }
    }
    final MealEntry entry;
    if (state.isDemo) {
      entry = MealEntry(
        id: _uuid.v4(),
        date: date,
        mealType: mealType,
        name: name.trim(),
        grams: grams,
        calories: NutritionMath.scaleFromPer100g(caloriesPer100g, grams),
        protein: NutritionMath.scaleFromPer100g(proteinPer100g, grams),
        carbs: NutritionMath.scaleFromPer100g(carbsPer100g, grams),
        fat: NutritionMath.scaleFromPer100g(fatPer100g, grams),
      );
    } else {
      entry = await _submitMealEntry(
        date,
        mealType,
        _repo.createMealSnapshot(
          date: date,
          mealType: mealType,
          name: name,
          grams: grams,
          caloriesPer100g: caloriesPer100g,
          proteinPer100g: proteinPer100g,
          carbsPer100g: carbsPer100g,
          fatPer100g: fatPer100g,
        ),
      );
      if (!_currentDay(session, day)) return;
    }
    _applyMealChange(entry.id, entry);
    if (state.isDemo) {
      await loadRecentMeals();
    } else {
      await Future.wait([_refreshAfterMealWrite(date, session, day, '餐食已保存'), loadRecentMeals()]);
    }
  }

  Future<MealEntry> updateMealGrams({
    required MealEntry entry,
    required double nextGrams,
  }) async {
    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }
    }
    final MealEntry updated;
    if (state.isDemo) {
      updated = entry.copyWith(
        grams: nextGrams,
        calories: NutritionMath.scaleSnapshotValue(
          previousValue: entry.calories,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
        protein: NutritionMath.scaleSnapshotValue(
          previousValue: entry.protein,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
        carbs: NutritionMath.scaleSnapshotValue(
          previousValue: entry.carbs,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
        fat: NutritionMath.scaleSnapshotValue(
          previousValue: entry.fat,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
      );
    } else {
      updated = await _repo.updateMealGrams(
        entryId: entry.id,
        grams: nextGrams,
      );
      if (_currentSession(session)) _invalidateTrends();
      if (!_currentDay(session, day) || entry.date != state.selectedDate) {
        return updated;
      }
    }
    _applyMealChange(updated.id, updated);
    if (!state.isDemo) {
      await Future.wait([_refreshAfterMealWrite(entry.date, session, day, '份量已更新'), loadRecentMeals()]);
    }
    return updated;
  }

  /// Moves [entry] to [targetMealType] without backend schema changes:
  /// creates a snapshot record in [targetMealType] first, and only after
  /// confirmation deletes the original entry. Throws [MealMovePartialException]
  /// if creation succeeds but deleting the original entry fails.
  Future<MealEntry> moveMealEntry({
    required MealEntry entry,
    required MealType targetMealType,
  }) async {
    if (entry.mealType == targetMealType) return entry;
    if (!state.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords || state.mealClearBusy) {
      throw const ApiException(message: '当前正在清空记录，请稍后再试。');
    }
    if (BizDate.isFuture(entry.date, referenceToday: state.today)) {
      throw const ApiException(message: '不能修改未来日期的饮食记录。');
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }
    }

    final MealEntry created;
    if (state.isDemo) {
      created = MealEntry(
        id: _uuid.v4(),
        date: entry.date,
        mealType: targetMealType,
        foodId: entry.foodId,
        name: entry.name,
        grams: entry.grams,
        calories: entry.calories,
        protein: entry.protein,
        carbs: entry.carbs,
        fat: entry.fat,
        createdAt: entry.createdAt,
      );
      if (entry.date == state.selectedDate) {
        _applyMealChange(entry.id, null);
        _applyMealChange(created.id, created);
        await loadRecentMeals();
      }
      return created;
    }

    final caloriesPer100g = NutritionMath.per100gFromTotal(
      entry.calories,
      entry.grams,
      max: 2000,
    );
    final proteinPer100g = NutritionMath.per100gFromTotal(
      entry.protein,
      entry.grams,
      max: 200,
    );
    final carbsPer100g = NutritionMath.per100gFromTotal(
      entry.carbs,
      entry.grams,
      max: 200,
    );
    final fatPer100g = NutritionMath.per100gFromTotal(
      entry.fat,
      entry.grams,
      max: 200,
    );

    try {
      created = await _repo.createMealSnapshot(
        date: entry.date,
        mealType: targetMealType,
        name: entry.name,
        grams: entry.grams,
        caloriesPer100g: caloriesPer100g,
        proteinPer100g: proteinPer100g,
        carbsPer100g: carbsPer100g,
        fatPer100g: fatPer100g,
      );
    } on ApiException catch (error) {
      final status = error.statusCode;
      if (_currentSession(session) &&
          (status == null || status == 408 || status >= 500)) {
        _invalidateTrends();
        if (state.selectedDate == entry.date) {
          _mealWriteRevision++;
          await _refreshAfterMealWrite(
            entry.date,
            session,
            day,
            '移动餐次结果待确认',
          );
        }
        throw ApiException(
          message:
              '移至${targetMealType.label}结果待确认，原${entry.mealType.label}记录未删除，请先返回食光页核对。',
        );
      }
      rethrow;
    }

    if (!_currentSession(session)) {
      throw const ApiException(message: '会话已变更，请重新操作。');
    }
    _invalidateTrends();

    try {
      await _repo.deleteMeal(entry.id);
    } catch (error) {
      final alreadyRemoved = error is ApiException && error.statusCode == 404;
      if (!alreadyRemoved) {
        if (_currentDay(session, day) && entry.date == state.selectedDate) {
          _applyMealChange(created.id, created);
          await Future.wait([
            _refreshAfterMealWrite(entry.date, session, day, '已写入目标餐次'),
            loadRecentMeals(),
          ]);
        }
        throw MealMovePartialException(
          createdEntry: created,
          message:
              '已写入${targetMealType.label}，但移除原${entry.mealType.label}记录失败，请返回食光页手动删除原条目避免重复。',
        );
      }
    }

    if (!_currentSession(session)) {
      throw const ApiException(message: '会话已变更，请重新操作。');
    }
    if (!_currentDay(session, day) || entry.date != state.selectedDate) {
      return created;
    }
    _applyMealChange(entry.id, null);
    _applyMealChange(created.id, created);
    await Future.wait([
      _refreshAfterMealWrite(entry.date, session, day, '餐次已更新'),
      loadRecentMeals(),
    ]);
    return created;
  }

  Future<void> deleteMealEntry(String entryId) async {
    if (_pendingMealDelete?.entry.id == entryId) {
      await flushPendingMealDeletion();
      return;
    }
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    final date = state.selectedDate;
    if (!state.isDemo) {
      await _repo.deleteMeal(entryId);
      if (_currentSession(session)) _invalidateTrends();
      if (!_currentDay(session, day)) return;
    }
    _applyMealChange(entryId, null);
    if (!state.isDemo) {
      await Future.wait([_refreshAfterMealWrite(date, session, day, '餐食已删除'), loadRecentMeals(),
        if (state.foodsLoaded) _readRecentFoods(session).catchError((Object _) {})]);
    }
  }

  Future<void> _refreshAfterMealWrite(
    String date,
    int session,
    int day,
    String confirmation,
  ) async {
    final cached = state.summary;
    final revision = _mealWriteRevision;
    bool stillCurrent() =>
        _currentDay(session, day) &&
        _mealWriteRevision == revision &&
        identical(state.summary, cached);
    try {
      final fresh = await _repo.getSummary(date);
      if (stillCurrent()) {
        state = state.copyWith(summary: fresh);
        unawaited(_persistSnapshot(summaryOverride: fresh));
      }
    } catch (_) {
      if (stillCurrent()) {
        state = state.copyWith(errorMessage: '$confirmation，日记刷新失败，请重试刷新。');
      }
    }
  }

  void _applyMealChange(String id, MealEntry? saved) {
    _mealWriteRevision++;
    if (state.isDemo) _invalidateTrends();
    final current = state.summary;
    if (current == null || current.date != state.selectedDate) return;
    final nextGroups = <MealGroup>[];
    for (final group in current.byMeal) {
      final entries = [...group.entries];
      final index = entries.indexWhere((entry) => entry.id == id);
      var changed = false;
      if (index >= 0) {
        changed = true;
        if (saved == null) {
          entries.removeAt(index);
        } else {
          entries[index] = saved;
        }
      } else if (saved != null && saved.mealType == group.mealType) {
        changed = true;
        entries.add(saved);
      }
      if (!changed) {
        nextGroups.add(group);
      } else {
        nextGroups.add(
          MealGroup(
            mealType: group.mealType,
            label: group.label,
            entries: entries,
            photos: group.photos,
            version: state.isDemo
                ? _demoMealVersion(entries, group.photos)
                : null,
          ),
        );
      }
    }
    if (saved != null && !nextGroups.any((g) => g.mealType == saved.mealType)) {
      nextGroups.add(
        MealGroup(
          mealType: saved.mealType,
          label: saved.mealType.label,
          entries: [saved],
          photos: const [],
          version: state.isDemo
              ? _demoMealVersion([saved], const [])
              : null,
        ),
      );
    }
    _commitSummaryGroups(current, nextGroups, loggedFoodId: saved?.foodId);
  }

  // ---------------------------------------------------------------------------
  // Supplement Actions
  // ---------------------------------------------------------------------------

  // Keep one ID per payload until its outcome is known. Individual and batch
  // check-ins share the same key, so either control can retry a lost response.
  final _supplementRequestIds = <Record, String>{};
  Object? _activeSupplementWrite;

  void _resetSupplementWrites() {
    _activeSupplementWrite = null;
    _pendingCreate = null;
    _uncertainSupplementFields.clear();
    _clearIntakeRequests();
    if (state.supplementWriteBusy) {
      state = state.copyWith(supplementWriteBusy: false);
    }
  }

  void _clearIntakeRequests() {
    _supplementRequestIds.clear();
    _pendingAsNeeded.clear();
  }

  Future<void> _writeSupplementDay(
    String date,
    List<Record> keys,
    Future<List<SupplementIntake>> Function(List<String> ids) send, {
    SupplementIntake? removed,
  }) async {
    if (_clearingRecords ||
        _activeSupplementWrite != null ||
        !state.isAuthenticated ||
        date != state.selectedDate ||
        state.supplements?.date != date ||
        BizDate.isFuture(date, referenceToday: state.today)) {
      return;
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    final operation = Object();
    _activeSupplementWrite = operation;
    state = state.copyWith(supplementWriteBusy: true);
    try {
      final ids = [
        for (final key in keys)
          _supplementRequestIds.putIfAbsent(key, _repo.newRequestId),
      ];
      final added = await send(ids);
      if (!_currentSession(session) || _activeSupplementWrite != operation) return;
      for (final key in keys) {
        _supplementRequestIds.remove(key);
      }
      if (removed != null) {
        _supplementRequestIds.remove((date, removed.slot, removed.supplementId, removed.quantity));
      }

      if (state.isDemo) {
        if (removed != null) _demoIntakes.remove(removed.id);
        for (final entry in added) {
          _demoIntakes[entry.id] = entry;
        }
        state = state.copyWith(
          supplements: _demoSupplementDashboard(
            state.selectedDate,
            state.today,
            state.supplements!.supplements,
          ),
        );
        return;
      }
      if (!_currentDay(session, day)) return;
      final current = state.supplements!;
      final addedIds = added.map((entry) => entry.id).toSet();
      final nextIntakes = [
        for (final entry in current.intakes)
          if (entry.id != removed?.id && !addedIds.contains(entry.id)) entry,
        ...added,
      ];
      state = state.copyWith(supplements: _withSupplementIntakes(current, nextIntakes));
      if (!state.isDemo) {
        try {
          final fresh = await _repo.getSupplements(date);
          if (_currentDay(session, day) && _activeSupplementWrite == operation) {
            state = state.copyWith(supplements: fresh);
            unawaited(_persistSnapshot(supplementsOverride: fresh));
          }
        } catch (_) {
          if (_currentDay(session, day) && _activeSupplementWrite == operation) {
            throw const ApiException(message: '打卡记录已更新，面板刷新失败，请下拉刷新。');
          }
        }
      }
    } catch (_) {
      if (_currentDay(session, day) && _activeSupplementWrite == operation) rethrow;
    } finally {
      if (mounted && _activeSupplementWrite == operation) {
        _activeSupplementWrite = null;
        state = state.copyWith(supplementWriteBusy: false);
      }
    }
  }

  Future<void> toggleSupplementCheckIn({
    String? date,
    required SupplementItem supplement,
    required SupplementSlot slot,
    required double quantity,
    SupplementIntake? existingIntake,
  }) async {
    final targetDate = date ?? state.selectedDate;
    final intakes = state.supplements?.intakes ?? const <SupplementIntake>[];
    if (existingIntake == null
        ? intakes.any((entry) => entry.supplementId == supplement.id && entry.slot == slot)
        : !intakes.any((entry) => entry.id == existingIntake.id)) {
      return;
    }
    final keys = [
      if (existingIntake == null) (targetDate, slot, supplement.id, quantity),
    ];
    await _writeSupplementDay(targetDate, keys, (ids) async {
      if (existingIntake != null) {
        if (!state.isDemo) {
          await _repo.deleteSupplementIntake(id: existingIntake.id, version: existingIntake.version);
        }
        return [];
      }
      if (state.isDemo) {
        return [_demoCheckIn(ids.single, targetDate, slot, supplement, quantity)];
      }
      return [
        await _repo.recordSupplementIntake(
          requestId: ids.single,
          supplementId: supplement.id,
          date: targetDate,
          slot: slot,
          quantity: quantity,
        ),
      ];
    }, removed: existingIntake);
  }

  SupplementIntake _demoCheckIn(String id, String date, SupplementSlot slot,
      SupplementItem supplement, double quantity) {
    return SupplementIntake(
      id: id,
      supplementId: supplement.id,
      date: date,
      slot: slot,
      takenTime: '12:30',
      name: supplement.name,
      quantity: quantity,
      unit: supplement.unit,
      spec: supplement.spec,
      version: 1,
    );
  }

  Future<void> completeSlotSupplements(
    SupplementSlot slot,
    List<(SupplementItem supplement, double quantity)> candidates, {
    String? date,
  }) async {
    final targetDate = date ?? state.selectedDate;
    final completed = {
      for (final intake in state.supplements?.intakes ?? const <SupplementIntake>[])
        if (intake.slot == slot) intake.supplementId,
    };
    final pendingItems = candidates.where((item) => !completed.contains(item.$1.id)).toList();
    if (pendingItems.isEmpty) return;
    final keys = [for (final (supp, qty) in pendingItems) (targetDate, slot, supp.id, qty)];
    await _writeSupplementDay(targetDate, keys, (ids) async {
      if (state.isDemo) {
        return [
          for (var i = 0; i < ids.length; i++)
            _demoCheckIn(ids[i], targetDate, slot, pendingItems[i].$1, pendingItems[i].$2),
        ];
      }

      final operation = _activeSupplementWrite;
      final items = [
        for (var i = 0; i < ids.length; i++)
          <String, dynamic>{
            'requestId': ids[i],
            'intake': {
              'supplementId': pendingItems[i].$1.id,
              'date': targetDate,
              'slot': slot.apiValue,
              'quantity': pendingItems[i].$2,
              'takenTime': null,
              'note': null,
            },
          },
      ];
      final added = <SupplementIntake>[];
      for (final chunk in BodyTraceRepository.chunkItems(items, BodyTraceRepository.supplementBatchChunkSize)) {
        if (_activeSupplementWrite != operation) break;
        added.addAll(await _repo.recordSupplementBatch(chunk));
      }
      return added;
    });
  }

  Future<void> recordAdhocSupplement({
    String? date,
    required String name,
    required double quantity,
    required String unit,
    String? spec,
  }) {
    final targetDate = date ?? state.selectedDate;
    final key = (targetDate, name.trim(), quantity, unit.trim(), spec?.trim() ?? '');
    return _writeSupplementDay(targetDate, [key], (ids) async {
      if (state.isDemo) {
        return [
          SupplementIntake(
            id: ids.single,
            date: targetDate,
            slot: SupplementSlot.anytime,
            takenTime: '15:10',
            name: name.trim(),
            quantity: quantity,
            unit: unit.trim(),
            spec: spec?.trim().isEmpty == true ? null : spec?.trim(),
            isAdhoc: true,
            version: 1,
          ),
        ];
      }
      return [
        await _repo.recordAdhocSupplementIntake(
          requestId: ids.single,
          date: targetDate,
          slot: SupplementSlot.anytime,
          name: name,
          quantity: quantity,
          unit: unit,
          spec: spec,
        ),
      ];
    });
  }

  // ---------------------------------------------------------------------------
  // Goals, Profile & Clear Records
  // ---------------------------------------------------------------------------

  Future<void> saveGoals(DailyGoals nextGoals) async {
    if (state.mode == AppSessionMode.demo) {
      final summary = state.summary;
      state = state.copyWith(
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
    state = state.copyWith(goals: saved);
    final day = _dateEpoch;
    final summary = await _repo.getSummary(state.selectedDate);
    if (_currentDay(session, day)) {
      state = state.copyWith(summary: summary);
      unawaited(_persistSnapshot(summaryOverride: summary));
    } else if (_currentSession(session)) {
      unawaited(_persistSnapshot());
    }
  }

  Future<void> saveProfile(UserProfile nextProfile) async {
    final session = _sessionEpoch;
    if (hasPendingMeasurementDeletion) {
      await flushPendingMeasurementDeletion();
      if (!_currentSession(session)) return;
    }
    if (state.mode == AppSessionMode.demo) {
      final measurements = state.measurements;
      state = state.copyWith(
        profile: nextProfile,
        measurements: measurements == null
            ? null
            : _buildMeasurementDashboard(
                range: state.measurementRange,
                today: measurements.today.isNotEmpty
                    ? measurements.today
                    : state.today,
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
      range: state.measurementRange,
    );
    if (!_currentSession(session)) return;
    state = state.copyWith(profile: saved, measurements: measurements);
    unawaited(_persistSnapshot());
  }

  Future<ClearRecordsResult> clearAllRecords() async {
    if (_clearingRecords ||
        state.measurementWriteBusy ||
        state.workoutWriteBusy ||
        state.supplementWriteBusy ||
        state.foodWriteBusy ||
        state.mealCopyBusy ||
        state.mealClearBusy ||
        _conversation.writing) {
      throw const ApiException(message: '请等待正在进行的操作完成后再清空。');
    }
    _cancelPendingMealDeleteLocal();
    _cancelPendingMeasurementDeleteLocal();
    final epoch = _sessionEpoch;
    final owner = photoOwner;
    _clearingRecords = true;
    _invalidatePhotoWork();
    state = state.copyWith(
      pendingMealDeletion: null,
      pendingMeasurementDeletion: null,
      photoClearing: true,
      photoGeneration: _photoGeneration,
      pendingPhotos: const [],
      activePhotoSlots: const {},
    );
    try {
      if (owner != null) {
        await _queuePhotoCache(() => _stickerCache.clearPending(owner))
            .catchError((Object _) {});
      }
      if (!_currentSession(epoch)) throw const ApiException(message: '会话已变更。');
      final result = await _clearRecords();
      if (owner != null && _currentSession(epoch)) {
        try {
          await _queuePhotoCache(() => _stickerCache.clearUser(owner));
        } catch (_) {
          if (_currentSession(epoch)) {
            state = state.copyWith(errorMessage: '记录已清空，本地贴纸缓存清理失败。');
          }
        }
      }
      return result;
    } finally {
      if (_currentSession(epoch)) {
        _clearingRecords = false;
        state = state.copyWith(photoClearing: false);
      }
    }
  }

  Future<ClearRecordsResult> _clearRecords() async {
    if (state.mode == AppSessionMode.demo) {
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
      _demoWorkouts.logs.clear();
      _discardWorkoutHistory();
      _clearIntakeRequests();
      _invalidateTrends();
      final dash = state.supplements;
      final meas = state.measurements;
      state = state.copyWith(
        summary: _emptyMealSummary(state.selectedDate, state.goals),
        demoPhotoBytes: const {},
        recentFoods: const [],
        recentMeals: const [],
        recentMealsDate: state.selectedDate,
        uncertainMealCopy: null,
        measurements: meas == null
            ? null
            : _buildMeasurementDashboard(
                range: state.measurementRange,
                today: meas.today.isNotEmpty ? meas.today : state.today,
                allEntries: const [],
                targetWeightKg: state.profile.targetWeightKg,
                legacyWeightKg: meas.legacyWeightKg,
                timeZone: meas.timeZone,
              ),
        supplements: dash == null
            ? null
            : _demoSupplementDashboard(dash.date, dash.today, dash.supplements),
      );
      return result;
    }

    final session = _sessionEpoch;
    final origin = normalizeSnapshotOrigin(state.baseUrl);
    final userId = state.user?.id;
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
        _discardWorkoutHistory();
      }
    } catch (error) {
      final status = error is ApiException ? error.statusCode : null;
      if (!_currentSession(session) ||
          (status != null && status < 500 && status != 408)) {
        rethrow;
      }
      _snapshot = null;
      if (userId != null && userId.isNotEmpty) {
        await _queueSnapshot(
          () => _snapshotCache.clearAccount(origin, userId),
        ).catchError((Object _) {});
      }
      _invalidateTrends();
      _discardWorkoutHistory();
      await refreshAll();
      throw const ApiException(message: '清空结果待核对，请查看最新记录。');
    }
    if (_currentSession(session)) {
      _catalogLoad++;
      _recentsLoad++;
      _historyLoad++;
      _mealWriteRevision++;
      state = state.copyWith(summary: null, recentFoods: const [], recentMeals: const [],
          recentMealsDate: null, recentMealsError: null, uncertainMealCopy: null);
      _clearIntakeRequests();
      await Future.wait([refreshAll(), _readRecentFoods(session).catchError((Object _) {})]);
    }
    return result;
  }

  SupplementDashboard _withSupplementIntakes(
    SupplementDashboard current,
    List<SupplementIntake> nextIntakes,
  ) {
    final weekday = BizDate.weekdayMonday0(current.date);
    int planned = 0;
    int completed = 0;
    for (final s in current.supplements) {
      if (s.startDate != null && current.date.compareTo(s.startDate!) < 0) continue;
      if (!s.isScheduledOnWeekday(weekday)) continue;
      for (final item in s.schedule) {
        planned++;
        final done = nextIntakes.any(
          (i) => i.supplementId == s.id && i.slot == item.slot,
        );
        if (done) completed++;
      }
    }
    final nextRecent = [
      for (final day in current.recentDays)
        if (day.date == current.date)
          SupplementRecentDay(
            date: day.date,
            planned: planned,
            completed: completed,
            taken: nextIntakes.length,
          )
        else
          day,
    ];
    return SupplementDashboard(
      date: current.date,
      today: current.today,
      supplements: current.supplements,
      timeZone: current.timeZone,
      intakes: nextIntakes,
      windowIntakes: [
        ...current.windowIntakes.where((i) => i.date != current.date),
        if (current.date.compareTo(BizDate.shift(current.today, -29)) >= 0)
          ...nextIntakes,
      ],
      recentDays: nextRecent,
    );
  }

  String _err(Object error) {
    final String? msg = switch (error) {
      ApiException e => e.message,
      FormatException e => e.message,
      AiError e => e.message,
      _ => null,
    };
    final trimmed = msg?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return '请求失败，请稍后重试。';
  }
}

class _DemoFixtures {
  const _DemoFixtures({
    required this.summary,
    required this.measurements,
    required this.supplements,
    required this.goals,
    required this.profile,
  });

  final DailySummary summary;
  final MeasurementDashboard measurements;
  final SupplementDashboard supplements;
  final DailyGoals goals;
  final UserProfile profile;

  static _DemoFixtures build(String today) {
    const goals = DailyGoals(
      calories: 1900,
      protein: 130,
      carbs: 185,
      fat: 55,
    );
    const profile = UserProfile(
      gender: 'female',
      heightCm: 168,
      weightKg: 68.4,
      targetWeightKg: 65.0,
    );

    final summary = _summaryFor(today, goals, isToday: true);

    final weightEntries = <MeasurementEntry>[
      MeasurementEntry(
        id: 'm-w-1',
        kind: MeasurementKind.weight,
        date: today,
        time: '07:40',
        value: '68.40',
        note: '晨起空腹',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-w-2',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -1),
        time: '07:55',
        value: '68.70',
        note: '晨起',
        version: 1,
      ),
      // Intentionally skip -2 to showcase real gap breaking (no zero-fill!).
      MeasurementEntry(
        id: 'm-w-3',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -3),
        time: '08:05',
        value: '68.90',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-w-4',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -5),
        time: '07:50',
        value: '69.15',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-w-5',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -7),
        time: '08:10',
        value: '69.30',
        version: 1,
      ),
    ];

    final fatEntries = <MeasurementEntry>[
      MeasurementEntry(
        id: 'm-f-1',
        kind: MeasurementKind.bodyFat,
        date: today,
        time: '07:42',
        value: '21.40',
        note: '体脂秤同步',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-f-2',
        kind: MeasurementKind.bodyFat,
        date: BizDate.shift(today, -3),
        time: '08:06',
        value: '21.80',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-f-3',
        kind: MeasurementKind.bodyFat,
        date: BizDate.shift(today, -6),
        time: '07:58',
        value: '22.10',
        version: 1,
      ),
    ];

    final bpEntries = <MeasurementEntry>[
      MeasurementEntry(
        id: 'm-bp-1',
        kind: MeasurementKind.bloodPressure,
        date: today,
        time: '08:05',
        systolic: 118,
        diastolic: 76,
        period: BpPeriod.morning,
        note: '静坐 5 分钟',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-bp-2',
        kind: MeasurementKind.bloodPressure,
        date: BizDate.shift(today, -1),
        time: '22:15',
        systolic: 122,
        diastolic: 79,
        period: BpPeriod.evening,
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-bp-3',
        kind: MeasurementKind.bloodPressure,
        date: BizDate.shift(today, -2),
        time: '08:12',
        systolic: 120,
        diastolic: 78,
        period: BpPeriod.morning,
        version: 1,
      ),
    ];

    final measurements = MeasurementDashboard(
      range: '30',
      entries: [...weightEntries, ...fatEntries, ...bpEntries],
      latestWeight: weightEntries.first,
      previousWeight: weightEntries[1],
      latestBodyFat: fatEntries.first,
      previousBodyFat: fatEntries[1],
      latestBloodPressure: bpEntries.first,
      previousBloodPressure: bpEntries[2], // Same morning period!
      targetWeightKg: 65.0,
      today: today,
    );

    final supplements = _supplementsFor(today, today);

    return _DemoFixtures(
      summary: summary,
      measurements: measurements,
      supplements: supplements,
      goals: goals,
      profile: profile,
    );
  }

  static DailySummary _summaryFor(
    String date,
    DailyGoals goals, {
    required bool isToday,
  }) {
    final breakfast = MealEntry(
      id: 'demo-b-$date',
      foodId: 'bun',
      date: date,
      mealType: MealType.breakfast,
      name: '鲜肉生煎包',
      grams: 120,
      calories: 320,
      protein: 15.2,
      carbs: 38.4,
      fat: 11.8,
    );
    final lunch = MealEntry(
      id: 'demo-l-$date',
      foodId: 'salad',
      date: date,
      mealType: MealType.lunch,
      name: '鸡胸肉蔬菜沙拉',
      grams: 280,
      calories: 485,
      protein: 42.0,
      carbs: 28.5,
      fat: 14.2,
    );
    final dinner = MealEntry(
      id: 'demo-d-$date',
      foodId: 'salmon',
      date: date,
      mealType: MealType.dinner,
      name: '炙烤三文鱼配青柠',
      grams: 220,
      calories: 615,
      protein: 46.8,
      carbs: 24.0,
      fat: 26.5,
    );

    final dinnerEntries = isToday ? [dinner] : <MealEntry>[];
    final snacks = [
      if (!isToday)
        MealEntry(id: 'demo-snack-$date', date: date, mealType: MealType.snack,
            name: '原味酸奶', grams: 100, calories: 72, protein: 3, carbs: 9.3, fat: 2.7),
    ];
    final all = [breakfast, lunch, ...dinnerEntries, ...snacks];
    final totals = MacroTotals(
      calories: NutritionMath.round1(all.fold(0, (s, e) => s + e.calories)),
      protein: NutritionMath.round1(all.fold(0, (s, e) => s + e.protein)),
      carbs: NutritionMath.round1(all.fold(0, (s, e) => s + e.carbs)),
      fat: NutritionMath.round1(all.fold(0, (s, e) => s + e.fat)),
    );

    return DailySummary(
      date: date,
      byMeal: [
        MealGroup(
          mealType: MealType.breakfast,
          label: '早餐',
          entries: [breakfast],
          photos: const [],
          version: _demoMealVersion([breakfast], const []),
        ),
        MealGroup(
          mealType: MealType.lunch,
          label: '午餐',
          entries: [lunch],
          photos: const [],
          version: _demoMealVersion([lunch], const []),
        ),
        MealGroup(
          mealType: MealType.dinner,
          label: '晚餐',
          entries: dinnerEntries,
          photos: const [],
          version: _demoMealVersion(dinnerEntries, const []),
        ),
        MealGroup(
          mealType: MealType.snack,
          label: '加餐',
          entries: snacks,
          photos: const [],
          version: _demoMealVersion(snacks, const []),
        ),
      ],
      totals: totals,
      goals: MacroTotals(
        calories: goals.calories.toDouble(),
        protein: goals.protein.toDouble(),
        carbs: goals.carbs.toDouble(),
        fat: goals.fat.toDouble(),
      ),
    );
  }

  static SupplementDashboard _supplementsFor(String date, String today) {
    const items = [
      SupplementItem(
        id: 's-vd',
        name: '维生素 D3 + K2',
        defaultQuantity: 1,
        unit: '粒',
        spec: '2000 IU',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.breakfast, quantity: 1),
        ],
      ),
      SupplementItem(
        id: 's-multi',
        name: '综合复合维生素',
        defaultQuantity: 1,
        unit: '片',
        spec: '每日基础',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.breakfast, quantity: 1),
        ],
      ),
      SupplementItem(
        id: 's-omega',
        name: '高纯度鱼油 Omega-3',
        defaultQuantity: 2,
        unit: '粒',
        spec: 'EPA 600mg',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.lunch, quantity: 2),
        ],
      ),
      SupplementItem(
        id: 's-probiotic',
        name: '益生菌冻干粉',
        defaultQuantity: 1,
        unit: '袋',
        spec: '300 亿 CFU',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.lunch, quantity: 1),
        ],
      ),
      SupplementItem(
        id: 's-mag',
        name: '甘氨酸镁',
        defaultQuantity: 2,
        unit: '粒',
        spec: '200 mg',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.bedtime, quantity: 2),
        ],
      ),
    ];

    final intakes = [
      SupplementIntake(
        id: 'i-vd-$date',
        supplementId: 's-vd',
        date: date,
        slot: SupplementSlot.breakfast,
        takenTime: '08:15',
        name: '维生素 D3 + K2',
        quantity: 1,
        unit: '粒',
        spec: '2000 IU',
        version: 1,
      ),
      SupplementIntake(
        id: 'i-multi-$date',
        supplementId: 's-multi',
        date: date,
        slot: SupplementSlot.breakfast,
        takenTime: '08:15',
        name: '综合复合维生素',
        quantity: 1,
        unit: '片',
        spec: '每日基础',
        version: 1,
      ),
    ];

    final recentDays = <SupplementRecentDay>[
      for (var offset = -13; offset <= 0; offset++)
        SupplementRecentDay(
          date: BizDate.shift(today, offset),
          planned: 5,
          completed: offset == 0
              ? 2
              : (offset == -3 || offset == -8)
                  ? 3
                  : (offset == -5)
                      ? 0
                      : 5,
          taken: offset == 0 ? 2 : 5,
        ),
    ];

    return SupplementDashboard(
      date: date,
      today: today,
      supplements: items,
      intakes: intakes,
      windowIntakes: [
        ...intakes,
        for (final day in recentDays.where((d) => d.date != date))
          for (final item in items.take(day.completed))
            SupplementIntake(
              id: 'demo-${day.date}-${item.id}',
              supplementId: item.id,
              date: day.date,
              slot: item.schedule.first.slot,
              name: item.name,
              quantity: item.schedule.first.quantity,
              unit: item.unit,
              spec: item.spec,
              version: 1,
            ),
      ],
      recentDays: recentDays,
    );
  }
}
