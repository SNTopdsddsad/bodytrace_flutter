/// Step 12 · 工程架构治理自动化回归测试：
/// 1. `AppShell` 4 个保活根 Tab（`JournalScreen` / `SupplementsScreen` / `BodyScreen` / `ProfileScreen`）
///    细粒度 `.select(...)` 重绘隔离验证（含食光记餐、补剂打卡、血压/窄窗口锚点保持、AI 草稿、训练与食物库更新）；
/// 2. `WorkoutsScreen` 本地草稿放弃（`discardWorkoutDraft`）即时消退「核对」徽章及 `QuickCaptureScreen` `aiRevision` 同步验证；
/// 3. Step 10 会话与数据清空生命周期钩子（`sessionLifecycleProvider`：含失败登录零误触、断网 `reconnectSession` 推进）
///    及全部七大领域窄切片（`==` / `hashCode` 集合契约与跨切片隔离）验证；
/// 4. 状态层 `lib/core/state/` 与拆解后的巨型特性页面行数红线（`<= 600` 行）架构门禁。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_models.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_provider.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_service.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/profile/widgets/weight_journey_card.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:bodytrace_flutter/features/workouts/workouts_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 用于拦截真实 `Dio` 请求的内存适配器，覆盖登录失败、断网重连、训练草稿异常与注销流程。
class _FakeLifecycleAdapter implements HttpClientAdapter {
  bool offline = false;
  bool failNextWorkoutCreate503 = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'simulated offline',
      );
    }

    final path = options.uri.path;
    final method = options.method.toUpperCase();
    final today = BizDate.today();

    if (method == 'POST' && path == '/api/auth/phone-number/verify') {
      final rawData = options.data;
      final body = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : rawData is String && rawData.isNotEmpty
          ? Map<String, dynamic>.from(jsonDecode(rawData) as Map)
          : const <String, dynamic>{};
      if (body['code'] == '000000') {
        return ResponseBody.fromString(
          jsonEncode({'code': 'INVALID_OTP', 'message': '验证码错误'}),
          400,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'token': 'step12-live-token',
          'user': {
            'id': 'user-step12',
            'name': '林小禾',
            'phoneNumber': '+8613800138012',
            'phoneNumberVerified': true,
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'set-auth-token': ['step12-live-token'],
        },
      );
    }

    if (method == 'POST' &&
        path == '/api/v1/workouts/logs' &&
        failNextWorkoutCreate503) {
      failNextWorkoutCreate503 = false;
      return ResponseBody.fromString(
        jsonEncode({'error': '训练服务瞬时抖动'}),
        503,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    Map<String, dynamic> payload = <String, dynamic>{'ok': true};
    if (method == 'GET' && path == '/api/auth/get-session') {
      payload = {
        'user': {
          'id': 'user-step12',
          'name': '林小禾',
          'phoneNumber': '+8613800138012',
          'phoneNumberVerified': true,
        },
      };
    } else if (method == 'GET' && path == '/api/v1/summary') {
      payload = {
        'date': options.uri.queryParameters['date'] ?? today,
        'totals': {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
        'byMeal': <dynamic>[],
      };
    } else if (method == 'GET' && path == '/api/v1/measurements') {
      payload = {
        'range': options.uri.queryParameters['range'] ?? '30',
        'today': today,
        'entries': <dynamic>[],
        'targetWeightKg': 58.0,
      };
    } else if (method == 'GET' && path == '/api/v1/supplements') {
      payload = {
        'date': options.uri.queryParameters['date'] ?? today,
        'today': today,
        'supplements': <dynamic>[],
        'intakes': <dynamic>[],
        'windowIntakes': <dynamic>[],
        'recentDays': <dynamic>[],
      };
    } else if (method == 'GET' && path == '/api/v1/goals') {
      payload = {
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
      };
    } else if (method == 'GET' && path == '/api/v1/profile') {
      payload = {
        'profile': {
          'gender': 'female',
          'heightCm': 166.0,
          'weightKg': 60.0,
          'targetWeightKg': 56.0,
        },
      };
    } else if (method == 'GET' && path == '/api/v1/meals/recent') {
      payload = {'meals': <dynamic>[]};
    } else if (method == 'GET' &&
        (path == '/api/v1/foods' || path == '/api/v1/foods/recents')) {
      payload = {'foods': <dynamic>[]};
    } else if (method == 'GET' && path == '/api/v1/workouts') {
      final date = options.uri.queryParameters['date'] ?? today;
      final weekStart =
          options.uri.queryParameters['weekStart'] ?? getWeekRange(date).start;
      payload = {
        'date': date,
        'today': today,
        'exercises': [
          {
            'id': 'ex-bench',
            'name': '杠铃平板卧推',
            'note': '杠铃总重',
            'status': 'active',
            'sortOrder': 0,
            'createdAt': '2026-12-01T00:00:00.000Z',
            'updatedAt': '2026-12-01T00:00:00.000Z',
          },
        ],
        'dayLogs': <dynamic>[],
        'weekSummary': {
          'weekStart': weekStart,
          'weekEnd': getWeekRange(date).end,
          'trainedDays': 0,
          'exerciseCount': 0,
          'totalSets': 0,
          'totalReps': 0,
          'totalVolumeKg': 0.0,
          'prCount': 0,
          'trainedDates': <dynamic>[],
        },
      };
    } else if (method == 'DELETE' && path == '/api/v1/records') {
      payload = {
        'ok': true,
        'cleared': {
          'mealEntries': 3,
          'measurements': 2,
          'mealPhotos': 1,
          'supplementIntakes': 2,
          'workoutLogs': 1,
        },
      };
    } else if (method == 'DELETE' && path == '/api/v1/account') {
      payload = {
        'ok': true,
        'graceDays': 7,
        'deletionRequestedAt': '2026-12-09T15:00:00.000Z',
        'effectiveAt': '2026-12-16T15:00:00.000Z',
      };
    }

    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 用于 Widget 测试（FakeAsync 环境）的轻量 API 客户端桩，避免 Dio 底层定时器阻塞帧调度。
class _StubWorkoutWidgetApi extends BodyTraceApiClient {
  _StubWorkoutWidgetApi() : super(baseUrl: 'https://www.aigcwe.com');

  bool failNextWorkoutCreate503 = true;

  @override
  Future<Response<dynamic>> postWithResponse(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/phone-number/verify') {
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        headers: Headers.fromMap({
          'set-auth-token': ['widget-live-token'],
        }),
        data: {
          'token': 'widget-live-token',
          'user': {
            'id': 'user-step12-w',
            'name': '林小禾',
            'phoneNumber': '+8613800138012',
            'phoneNumberVerified': true,
          },
        },
      );
    }
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'ok': true},
    );
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/workouts/logs' && failNextWorkoutCreate503) {
      failNextWorkoutCreate503 = false;
      throw const ApiException(message: '训练服务瞬时抖动', statusCode: 503);
    }
    return {'ok': true};
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async => getCancellable(path, queryParameters: queryParameters);

  @override
  Future<dynamic> getCancellable(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    final today = BizDate.today();
    if (path == '/api/v1/summary') {
      return {
        'date': (queryParameters?['date'] as String?) ?? today,
        'totals': {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
        'byMeal': <dynamic>[],
      };
    }
    if (path == '/api/v1/measurements') {
      return {
        'range': '30',
        'today': today,
        'entries': <dynamic>[],
        'targetWeightKg': 58.0,
      };
    }
    if (path == '/api/v1/supplements') {
      return {
        'date': (queryParameters?['date'] as String?) ?? today,
        'today': today,
        'supplements': <dynamic>[],
        'intakes': <dynamic>[],
        'windowIntakes': <dynamic>[],
        'recentDays': <dynamic>[],
      };
    }
    if (path == '/api/v1/goals') {
      return {
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
      };
    }
    if (path == '/api/v1/profile') {
      return {
        'profile': {
          'gender': 'female',
          'heightCm': 166.0,
          'weightKg': 60.0,
          'targetWeightKg': 56.0,
        },
      };
    }
    if (path == '/api/v1/meals/recent') return {'meals': <dynamic>[]};
    if (path == '/api/v1/foods' ||
        path == '/api/v1/foods/recents' ||
        path == '/api/v1/foods/reference') {
      return {'foods': <dynamic>[], 'items': <dynamic>[]};
    }
    if (path == '/api/v1/workouts') {
      final date = (queryParameters?['date'] as String?) ?? today;
      final range = getWeekRange(date);
      final prevRange = getWeekRange(BizDate.shift(range.start, -7));
      Map<String, dynamic> emptySummary(String s, String e) => {
        'weekStart': s,
        'weekEnd': e,
        'trainingDays': 0,
        'exerciseCheckins': 0,
        'totalSets': 0,
        'totalVolumeKg': 0.0,
        'prCount': 0,
      };
      return {
        'date': date,
        'today': today,
        'timeZone': 'Asia/Shanghai',
        'exercises': [
          {
            'id': 'ex-bench',
            'name': '杠铃平板卧推',
            'note': '杠铃总重',
            'status': 'active',
            'sortOrder': 0,
            'createdAt': '2026-12-01T00:00:00.000Z',
            'updatedAt': '2026-12-01T00:00:00.000Z',
          },
        ],
        'dayLogs': <dynamic>[],
        'previousByExercise': <String, dynamic>{},
        'recentDays': <dynamic>[],
        'weekReview': {
          'weekStart': range.start,
          'weekEnd': range.end,
          'previousWeekStart': prevRange.start,
          'previousWeekEnd': prevRange.end,
          'current': emptySummary(range.start, range.end),
          'previous': emptySummary(prevRange.start, prevRange.end),
          'entries': <dynamic>[],
        },
      };
    }
    return {'ok': true};
  }
}

/// 静默本地通知网关桩，避免 Widget 测试访问原生推送通道。
class _NoopNotificationGateway implements LocalNotificationGateway {
  @override
  bool get isSupported => false;

  @override
  Future<void> initialize({
    required void Function(String? payload) onNotificationTap,
  }) async {}

  @override
  Future<String?> getLaunchPayload() async => null;

  @override
  Future<ReminderPermissionStatus> checkPermission({
    required bool previouslyPrompted,
  }) async => ReminderPermissionStatus.unsupported;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> openSystemSettings() async => false;

  @override
  Future<Set<int>> pendingIds() async => const <int>{};

  @override
  Future<void> schedule(ScheduledSupplementNotification notification) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}
}

