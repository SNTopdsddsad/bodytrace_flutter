/// Step 10 会话生命周期钩子与七大领域窄切片 Provider 定义。
///
/// 通过基于值相等（`==` / `hashCode`）的快照对象与 `.select(...)` 派生订阅：
/// 1. `sessionLifecycleProvider` 精确暴露会话切换（`sessionEpoch`）与数据擦除（`dataClearEpoch`），
///    供后续 WidgetKit App Group 共享数据清理与 HealthKit 账号同步隔离直接挂载监听。
/// 2. 七个领域切片 Provider 让新模块按业务域窄粒度订阅，避免订阅根状态引发跨 Tab 无关重建。
part of 'app_state.dart';

/// 会话与数据清空生命周期不可变快照。
///
/// - [sessionEpoch] 在登录、登出、401 会话失效、服务端切换、账号注销时递增；
/// - [dataClearEpoch] 在 `clearAllRecords()` 与 `requestAccountDeletion()` 成功擦除数据时递增。
class SessionLifecycleSnapshot {
  const SessionLifecycleSnapshot({
    required this.sessionEpoch, required this.dataClearEpoch, required this.mode,
    required this.baseUrl, required this.userId, required this.isAuthenticated,
  });

  final int sessionEpoch, dataClearEpoch;
  final AppSessionMode mode;
  final String baseUrl;
  final String? userId;
  final bool isAuthenticated;

  bool get isDemo => mode == AppSessionMode.demo;
  bool get isLive => mode == AppSessionMode.live;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SessionLifecycleSnapshot &&
          sessionEpoch == other.sessionEpoch &&
          dataClearEpoch == other.dataClearEpoch &&
          mode == other.mode &&
          baseUrl == other.baseUrl &&
          userId == other.userId &&
          isAuthenticated == other.isAuthenticated;

  @override
  int get hashCode => Object.hash(
    sessionEpoch, dataClearEpoch, mode, baseUrl, userId, isAuthenticated,
  );
}

/// Step 10 会话生命周期钩子 Provider：仅在账号会话边界或全量清空记录时触发下游通知。
final sessionLifecycleProvider = Provider<SessionLifecycleSnapshot>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => SessionLifecycleSnapshot(
        sessionEpoch: s.sessionEpoch,
        dataClearEpoch: s.dataClearEpoch,
        mode: s.mode,
        baseUrl: s.baseUrl,
        userId: s.user?.id,
        isAuthenticated: s.isAuthenticated,
      ),
    ),
  );
});

/// 认证、连接态与全局外观偏好领域切片。
class AuthSessionSlice {
  const AuthSessionSlice({
    required this.mode, required this.baseUrl, required this.user,
    required this.isOfflineCached, required this.hasSavedSession,
    required this.offlineNotice, required this.accountRestoredNotice,
    required this.busy, required this.errorMessage,
    required this.sessionEpoch, required this.dataClearEpoch,
    required this.themeMode, required this.captureDefaultMode,
  });

  final AppSessionMode mode;
  final String baseUrl;
  final AuthUser? user;
  final bool isOfflineCached, hasSavedSession, busy;
  final OfflineNotice? offlineNotice;
  final String? accountRestoredNotice, errorMessage;
  final int sessionEpoch, dataClearEpoch;
  final ThemeMode themeMode;
  final CaptureDefaultMode captureDefaultMode;

  bool get isDemo => mode == AppSessionMode.demo;
  bool get isAuthenticated =>
      mode == AppSessionMode.demo || mode == AppSessionMode.live;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthSessionSlice &&
          mode == other.mode &&
          baseUrl == other.baseUrl &&
          user == other.user &&
          isOfflineCached == other.isOfflineCached &&
          hasSavedSession == other.hasSavedSession &&
          offlineNotice == other.offlineNotice &&
          accountRestoredNotice == other.accountRestoredNotice &&
          busy == other.busy &&
          errorMessage == other.errorMessage &&
          sessionEpoch == other.sessionEpoch &&
          dataClearEpoch == other.dataClearEpoch &&
          themeMode == other.themeMode &&
          captureDefaultMode == other.captureDefaultMode;

  @override
  int get hashCode => Object.hash(
    mode, baseUrl, user, isOfflineCached, hasSavedSession, offlineNotice,
    accountRestoredNotice, busy, errorMessage, sessionEpoch, dataClearEpoch,
    themeMode, captureDefaultMode,
  );
}

