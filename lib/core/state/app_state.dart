/// BodyTrace 核心状态管理统一入口库（`app_state.dart`）。
///
/// 通过模块化 `part` 架构聚合状态模型（`bodytrace_state.dart`）、Step 10 会话生命周期钩子与
/// 领域窄切片（`session_lifecycle.dart`）及各业务域动作扩展，对外保持 100% 公共 API 与导入兼容。
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, listEquals, setEquals, visibleForTesting;
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../ai/deepseek_client.dart';
import '../ai/deepseek_config.dart';
import '../ai/nutrition_drafts.dart';
import '../cache/local_snapshot_cache.dart';
import '../config/app_config.dart';
import '../domain/reference_food_helper.dart';
import '../domain/supplement_helper.dart';
import '../domain/workout_helper.dart';
import '../media/meal_sticker_regeneration.dart';
import '../media/sticker_cache_store.dart';
import '../models/auth_models.dart';
import '../models/meal_models.dart';
import '../models/measurement_models.dart';
import '../models/profile_models.dart';
import '../models/supplement_models.dart';
import '../models/trend_models.dart';
import '../models/workout_models.dart';
import '../native/sticker_cutout_service.dart';
import '../network/api_client.dart';
import '../network/debug_log_store.dart';
import '../network/secure_store.dart';
import '../repositories/auth_repository.dart';
import '../repositories/bodytrace_repository.dart';

part 'account_lifecycle_actions.dart';
part 'ai_actions.dart';
part 'ai_commit_actions.dart';
part 'auth_session_actions.dart';
part 'bodytrace_state.dart';
part 'demo_fixtures.dart';
part 'demo_food_library.dart';
part 'demo_workouts.dart';
part 'food_library_actions.dart';
part 'journal_meal_actions.dart';
part 'meal_clear_actions.dart';
part 'meal_copy_actions.dart';
part 'meal_delete_actions.dart';
part 'meal_photo_actions.dart';
part 'meal_sticker_queue_actions.dart';
part 'measurement_actions.dart';
part 'measurement_delete_actions.dart';
part 'profile_records_actions.dart';
part 'session_lifecycle.dart';
part 'snapshot_sync_actions.dart';
part 'supplement_intake_actions.dart';
part 'supplement_library_actions.dart';
part 'trends_actions.dart';
part 'workout_actions.dart';
part 'workout_log_actions.dart';

/// 本机安全键值存储 Provider（保存鉴权 Token 与本机 BYOK DeepSeek 配置）。
final secureStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

/// 离线账号快照本地磁盘缓存 Provider。
final localSnapshotCacheProvider = Provider<LocalSnapshotCache>(
  (ref) => LocalSnapshotCache(),
);

/// `main()` 预加载的可选 [AppPreferences]，确保首帧渲染即应用已持久化的外观主题偏好。
final appPreferencesProvider = Provider<AppPreferences?>((ref) => null);

/// 全局核心状态控制器 Provider（建议新功能优先通过 `session_lifecycle.dart` 领域窄切片或 `.select` 订阅）。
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

