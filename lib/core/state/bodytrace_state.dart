/// BodyTrace 全局不可变状态模型、会话模式枚举与核心异常定义。
///
/// 作为 `app_state.dart` 的一部分，统一承载四大 Tab 与快捷记录所需的客户端状态快照，
/// 并维护 `sessionEpoch`、`dataClearEpoch` 与 `aiRevision` 等细粒度变更计数。
part of 'app_state.dart';

/// 记餐请求遭遇超时或 5xx 等不确定响应时抛出，提示用户先在日记页核对是否已落库。
class MealSaveUnconfirmed extends ApiException {
  MealSaveUnconfirmed(String date, MealType mealType)
      : super(message: '记餐结果待确认，请先在日记中核对 $date 的${mealType.label}记录。');
}

/// 移动餐次条目时「已在目标餐次创建新快照，但删除原餐次旧条目失败」的部分成功异常。
class MealMovePartialException extends ApiException {
  const MealMovePartialException({
    required this.createdEntry,
    required super.message,
  });

  /// 已在目标餐次成功创建的新条目。
  final MealEntry createdEntry;
}

/// 应用当前所处的会话运行模式。
enum AppSessionMode {
  /// 冷启动读取本机偏好、安全存储 Token 与离线快照中。
  booting,

  /// 未登录或会话已失效退出。
  signedOut,

  /// 离线交互式演示预览模式（不读写远端 API）。
  demo,

  /// 已连接真实 BodyTrace 服务端的在线/离线缓存会话模式。
  live,
}

/// 将持久化字符串解析为 Flutter [ThemeMode]，未识别时返回 `null`。
ThemeMode? parseThemeMode(String? raw) => switch (raw) {
  'system' => ThemeMode.system,
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => null,
};

/// 离线缓存回退或断网重连尝试的一次性轻量提示信息。
class OfflineNotice {
  const OfflineNotice({
    required this.id,
    required this.message,
    this.isError = false,
  });

  /// 单调递增通知编号，用于 `ref.listen` 区分连续相同文案的提示。
  final int id;

  /// 面向用户展示的中文提示文案。
  final String message;

  /// 是否属于错误态提示。
  final bool isError;
}

/// 跨四大根 Tab 的统一不可变客户端状态，同时支持真实服务端会话与离线演示模式。
class BodyTraceState {
  const BodyTraceState({
    required this.mode,
    required this.baseUrl,
    required this.selectedDate,
    required this.today,
    this.sessionEpoch = 0,
    this.dataClearEpoch = 0,
    this.aiRevision = 0,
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
    this.workoutDraftRevision = 0,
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
    this.onboardingCompleted = true,
    this.errorMessage,
  });

  /// 当前会话模式。
  final AppSessionMode mode;

  /// 当前绑定的服务端基础地址。
  final String baseUrl;

  /// 当前选中的业务日期（`YYYY-MM-DD`，`Asia/Shanghai`）。
  final String selectedDate;

  /// 当前业务「今天」（`YYYY-MM-DD`，`Asia/Shanghai`）。
  final String today;

  /// 会话代数：在登录、登出、401 过期、切换服务端或注销账号时单调递增。
  final int sessionEpoch;

  /// 数据清空代数：在执行清空全部记录或提交账号注销后单调递增，供外围组件同步擦除缓存。
  final int dataClearEpoch;

  /// AI 营养对话与草稿修订计数：仅通知订阅了 AI 切片或面板的监听者，避免根 Tab 无关重建。
  final int aiRevision;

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

  /// 本地未确认训练动作/打卡草稿修订号：在创建、修改、放弃或清空草稿时单调递增。
  final int workoutDraftRevision;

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

  /// 是否已完成首次进入的欢迎引导（老用户或已看过引导时为 `true`）。
  final bool onboardingCompleted;
  final String? errorMessage;

  /// 查询指定日期与餐次下待核对或待重试的本地餐照列表。
  List<PendingMealPhoto> pendingPhotosFor(String date, MealType type) =>
      pendingPhotos
          .where((p) => p.slot.date == date && p.slot.mealType == type)
          .toList();

  /// 判断指定日期与餐次是否正在执行餐照上传或删除任务。
  bool photosBusyFor(String date, MealType type) =>
      activePhotoSlots.contains((date, type));

  /// 计算指定日期与餐次剩余可上传餐照张数（单餐上限 6 张）。
  int remainingPhotoCapacity(String date, MealType type) {
    if (summary == null || summary!.date != date) return 0;
    final group = summary!.byMeal.where((g) => g.mealType == type).firstOrNull;
    return (6 - (group?.photos.length ?? 0)).clamp(0, 6);
  }

  /// 是否处于离线演示预览模式。
  bool get isDemo => mode == AppSessionMode.demo;

  /// 当前是否已进入可交互会话（在线登录态或演示模式）。
  bool get isAuthenticated =>
      mode == AppSessionMode.demo || mode == AppSessionMode.live;

  /// 生成更新指定字段后的新状态实例；可空字段支持显式传入 `null` 清空。
  BodyTraceState copyWith({
    AppSessionMode? mode,
    String? baseUrl,
    String? selectedDate,
    String? today,
    int? sessionEpoch,
    int? dataClearEpoch,
    int? aiRevision,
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
    int? workoutDraftRevision,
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
    bool? onboardingCompleted,
    Object? errorMessage = _unset,
  }) {
    return BodyTraceState(
      mode: mode ?? this.mode,
      baseUrl: baseUrl ?? this.baseUrl,
      selectedDate: selectedDate ?? this.selectedDate,
      today: today ?? this.today,
      sessionEpoch: sessionEpoch ?? this.sessionEpoch,
      dataClearEpoch: dataClearEpoch ?? this.dataClearEpoch,
      aiRevision: aiRevision ?? this.aiRevision,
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
      workoutDraftRevision: workoutDraftRevision ?? this.workoutDraftRevision,
      workoutWriteBusy: workoutWriteBusy ?? this.workoutWriteBusy,
      foods: foods ?? this.foods,
      recentFoods: recentFoods ?? this.recentFoods,
      foodsLoaded: foodsLoaded ?? this.foodsLoaded,
      foodWriteBusy: foodWriteBusy ?? this.foodWriteBusy,
      recentMeals: recentMeals ?? this.recentMeals,
      recentMealsDate: identical(recentMealsDate, _unset)
          ? this.recentMealsDate
          : recentMealsDate as String?,
      recentMealsError: identical(recentMealsError, _unset)
          ? this.recentMealsError
          : recentMealsError as String?,
      mealCopyBusy: mealCopyBusy ?? this.mealCopyBusy,
      uncertainMealCopy: identical(uncertainMealCopy, _unset)
          ? this.uncertainMealCopy
          : uncertainMealCopy as UncertainMealCopy?,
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
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

/// `copyWith` 内部用于区分「未传参」与「显式置空 (`null`)」的哨兵对象。
const Object _unset = Object();