/// 认证与全局连接态窄切片 Provider。
final authSessionSliceProvider = Provider<AuthSessionSlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => AuthSessionSlice(
        mode: s.mode, baseUrl: s.baseUrl, user: s.user,
        isOfflineCached: s.isOfflineCached, hasSavedSession: s.hasSavedSession,
        offlineNotice: s.offlineNotice, accountRestoredNotice: s.accountRestoredNotice,
        busy: s.busy, errorMessage: s.errorMessage,
        sessionEpoch: s.sessionEpoch, dataClearEpoch: s.dataClearEpoch,
        themeMode: s.themeMode, captureDefaultMode: s.captureDefaultMode,
      ),
    ),
  );
});

/// AI 营养估算与本机 BYOK 配置状态切片。
class AiNutritionSlice {
  const AiNutritionSlice({
    required this.deepSeekKeyConfigured, required this.isDemo,
    required this.aiRevision, required this.selectedDate,
    required this.today, required this.foodWriteBusy, required this.sessionEpoch,
  });

  final bool deepSeekKeyConfigured, isDemo, foodWriteBusy;
  final int aiRevision, sessionEpoch;
  final String selectedDate, today;

  /// 当前会话是否可直接发起 AI 估算（演示模式免密钥可用，在线模式需已配置本机 Key）。
  bool get aiConfigured => isDemo || deepSeekKeyConfigured;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiNutritionSlice &&
          deepSeekKeyConfigured == other.deepSeekKeyConfigured &&
          isDemo == other.isDemo &&
          aiRevision == other.aiRevision &&
          selectedDate == other.selectedDate &&
          today == other.today &&
          foodWriteBusy == other.foodWriteBusy &&
          sessionEpoch == other.sessionEpoch;

  @override
  int get hashCode => Object.hash(
    deepSeekKeyConfigured, isDemo, aiRevision, selectedDate, today,
    foodWriteBusy, sessionEpoch,
  );
}

/// AI 营养对话与配置窄切片 Provider。
final aiNutritionSliceProvider = Provider<AiNutritionSlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => AiNutritionSlice(
        deepSeekKeyConfigured: s.deepSeekKeyConfigured, isDemo: s.isDemo,
        aiRevision: s.aiRevision, selectedDate: s.selectedDate, today: s.today,
        foodWriteBusy: s.foodWriteBusy, sessionEpoch: s.sessionEpoch,
      ),
    ),
  );
});

/// 力量与有氧训练模块状态切片。
class WorkoutSlice {
  const WorkoutSlice({
    required this.workoutRevision, required this.workoutDraftRevision,
    required this.workoutWriteBusy, required this.photoClearing,
    required this.today, required this.selectedDate, required this.mode,
    required this.baseUrl, required this.userId, required this.sessionEpoch,
  });

  final int workoutRevision, workoutDraftRevision, sessionEpoch;
  final bool workoutWriteBusy, photoClearing;
  final String today, selectedDate, baseUrl;
  final AppSessionMode mode;
  final String? userId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkoutSlice &&
          workoutRevision == other.workoutRevision &&
          workoutDraftRevision == other.workoutDraftRevision &&
          workoutWriteBusy == other.workoutWriteBusy &&
          photoClearing == other.photoClearing &&
          today == other.today &&
          selectedDate == other.selectedDate &&
          mode == other.mode &&
          baseUrl == other.baseUrl &&
          userId == other.userId &&
          sessionEpoch == other.sessionEpoch;

  @override
  int get hashCode => Object.hash(
    workoutRevision, workoutDraftRevision, workoutWriteBusy, photoClearing,
    today, selectedDate, mode, baseUrl, userId, sessionEpoch,
  );
}

/// 训练记录窄切片 Provider。
final workoutSliceProvider = Provider<WorkoutSlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => WorkoutSlice(
        workoutRevision: s.workoutRevision,
        workoutDraftRevision: s.workoutDraftRevision,
        workoutWriteBusy: s.workoutWriteBusy,
        photoClearing: s.photoClearing, today: s.today, selectedDate: s.selectedDate,
        mode: s.mode, baseUrl: s.baseUrl, userId: s.user?.id, sessionEpoch: s.sessionEpoch,
      ),
    ),
  );
});

/// 身体指标（体重、体脂率、血压）领域状态切片。
class MeasurementSlice {
  const MeasurementSlice({
    required this.measurements, required this.measurementRange,
    required this.measurementWriteBusy, required this.measurementRangeBusy,
    required this.pendingMeasurementDeletion, required this.measurementNotice,
    required this.profile, required this.today, required this.busy,
    required this.isDemo, required this.isOfflineCached, required this.errorMessage,
  });