/// BodyTrace 核心状态控制器：协调在线仓储、离线快照、贴纸缓存、延迟撤销队列与演示模式。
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
  }) : _stickerCache = stickerCache ?? StickerCacheStore(),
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
           onboardingCompleted:
               !autoBootstrap ||
               (_prefs?.getString(StorageKeys.onboardingSeen) == '1'),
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

  /// 只读暴露已绑定当前会话与 401 钩子的底层 API 客户端，供独立业务域控制器复用。
  BodyTraceApiClient get apiClient => _api;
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
  int _mealWriteRevision = 0;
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
  final Uuid _uuid;
  late final BodyTraceApiClient _api;
  late final AuthRepository _authRepo;
  late final BodyTraceRepository _repo;
  static const String _kLastRestoredNoticeAckKey =
      'bodytrace.account.last_restored_ack';

  int _sessionEpoch = 0;
  int _loginSeq = 0;
  int _dataClearEpoch = 0;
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
  final _pendingWorkoutLogs = <(String, String), _PendingWorkoutLog>{};
  final _uncertainExerciseFields = <String, Set<String>>{};
  int _workoutLogGeneration = 0;
  PendingSupplementCreate? _pendingCreate;
  final _uncertainSupplementFields = <String, Set<String>>{};
  final _pendingAsNeeded =
      <(String, String), ({String requestId, double quantity})>{};
  final _supplementRequestIds = <Record, String>{};
  Object? _activeSupplementWrite;
  Future<void> _authStorage = Future.value();
  ({
    AppSessionMode mode,
    String? userId,
    String baseUrl,
    int sessionEpoch,
    int dataClearEpoch,
    String today,
    int trendsRevision,
    Set<String> dates,
  })?
  _mealRecordedDatesCache;
  ({
    AppSessionMode mode,
    String? userId,
    String baseUrl,
    int sessionEpoch,
    int dataClearEpoch,
    String today,
    MeasurementDashboard? source,
    Map<MeasurementKind, Set<String>> byKind,
  })?
  _measurementRecordedDatesCache;

  /// 清空日历「有记录圆点」内存缓存（用于登出、401、切换账号/服务端与清空全部记录）。
  void _clearCalendarRecordedDatesCache() {
    _mealRecordedDatesCache = null;
    _measurementRecordedDatesCache = null;
  }

  /// 最近一次在快捷记录页停留的模式。
  CaptureMode get lastCaptureMode => _lastCaptureMode;

  /// 训练打卡清空代数计数。
  int get workoutLogGeneration => _workoutLogGeneration;

  /// 当前会话代数（与 `state.sessionEpoch` 同步递增）。
  int get sessionGeneration => _sessionEpoch;

  /// 当前全量清空代数（与 `state.dataClearEpoch` 同步递增）。
  int get dataClearGeneration => _dataClearEpoch;

  // 供同库各领域 `part` 扩展读写内部状态。
  BodyTraceState get _data => state;
  set _data(BodyTraceState value) => state = value;

  void _invalidateTrends() {
    _mealRecordedDatesCache = null;
    state = state.copyWith(trendsRevision: state.trendsRevision + 1);
  }

  bool _currentSession(int epoch) => mounted && _sessionEpoch == epoch;
  bool _currentDay(int session, int day) =>
      _currentSession(session) && _dateEpoch == day;

  @override
  void dispose() {
    _clearCalendarRecordedDatesCache();
    _cancelPendingMealDeleteLocal();
    _cancelPendingMeasurementDeleteLocal();
    _resetAiMemory();
    _aiClient.close();
    _invalidatePhotoWork();
    unawaited(_stickerWrites.close());
    super.dispose();
  }

  /// 仅供测试等待当前离线快照串行队列排空。
  @visibleForTesting
  Future<void> flushSnapshotQueueForTest() =>
      _snapshotQueue ?? Future<void>.value();

  /// 判断 `GET /api/v1/profile` 返回的 [deletionRestoredAt] 是否属于本次重新登录刚触发的冷静期撤销恢复。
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

  // 以下保持虚实例方法转发至各领域 part 扩展，兼容所有测试子类 `@override`。
  CaptureMode resolveDefaultCaptureMode() => _resolveDefaultCaptureModeImpl();
  Future<void> setLastCaptureMode(CaptureMode mode) =>
      _setLastCaptureModeImpl(mode);
  Future<void> setThemeMode(ThemeMode mode) => _setThemeModeImpl(mode);
  Future<void> setCaptureDefaultMode(CaptureDefaultMode mode) =>
      _setCaptureDefaultModeImpl(mode);
  Future<void> bootstrap() => _bootstrapImpl();
  Future<void> completeOnboarding() => _completeOnboardingImpl();
  Future<bool> reconnectSession() => _reconnectSessionImpl();
  Future<void> updateBaseUrl(String rawUrl) => _updateBaseUrlImpl(rawUrl);
  Future<void> sendPhoneOtp(String phone) => _sendPhoneOtpImpl(phone);
  Future<void> signInWithPhoneOtp({required String phone, required String code}) =>
      _signInWithPhoneOtpImpl(phone: phone, code: code);
  Future<void> signInWithEmail({required String email, required String password}) =>
      _signInWithEmailImpl(email: email, password: password);
  void clearAccountRestoredNotice() => _clearAccountRestoredNoticeImpl();
  String? consumeAccountRestoredNotice() => _consumeAccountRestoredNoticeImpl();
  void enterDemoMode() => _enterDemoModeImpl();
  Future<void> signOut() => _signOutImpl();
  Future<AccountDeletionResult> requestAccountDeletion() =>
      _requestAccountDeletionImpl();
  Future<void> syncTodayIfChanged({
    String? nowToday,
    bool Function()? followToday,
  }) => _syncTodayIfChangedImpl(nowToday: nowToday, followToday: followToday);
  Future<void> refreshAll() => _refreshAllImpl();
  Future<void> selectDate(String ymd) => _selectDateImpl(ymd);

  Future<void> logQuickSnapshotMeal({
    required MealType mealType,
    required String name,
    required double grams,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double carbsPer100g,
    required double fatPer100g,
  }) => _logQuickSnapshotMealImpl(
    mealType: mealType,
    name: name,
    grams: grams,
    caloriesPer100g: caloriesPer100g,
    proteinPer100g: proteinPer100g,
    carbsPer100g: carbsPer100g,
    fatPer100g: fatPer100g,
  );

  Future<MealEntry> updateMealGrams({
    required MealEntry entry,
    required double nextGrams,
  }) => _updateMealGramsImpl(entry: entry, nextGrams: nextGrams);

  Future<MealEntry> moveMealEntry({
    required MealEntry entry,
    required MealType targetMealType,
  }) => _moveMealEntryImpl(entry: entry, targetMealType: targetMealType);

  Future<void> deleteMealEntry(String entryId) =>
      _deleteMealEntryImpl(entryId);

  Future<void> toggleSupplementCheckIn({
    String? date,
    required SupplementItem supplement,
    required SupplementSlot slot,
    required double quantity,
    SupplementIntake? existingIntake,
  }) => _toggleSupplementCheckInImpl(
    date: date,
    supplement: supplement,
    slot: slot,
    quantity: quantity,
    existingIntake: existingIntake,
  );

  Future<void> completeSlotSupplements(
    SupplementSlot slot,
    List<(SupplementItem supplement, double quantity)> candidates, {
    String? date,
  }) => _completeSlotSupplementsImpl(slot, candidates, date: date);

  Future<void> recordAdhocSupplement({
    String? date,
    required String name,
    required double quantity,
    required String unit,
    String? spec,
  }) => _recordAdhocSupplementImpl(
    date: date,
    name: name,
    quantity: quantity,
    unit: unit,
    spec: spec,
  );

  Future<void> saveGoals(DailyGoals nextGoals) => _saveGoalsImpl(nextGoals);
  Future<void> saveProfile(UserProfile nextProfile) =>
      _saveProfileImpl(nextProfile);
  Future<ClearRecordsResult> clearAllRecords() => _clearAllRecordsImpl();

  String _err(Object error) {
    final msg = switch (error) {
      ApiException e => e.message,
      FormatException e => e.message,
      AiError e => e.message,
      _ => null,
    }?.trim();
    return (msg != null && msg.isNotEmpty) ? msg : '请求失败，请稍后重试。';
  }
}