/// 将四大根 Tab 的调试构建计数器统一清零。
void _resetRootTabBuildCounts() {
  JournalScreen.debugBuildCount = 0;
  SupplementsScreen.debugBuildCount = 0;
  BodyScreen.debugBuildCount = 0;
  ProfileScreen.debugBuildCount = 0;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _resetRootTabBuildCounts();
  });

  group('Step 12 · AppShell 4-Tab 细粒度 .select 重建隔离与草稿修订同步', () {
    testWidgets(
      'IndexedStack 保活四页下：食光记餐、补剂打卡、血压/窄窗口停留、AI 草稿、训练与食物库互不触发无关 Tab 重建',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final controller = BodyTraceController(
          secureStore: MemoryKeyValueStore(),
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          prefs: AppPreferences(null),
          autoBootstrap: false,
        )..enterDemoMode();

        final container = ProviderContainer(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => controller),
            localNotificationGatewayProvider.overrideWithValue(
              _NoopNotificationGateway(),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const AppShell(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(JournalScreen.debugBuildCount, greaterThan(0));
        expect(SupplementsScreen.debugBuildCount, greaterThan(0));
        expect(BodyScreen.debugBuildCount, greaterThan(0));
        expect(ProfileScreen.debugBuildCount, greaterThan(0));

        // 记录 30 天宽窗口下 ProfileScreen WeightJourneyCard 的初始起点锚点与记录数。
        final initialWeightCard = tester.widget<WeightJourneyCard>(
          find.byType(WeightJourneyCard, skipOffstage: false),
        );
        final anchorEarliestKg = initialWeightCard.earliestWeightKg;
        final anchorEntryCount = initialWeightCard.weightEntryCount;
        expect(anchorEarliestKg, isNotNull);
        expect(anchorEntryCount, greaterThanOrEqualTo(5));

        // 1. 食光记餐写入：仅 JournalScreen 重建，其余 3 个根 Tab 必须 0 次重建。
        _resetRootTabBuildCounts();
        await controller.logQuickSnapshotMeal(
          mealType: MealType.snack,
          name: '美式咖啡',
          grams: 250,
          caloriesPer100g: 4,
          proteinPer100g: 0.2,
          carbsPer100g: 0.6,
          fatPer100g: 0,
        );
        await tester.pumpAndSettle();

        expect(JournalScreen.debugBuildCount, greaterThan(0));
        expect(SupplementsScreen.debugBuildCount, 0);
        expect(BodyScreen.debugBuildCount, 0);
        expect(ProfileScreen.debugBuildCount, 0);

        // 2. 切换补剂打卡状态：SupplementsScreen 重建，BodyScreen 与 ProfileScreen 0 次重建。
        _resetRootTabBuildCounts();
        final suppDash = controller.state.supplements!;
        final today = controller.state.selectedDate;
        final weekday = BizDate.weekdayMonday0(today);
        final targetSupp = suppDash.supplements.firstWhere(
          (item) =>
              item.isActive &&
              item.schedule.isNotEmpty &&
              item.isScheduledOnWeekday(weekday),
        );
        final targetSlot = targetSupp.schedule.first;
        final existingIntake = suppDash.intakes
            .where(
              (i) => i.supplementId == targetSupp.id && i.slot == targetSlot.slot,
            )
            .firstOrNull;

        await controller.toggleSupplementCheckIn(
          date: today,
          supplement: targetSupp,
          slot: targetSlot.slot,
          quantity: targetSlot.quantity,
          existingIntake: existingIntake,
        );
        await tester.pumpAndSettle();

        expect(SupplementsScreen.debugBuildCount, greaterThan(0));
        expect(JournalScreen.debugBuildCount, 0);
        expect(BodyScreen.debugBuildCount, 0);
        expect(ProfileScreen.debugBuildCount, 0);

        // 3. 新增血压测量记录：仅 BodyScreen 重建，其余 3 个根 Tab 0 次重建。
        _resetRootTabBuildCounts();
        await controller.recordMeasurement(
          MeasurementWritePayload.bloodPressure(
            date: controller.state.today,
            systolic: 118,
            diastolic: 76,
            period: BpPeriod.morning,
          ),
        );
        await tester.pumpAndSettle();

        expect(BodyScreen.debugBuildCount, greaterThan(0));
        expect(SupplementsScreen.debugBuildCount, 0);
        expect(JournalScreen.debugBuildCount, 0);
        expect(ProfileScreen.debugBuildCount, 0);

        // 4. 切换到更窄窗口（range = '7'）并持续停留在 '7'：
        //    切换当下与后续其他 Tab 的连续状态发射均不得触发 ProfileScreen 重建，且宽窗口起点锚点不丢失。
        _resetRootTabBuildCounts();
        await controller.setMeasurementRange('7');
        await tester.pumpAndSettle();

        expect(BodyScreen.debugBuildCount, greaterThan(0));
        expect(SupplementsScreen.debugBuildCount, 0);
        expect(JournalScreen.debugBuildCount, 0);
        expect(ProfileScreen.debugBuildCount, 0);

        // 停留在 range = '7' 期间执行补剂打卡与 AI 草稿生成：ProfileScreen 必须继续保持 0 重建！
        _resetRootTabBuildCounts();
        final latestSuppDash = controller.state.supplements!;
        final latestExisting = latestSuppDash.intakes
            .where(
              (i) => i.supplementId == targetSupp.id && i.slot == targetSlot.slot,
            )
            .firstOrNull;
        await controller.toggleSupplementCheckIn(
          date: today,
          supplement: targetSupp,
          slot: targetSlot.slot,
          quantity: targetSlot.quantity,
          existingIntake: latestExisting,
        );
        await tester.pumpAndSettle();
        expect(ProfileScreen.debugBuildCount, 0);

        _resetRootTabBuildCounts();
        final aiFuture = controller.sendAi('两个生煎包和一杯豆浆');
        await tester.pump(const Duration(milliseconds: 250));
        await aiFuture;
        await tester.pumpAndSettle();
        expect(controller.ai.drafts, isNotEmpty);

        expect(JournalScreen.debugBuildCount, 0);
        expect(SupplementsScreen.debugBuildCount, 0);
        expect(BodyScreen.debugBuildCount, 0);
        expect(ProfileScreen.debugBuildCount, 0);

        // 即使因修改热量目标主动重建一次 ProfileScreen，停留在 '7' 天窄窗口下的体重起点锚点依旧稳固不回退。
        await controller.saveGoals(
          controller.state.goals.copyWith(calories: 1950),
        );
        await tester.pumpAndSettle();
        final narrowedWeightCard = tester.widget<WeightJourneyCard>(
          find.byType(WeightJourneyCard, skipOffstage: false),
        );
        expect(narrowedWeightCard.earliestWeightKg, anchorEarliestKg);
        expect(narrowedWeightCard.weightEntryCount, anchorEntryCount);

        // 5. 更新力量训练记录与编辑食物库单条收藏：4 个根 Tab 全部 0 次重建。
        _resetRootTabBuildCounts();
        final workoutDay = await controller.loadWorkoutDashboard(
          today,
          getWeekRange(today).start,
        );
        final unloggedExercise = workoutDay.exercises.firstWhere(
          (ex) =>
              ex.status == 'active' &&
              workoutDay.dayLogs.every((log) => log.exerciseId != ex.id),
        );
        await controller.createWorkoutLog(
          unloggedExercise.id,
          today,
          WorkoutLogUpdatePayload(
            const [WorkoutSet(reps: 10, weightKg: 40)],
            null,
          ),
        );
        final firstFood = controller.state.foods.first;
        await controller.updateFood(
          firstFood.id,
          FoodPatchPayload(isFavorite: !firstFood.isFavorite),
        );
        await tester.pumpAndSettle();

        expect(JournalScreen.debugBuildCount, 0);
        expect(SupplementsScreen.debugBuildCount, 0);
        expect(BodyScreen.debugBuildCount, 0);
        expect(ProfileScreen.debugBuildCount, 0);
      },
    );

    testWidgets(
      'WorkoutsScreen 在 discardWorkoutDraft 后立即刷新消退「核对」徽章，且 QuickCaptureScreen 输入即同步清除 AI 错误并推进 aiRevision',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final api = _StubWorkoutWidgetApi();
        final controller = BodyTraceController(
          secureStore: MemoryKeyValueStore(),
          prefs: AppPreferences(null),
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          autoBootstrap: false,
        );
        final container = ProviderContainer(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => controller),
          ],
        );
        addTearDown(container.dispose);

        await controller.signInWithPhoneOtp(
          phone: '+8613800138012',
          code: '123456',
        );
        final today = controller.state.today;

        // 模拟创建训练记录遭遇 503，留下待核对的本地训练草稿。
        await expectLater(
          controller.createWorkoutLog(
            'ex-bench',
            today,
            WorkoutLogUpdatePayload(
              const [WorkoutSet(reps: 8, weightKg: 60)],
              null,
            ),
          ),
          throwsA(isA<ApiException>()),
        );
        expect(controller.pendingWorkoutDraft('ex-bench', today), isNotNull);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const WorkoutsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('核对'), findsOneWidget);

        // 放弃本地未确认草稿 -> workoutDraftRevision 递增 -> UI 立即重建消退「核对」胶囊。
        controller.discardWorkoutDraft('ex-bench', today);
        await tester.pumpAndSettle();
        expect(find.text('核对'), findsNothing);

        // 验证 QuickCaptureScreen 输入框清理 chat.error 时同步推进 aiRevision。
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              key: const ValueKey('capture-ai-rev-app'),
              theme: AppTheme.light(),
              home: const QuickCaptureScreen(initialMode: CaptureMode.input),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 在未配置本机 Key 的在线模式下调用 sendAi 产生错误态。
        await controller.sendAi('一碗牛肉面');
        await tester.pumpAndSettle();
        expect(controller.ai.error, isNotEmpty);
        final revBeforeType = controller.state.aiRevision;

        await tester.enterText(find.byType(TextField).first, '鸡胸肉');
        // 推进 350ms 排空 QuickCaptureScreen 的 300ms 参考食物防抖检索定时器。
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(controller.ai.error, isEmpty);
        expect(controller.state.aiRevision, greaterThan(revBeforeType));
      },
    );
  });

  group('Step 12 · Step 10 会话生命周期钩子与全部七大领域窄切片契约', () {
    test(
      '失败登录不推进 sessionEpoch、reconnectSession 恢复推进 sessionEpoch，且全部 7 个领域切片具备值相等与隔离保证',
      () async {
        final adapter = _FakeLifecycleAdapter();
        final dio = Dio(BaseOptions(baseUrl: 'https://www.aigcwe.com'))
          ..httpClientAdapter = adapter;
        final api = BodyTraceApiClient(
          baseUrl: 'https://www.aigcwe.com',
          dio: dio,
        );
        final secureStore = MemoryKeyValueStore();
        final controller = BodyTraceController(
          secureStore: secureStore,
          prefs: AppPreferences(null),
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          autoBootstrap: false,
        );
        final container = ProviderContainer(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => controller),
          ],
        );
        addTearDown(container.dispose);

        final lifecycleSnapshots = <SessionLifecycleSnapshot>[];
        container.listen<SessionLifecycleSnapshot>(
          sessionLifecycleProvider,
          (_, next) => lifecycleSnapshots.add(next),
          fireImmediately: true,
        );

        final initial = container.read(sessionLifecycleProvider);
        expect(initial.mode, AppSessionMode.signedOut);
        expect(initial.sessionEpoch, 0);
        expect(initial.dataClearEpoch, 0);
        expect(lifecycleSnapshots, hasLength(1));

        // 1. 失败的验证码登录：不得推进 sessionEpoch，也不得触发任何 sessionLifecycleProvider 通知。
        await expectLater(
          controller.signInWithPhoneOtp(
            phone: '+8613800138012',
            code: '000000',
          ),
          throwsA(isA<ApiException>()),
        );
        await container.pump();
        expect(container.read(sessionLifecycleProvider).sessionEpoch, 0);
        expect(lifecycleSnapshots, hasLength(1));

        // 2. 成功的验证码登录：仅原子触发 1 次 sessionLifecycleProvider 通知。
        await controller.signInWithPhoneOtp(
          phone: '+8613800138012',
          code: '123456',
        );
        await container.pump();
        final afterLogin = container.read(sessionLifecycleProvider);
        expect(afterLogin.mode, AppSessionMode.live);
        expect(afterLogin.userId, 'user-step12');
        expect(afterLogin.sessionEpoch, 1);
        expect(lifecycleSnapshots, hasLength(2));

        // 3. 在线清空记录与注销账号：分别与同时推进 dataClearEpoch / sessionEpoch。
        await controller.clearAllRecords();
        await container.pump();
        final afterClear = container.read(sessionLifecycleProvider);
        expect(afterClear.dataClearEpoch, 1);
        expect(afterClear.sessionEpoch, 1);

        await controller.requestAccountDeletion();
        await container.pump();
        final afterDelete = container.read(sessionLifecycleProvider);
        expect(afterDelete.mode, AppSessionMode.signedOut);
        expect(afterDelete.dataClearEpoch, 2);
        expect(afterDelete.sessionEpoch, 2);

        // 4. 模拟无快照离线冷启动落入 hasSavedSession -> 恢复网络调用 reconnectSession() 必须推进 sessionEpoch。
        await secureStore.write(StorageKeys.authToken, 'step12-live-token');
        adapter.offline = true;
        await controller.bootstrap();
        await container.pump();
        final offlineSignedOut = container.read(sessionLifecycleProvider);
        expect(offlineSignedOut.mode, AppSessionMode.signedOut);
        expect(controller.state.hasSavedSession, isTrue);

        adapter.offline = false;
        final reconnected = await controller.reconnectSession();
        await container.pump();
        expect(reconnected, isTrue);
        final afterReconnect = container.read(sessionLifecycleProvider);
        expect(afterReconnect.mode, AppSessionMode.live);
        expect(
          afterReconnect.sessionEpoch,
          greaterThan(offlineSignedOut.sessionEpoch),
        );

        // 5. 切入演示模式并验证全部 7 个领域窄切片 Provider 的读取、跨切片隔离与集合 == / hashCode 契约。
        controller.enterDemoMode();
        await container.pump();

        var authEvents = 0;
        var aiEvents = 0;
        var workoutEvents = 0;
        var measEvents = 0;
        var suppEvents = 0;
        var foodEvents = 0;
        var journalEvents = 0;

        final subs = [
          container.listen(authSessionSliceProvider, (_, _) => authEvents++),
          container.listen(aiNutritionSliceProvider, (_, _) => aiEvents++),
          container.listen(workoutSliceProvider, (_, _) => workoutEvents++),
          container.listen(measurementSliceProvider, (_, _) => measEvents++),
          container.listen(supplementSliceProvider, (_, _) => suppEvents++),
          container.listen(foodLibrarySliceProvider, (_, _) => foodEvents++),
          container.listen(journalSliceProvider, (_, _) => journalEvents++),
        ];
        addTearDown(() {
          for (final sub in subs) {
            sub.close();
          }
        });

        expect(container.read(aiNutritionSliceProvider).aiConfigured, isTrue);

        // (a) 仅推进 AI 会话（notifyAi -> aiRevision++）：仅 aiNutritionSliceProvider 收到通知。
        controller.notifyAi();
        await container.pump();
        expect(aiEvents, 1);
        expect(authEvents, 0);
        expect(workoutEvents, 0);
        expect(measEvents, 0);
        expect(suppEvents, 0);
        expect(foodEvents, 0);
        expect(journalEvents, 0);

        // (b) 仅放弃本地训练草稿（workoutDraftRevision++）：仅 workoutSliceProvider 收到通知。
        aiEvents = 0;
        controller.discardWorkoutDraft('demo-none', controller.state.today);
        await container.pump();
        expect(workoutEvents, 1);
        expect(aiEvents, 0);
        expect(measEvents, 0);
        expect(suppEvents, 0);
        expect(foodEvents, 0);
        expect(journalEvents, 0);

        // (c) 验证含集合字段的 FoodLibrarySlice 与 JournalSlice 严格满足 a == b => a.hashCode == b.hashCode。
        final foodSliceA = container.read(foodLibrarySliceProvider);
        final foodSliceB = FoodLibrarySlice(
          foods: List<FoodItem>.of(foodSliceA.foods),
          recentFoods: List<FoodItem>.of(foodSliceA.recentFoods),
          foodsLoaded: foodSliceA.foodsLoaded,
          foodWriteBusy: foodSliceA.foodWriteBusy,
          selectedDate: foodSliceA.selectedDate,
          today: foodSliceA.today,
          isDemo: foodSliceA.isDemo,
        );
        expect(foodSliceA, equals(foodSliceB));
        expect(foodSliceA.hashCode, equals(foodSliceB.hashCode));

        final journalA = container.read(journalSliceProvider);
        final journalB = JournalSlice(
          today: journalA.today,
          selectedDate: journalA.selectedDate,
          summary: journalA.summary,
          goals: journalA.goals,
          busy: journalA.busy,
          errorMessage: journalA.errorMessage,
          isOfflineCached: journalA.isOfflineCached,
          isDemo: journalA.isDemo,
          mealCopyBusy: journalA.mealCopyBusy,
          uncertainMealCopy: journalA.uncertainMealCopy,
          pendingMealDeletion: journalA.pendingMealDeletion,
          mealClearBusy: journalA.mealClearBusy,
          mealNotice: journalA.mealNotice,
          pendingPhotos: List<PendingMealPhoto>.of(journalA.pendingPhotos),
          activePhotoSlots: Set<(String, MealType)>.of(
            journalA.activePhotoSlots,
          ),
          photoGeneration: journalA.photoGeneration,
          photoClearing: journalA.photoClearing,
          demoPhotoBytes: {'p1': Uint8List.fromList([10, 20, 30])},
          recentMeals: List<RecentMealSummary>.of(journalA.recentMeals),
          recentMealsDate: journalA.recentMealsDate,
          recentMealsError: journalA.recentMealsError,
          trendsRevision: journalA.trendsRevision,
        );
        final journalC = JournalSlice(
          today: journalA.today,
          selectedDate: journalA.selectedDate,
          summary: journalA.summary,
          goals: journalA.goals,
          busy: journalA.busy,
          errorMessage: journalA.errorMessage,
          isOfflineCached: journalA.isOfflineCached,
          isDemo: journalA.isDemo,
          mealCopyBusy: journalA.mealCopyBusy,
          uncertainMealCopy: journalA.uncertainMealCopy,
          pendingMealDeletion: journalA.pendingMealDeletion,
          mealClearBusy: journalA.mealClearBusy,
          mealNotice: journalA.mealNotice,
          pendingPhotos: List<PendingMealPhoto>.of(journalA.pendingPhotos),
          activePhotoSlots: Set<(String, MealType)>.of(
            journalA.activePhotoSlots,
          ),
          photoGeneration: journalA.photoGeneration,
          photoClearing: journalA.photoClearing,
          demoPhotoBytes: {'p1': Uint8List.fromList([10, 20, 30])},
          recentMeals: List<RecentMealSummary>.of(journalA.recentMeals),
          recentMealsDate: journalA.recentMealsDate,
          recentMealsError: journalA.recentMealsError,
          trendsRevision: journalA.trendsRevision,
        );
        expect(journalB, equals(journalC));
        expect(journalB.hashCode, equals(journalC.hashCode));
      },
    );
  });

  group('Step 12 · 状态层与重构页面文件行数架构红线（<= 600 行）', () {
    test('lib/core/state 全部文件及拆解后的特性入口与子组件文件均严格 <= 600 行', () {
      final stateDir = Directory('lib/core/state');
      expect(stateDir.existsSync(), isTrue);

      final stateFiles = stateDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(stateFiles, isNotEmpty);

      for (final file in stateFiles) {
        final lineCount = file.readAsLinesSync().length;
        expect(
          lineCount,
          lessThanOrEqualTo(600),
          reason: '状态层文件 ${file.path} 超出 600 行红线（当前 $lineCount 行）',
        );
      }

      const refactoredEntryFiles = <String>[
        'lib/features/journal/journal_screen.dart',
        'lib/features/supplements/supplements_screen.dart',
        'lib/features/body/body_screen.dart',
        'lib/features/profile/profile_screen.dart',
        'lib/features/profile/profile_editor_sheets.dart',
        'lib/features/capture/quick_capture_screen.dart',
        'lib/features/capture/meal_photo_camera.dart',
        'lib/features/capture/meal_reuse_panel.dart',
        'lib/features/workouts/workouts_screen.dart',
        'lib/features/foods/food_lookup_panel.dart',
        'lib/features/ai/ai_nutrition_panel.dart',
        'lib/features/ai/deepseek_config_sheet.dart',
      ];

      for (final relativePath in refactoredEntryFiles) {
        final file = File(relativePath);
        expect(file.existsSync(), isTrue, reason: '缺少特性入口文件 $relativePath');
        final lineCount = file.readAsLinesSync().length;
        expect(
          lineCount,
          lessThanOrEqualTo(600),
          reason: '重构入口文件 $relativePath 超出 600 行红线（当前 $lineCount 行）',
        );
      }

      const extractedDirs = <String>[
        'lib/core/health',
        'lib/core/widgets_bridge',
        'lib/features/journal/widgets',
        'lib/features/supplements/widgets',
        'lib/features/body/widgets',
        'lib/features/body/sheets',
        'lib/features/profile/widgets',
        'lib/features/profile/sheets',
        'lib/features/capture/widgets',
        'lib/features/capture/sheets',
        'lib/features/capture/camera_widgets',
        'lib/features/workouts/widgets',
        'lib/features/foods/widgets',
        'lib/features/foods/sheets',
        'lib/features/ai/widgets',
      ];

      for (final dirPath in extractedDirs) {
        final dir = Directory(dirPath);
        expect(dir.existsSync(), isTrue, reason: '缺少拆分子目录 $dirPath');
        final dartFiles = dir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'));
        for (final file in dartFiles) {
          final lineCount = file.readAsLinesSync().length;
          expect(
            lineCount,
            lessThanOrEqualTo(600),
            reason: '拆分子组件 ${file.path} 超出 600 行红线（当前 $lineCount 行）',
          );
        }
      }
    });
  });
}