  final MeasurementDashboard? measurements;
  final String measurementRange, today;
  final bool measurementWriteBusy, measurementRangeBusy, busy, isDemo, isOfflineCached;
  final PendingMeasurementDeletion? pendingMeasurementDeletion;
  final MeasurementNotice? measurementNotice;
  final UserProfile profile;
  final String? errorMessage;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MeasurementSlice &&
          measurements == other.measurements &&
          measurementRange == other.measurementRange &&
          measurementWriteBusy == other.measurementWriteBusy &&
          measurementRangeBusy == other.measurementRangeBusy &&
          pendingMeasurementDeletion == other.pendingMeasurementDeletion &&
          measurementNotice == other.measurementNotice &&
          profile == other.profile &&
          today == other.today &&
          busy == other.busy &&
          isDemo == other.isDemo &&
          isOfflineCached == other.isOfflineCached &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(
    measurements, measurementRange, measurementWriteBusy, measurementRangeBusy,
    pendingMeasurementDeletion, measurementNotice, profile, today,
    busy, isDemo, isOfflineCached, errorMessage,
  );
}

/// 身体指标窄切片 Provider。
final measurementSliceProvider = Provider<MeasurementSlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => MeasurementSlice(
        measurements: s.measurements, measurementRange: s.measurementRange,
        measurementWriteBusy: s.measurementWriteBusy,
        measurementRangeBusy: s.measurementRangeBusy,
        pendingMeasurementDeletion: s.pendingMeasurementDeletion,
        measurementNotice: s.measurementNotice,
        profile: s.profile, today: s.today, busy: s.busy,
        isDemo: s.isDemo, isOfflineCached: s.isOfflineCached,
        errorMessage: s.errorMessage,
      ),
    ),
  );
});

/// 补剂计划与每日打卡领域状态切片。
class SupplementSlice {
  const SupplementSlice({
    required this.supplements, required this.supplementWriteBusy,
    required this.selectedDate, required this.today, required this.busy,
    required this.isDemo, required this.isOfflineCached, required this.errorMessage,
  });

  final SupplementDashboard? supplements;
  final bool supplementWriteBusy, busy, isDemo, isOfflineCached;
  final String selectedDate, today;
  final String? errorMessage;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SupplementSlice &&
          supplements == other.supplements &&
          supplementWriteBusy == other.supplementWriteBusy &&
          selectedDate == other.selectedDate &&
          today == other.today &&
          busy == other.busy &&
          isDemo == other.isDemo &&
          isOfflineCached == other.isOfflineCached &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(
    supplements, supplementWriteBusy, selectedDate, today, busy,
    isDemo, isOfflineCached, errorMessage,
  );
}

/// 补剂模块窄切片 Provider。
final supplementSliceProvider = Provider<SupplementSlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => SupplementSlice(
        supplements: s.supplements, supplementWriteBusy: s.supplementWriteBusy,
        selectedDate: s.selectedDate, today: s.today, busy: s.busy,
        isDemo: s.isDemo, isOfflineCached: s.isOfflineCached,
        errorMessage: s.errorMessage,
      ),
    ),
  );
});

/// 个人食物库与最近常吃食物状态切片。
class FoodLibrarySlice {
  const FoodLibrarySlice({
    required this.foods, required this.recentFoods,
    required this.foodsLoaded, required this.foodWriteBusy,
    required this.selectedDate, required this.today, required this.isDemo,
  });

  final List<FoodItem> foods, recentFoods;
  final bool foodsLoaded, foodWriteBusy, isDemo;
  final String selectedDate, today;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FoodLibrarySlice &&
          foodsLoaded == other.foodsLoaded &&
          foodWriteBusy == other.foodWriteBusy &&
          selectedDate == other.selectedDate &&
          today == other.today &&
          isDemo == other.isDemo &&
          listEquals(foods, other.foods) &&
          listEquals(recentFoods, other.recentFoods);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(foods), Object.hashAll(recentFoods),
    foodsLoaded, foodWriteBusy, selectedDate, today, isDemo,
  );
}

/// 食物库窄切片 Provider（直接复用不可变列表引用并通过 `listEquals` 短路比对）。
final foodLibrarySliceProvider = Provider<FoodLibrarySlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => FoodLibrarySlice(
        foods: s.foods, recentFoods: s.recentFoods,
        foodsLoaded: s.foodsLoaded, foodWriteBusy: s.foodWriteBusy,
        selectedDate: s.selectedDate, today: s.today, isDemo: s.isDemo,
      ),
    ),
  );
});

/// 按键值字节内容比较演示模式照片映射（同引用 O(1) 短路，满足与 [_demoPhotosHash] 一致性契约）。
bool _demoPhotosEqual(Map<String, Uint8List> a, Map<String, Uint8List> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    final other = b[e.key];
    if (other == null || !listEquals(e.value, other)) return false;
  }
  return true;
}

/// 计算演示模式照片映射的无序摘要哈希：任何满足 `listEquals` 的字节数组均产生相同采样哈希。
int _demoPhotosHash(Map<String, Uint8List> m) => Object.hashAllUnordered([
  for (final e in m.entries)
    Object.hash(
      e.key,
      e.value.length,
      e.value.isEmpty ? 0 : e.value.first,
      e.value.isEmpty ? 0 : e.value[e.value.length >> 1],
      e.value.isEmpty ? 0 : e.value.last,
    ),
]);

/// 食光日记、餐照上传与历史餐次复用领域状态切片。
class JournalSlice {
  const JournalSlice({
    required this.today, required this.selectedDate,
    required this.summary, required this.goals,
    required this.busy, required this.errorMessage,
    required this.isOfflineCached, required this.isDemo,
    required this.mealCopyBusy, required this.uncertainMealCopy,
    required this.pendingMealDeletion, required this.mealClearBusy,
    required this.mealNotice, required this.pendingPhotos,
    required this.activePhotoSlots, required this.photoGeneration,
    required this.photoClearing, required this.demoPhotoBytes,
    required this.recentMeals, required this.recentMealsDate,
    required this.recentMealsError, required this.trendsRevision,
  });

  final String today, selectedDate;
  final DailySummary? summary;
  final DailyGoals goals;
  final bool busy, isOfflineCached, isDemo, mealCopyBusy, mealClearBusy, photoClearing;
  final String? errorMessage, recentMealsDate, recentMealsError;
  final UncertainMealCopy? uncertainMealCopy;
  final PendingMealDeletion? pendingMealDeletion;
  final MealNotice? mealNotice;
  final List<PendingMealPhoto> pendingPhotos;
  final Set<(String, MealType)> activePhotoSlots;
  final int photoGeneration, trendsRevision;
  final Map<String, Uint8List> demoPhotoBytes;
  final List<RecentMealSummary> recentMeals;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JournalSlice &&
          today == other.today &&
          selectedDate == other.selectedDate &&
          summary == other.summary &&
          goals == other.goals &&
          busy == other.busy &&
          errorMessage == other.errorMessage &&
          isOfflineCached == other.isOfflineCached &&
          isDemo == other.isDemo &&
          mealCopyBusy == other.mealCopyBusy &&
          uncertainMealCopy == other.uncertainMealCopy &&
          pendingMealDeletion == other.pendingMealDeletion &&
          mealClearBusy == other.mealClearBusy &&
          mealNotice == other.mealNotice &&
          photoGeneration == other.photoGeneration &&
          photoClearing == other.photoClearing &&
          recentMealsDate == other.recentMealsDate &&
          recentMealsError == other.recentMealsError &&
          trendsRevision == other.trendsRevision &&
          listEquals(pendingPhotos, other.pendingPhotos) &&
          setEquals(activePhotoSlots, other.activePhotoSlots) &&
          _demoPhotosEqual(demoPhotoBytes, other.demoPhotoBytes) &&
          listEquals(recentMeals, other.recentMeals);

  @override
  int get hashCode => Object.hashAll([
    today, selectedDate, summary, goals, busy, errorMessage, isOfflineCached,
    isDemo, mealCopyBusy, uncertainMealCopy, pendingMealDeletion, mealClearBusy,
    mealNotice, photoGeneration, photoClearing, recentMealsDate, recentMealsError,
    trendsRevision, Object.hashAll(pendingPhotos),
    Object.hashAllUnordered(activePhotoSlots), _demoPhotosHash(demoPhotoBytes),
    Object.hashAll(recentMeals),
  ]);
}

/// 食光日记窄切片 Provider。
final journalSliceProvider = Provider<JournalSlice>((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => JournalSlice(
        today: s.today, selectedDate: s.selectedDate,
        summary: s.summary, goals: s.goals,
        busy: s.busy, errorMessage: s.errorMessage,
        isOfflineCached: s.isOfflineCached, isDemo: s.isDemo,
        mealCopyBusy: s.mealCopyBusy, uncertainMealCopy: s.uncertainMealCopy,
        pendingMealDeletion: s.pendingMealDeletion, mealClearBusy: s.mealClearBusy,
        mealNotice: s.mealNotice, pendingPhotos: s.pendingPhotos,
        activePhotoSlots: s.activePhotoSlots, photoGeneration: s.photoGeneration,
        photoClearing: s.photoClearing, demoPhotoBytes: s.demoPhotoBytes,
        recentMeals: s.recentMeals, recentMealsDate: s.recentMealsDate,
        recentMealsError: s.recentMealsError, trendsRevision: s.trendsRevision,
      ),
    ),
  );
});
