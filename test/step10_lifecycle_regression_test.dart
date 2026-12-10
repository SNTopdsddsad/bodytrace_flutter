/// Step 10 · 生命周期竞态、冷启动深链防劫持、前台恢复 HealthKit 静默刷新与部分导入失败幂等重试回归测试。
///
/// 专项覆盖冷眼审查（#93）识别的四类边界场景：
/// 1. `booting -> live` 保留冷启动深链 vs `booting -> signedOut` / `signedOut` 无条件擦除深链防登录劫持；
/// 2. `AppLifecycleState.resumed` 自动触发 `HealthSyncController.refreshOnResume`（含 10s 节流与 4-Tab 零误重建）；
/// 3. 在线登录首刷 `GET /api/v1/summary` 在途期间阻止 HealthKit 抢先推送 `consumedKcal: 0` 假快照，
///    以及切换历史日期 `selectedDate != today` 在途期间消除今日余额泄露与 `0 kcal` 假缺口闪烁；
/// 4. `importCandidates` 第 1 条成功、第 2 条 503 失败时的幂等去重持久化、重试仅发剩余项及关窗零残留错误横幅。
library;

import 'dart:async';
import 'dart:convert';

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/health/health_sync_provider.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_models.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_provider.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_service.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets_bridge/widget_sync_provider.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可统计查询次数并注入活动与测量样本的内存 HealthKit 网关桩。
class _CountingHealthGateway implements HealthSyncGateway {
  _CountingHealthGateway({this.supported = true});
  final bool supported;
  int dailyActivityReads = 0;
  final Map<String, HealthDailyActivity> activityByDate = {};
  List<HealthMeasurementSample> samples = const [];

  @override
  Future<HealthAvailability> getAvailability() async => HealthAvailability(
    supported: supported, platform: supported ? 'ios' : 'android',
  );
  @override
  Future<bool> requestReadAuthorization() async => supported;
  @override
  Future<HealthDailyActivity> readDailyActivity(String date) async {
    dailyActivityReads++;
    return activityByDate[date] ?? HealthDailyActivity.empty(date);
  }
  @override
  Future<List<HealthMeasurementSample>> readRecentMeasurements({int days = 30}) async =>
      List<HealthMeasurementSample>.unmodifiable(samples);
}

/// 支持预设冷启动初始深链与热深链广播的小组件桥接网关桩。
class _LifecycleWidgetGateway implements WidgetBridgeGateway {
  _LifecycleWidgetGateway({this.initialDeepLink});
  WidgetDeepLinkTarget? initialDeepLink;
  final _deepLinks = StreamController<WidgetDeepLinkTarget>.broadcast();
  final List<String> updatedSnapshots = [];
  int clearCount = 0;

  @override
  Stream<WidgetDeepLinkTarget> get onDeepLink => _deepLinks.stream;
  @override
  Future<bool> updateSnapshot(String json) async {
    updatedSnapshots.add(json);
    return true;
  }
  @override
  Future<bool> clearSnapshot() async {
    clearCount++;
    return true;
  }
  @override
  Future<WidgetDeepLinkTarget?> consumeInitialDeepLink() async {
    final link = initialDeepLink;
    initialDeepLink = null;
    return link;
  }
  void emitDeepLink(WidgetDeepLinkTarget target) => _deepLinks.add(target);
  @override
  void dispose() => unawaited(_deepLinks.close());
}

/// 静默本地通知网关桩。
class _SilentNotificationGateway implements LocalNotificationGateway {
  @override
  bool get isSupported => false;
  @override
  Future<void> initialize({required void Function(String? payload) onNotificationTap}) async {}
  @override
  Future<String?> getLaunchPayload() async => null;
  @override
  Future<ReminderPermissionStatus> checkPermission({required bool previouslyPrompted}) async =>
      ReminderPermissionStatus.unsupported;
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

/// 支持挂起指定日期 `GET /api/v1/summary` 与模拟第 N 次指标写入 503 失败的测试 API 桩。
class _RaceControlApi extends BodyTraceApiClient {
  _RaceControlApi() : super(baseUrl: 'https://www.aigcwe.com');

  bool sessionUnauthorized = false;
  Completer<void>? sessionHolder;
  final Map<String, Completer<void>> summaryHolders = {};
  int? failOnMeasurementPostNumber;
  int _measurementPostAttempts = 0;
  final List<String> capturedRequestIds = [];
  final List<Map<String, dynamic>> entries = [];

  @override
  Future<Response<dynamic>> postWithResponse(String path, {Object? data, Map<String, dynamic>? queryParameters}) async =>
      Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        headers: Headers.fromMap({'set-auth-token': ['race-live-token']}),
        data: {
          'token': 'race-live-token',
          'user': {'id': 'u-race-1', 'name': '林小禾', 'phoneNumber': '+8613800138099', 'phoneNumberVerified': true},
        },
      );

  @override
  Future<dynamic> post(String path, {Object? data, Map<String, dynamic>? queryParameters}) async {
    if (path == '/api/v1/measurements') {
      _measurementPostAttempts++;
      final body = Map<String, dynamic>.from(data as Map);
      final reqId = (body['requestId'] ?? '').toString();
      capturedRequestIds.add(reqId);
      if (failOnMeasurementPostNumber == _measurementPostAttempts) {
        throw const ApiException(message: '服务繁忙，请稍后重试', statusCode: 503);
      }
      final entry = <String, dynamic>{
        'id': 'm-$_measurementPostAttempts', 'version': 1, 'createdAt': '2026-12-10T07:00:00Z',
        ...Map<String, dynamic>.from(body['measurement'] as Map),
      };
      entries.insert(0, entry);
      return {'entry': entry};
    }
    return {'ok': true};
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? queryParameters}) =>
      getCancellable(path, queryParameters: queryParameters);

  @override
  Future<dynamic> getCancellable(String path, {Map<String, dynamic>? queryParameters, CancelToken? cancelToken}) async {
    final today = BizDate.today();
    final date = (queryParameters?['date'] as String?) ?? today;
    if (path == '/api/auth/get-session') {
      final sHold = sessionHolder;
      if (sHold != null && !sHold.isCompleted) await sHold.future;
      if (sessionUnauthorized) throw const ApiException(message: 'Unauthorized', statusCode: 401);
      return {'user': {'id': 'u-race-1', 'name': '林小禾', 'phoneNumber': '+8613800138099', 'phoneNumberVerified': true}};
    }
    if (path == '/api/v1/summary') {
      final holder = summaryHolders[date];
      if (holder != null && !holder.isCompleted) await holder.future;
      return {
        'date': date,
        'totals': {'calories': date == today ? 1460 : 980, 'protein': 110, 'carbs': 155, 'fat': 42},
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
        'byMeal': <dynamic>[],
      };
    }
    if (path == '/api/v1/measurements') {
      Map<String, dynamic>? latestOf(String k) => entries.where((e) => e['kind'] == k).firstOrNull;
      return {
        'range': '30', 'today': today, 'targetWeightKg': 56.0, 'entries': List<Map<String, dynamic>>.of(entries),
        'latest': {'weight': latestOf('weight'), 'bodyFat': latestOf('bodyFat'), 'bloodPressure': latestOf('bloodPressure')},
      };
    }
    if (path == '/api/v1/supplements') {
      return {'date': date, 'today': today, 'supplements': <dynamic>[], 'intakes': <dynamic>[], 'windowIntakes': <dynamic>[], 'recentDays': <dynamic>[]};
    }
    if (path == '/api/v1/goals') return {'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55}};
    if (path == '/api/v1/profile') return {'profile': {'gender': 'female', 'heightCm': 165.0, 'weightKg': 60.0, 'targetWeightKg': 56.0}};
    if (path == '/api/v1/meals/recent') return {'meals': <dynamic>[]};
    if (path.startsWith('/api/v1/foods')) return {'foods': <dynamic>[], 'items': <dynamic>[]};
    return {'ok': true};
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    JournalScreen.debugBuildCount = 0;
    SupplementsScreen.debugBuildCount = 0;
    BodyScreen.debugBuildCount = 0;
    ProfileScreen.debugBuildCount = 0;
  });

  group('Step 10 · 冷启动深链生命周期与 signedOut 防劫持（#93 P1 #1）', () {
    testWidgets('booting -> live 保留并执行冷启动深链；booting -> signedOut 与 signedOut 态彻底丢弃深链不劫持后续登录', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      // 场景 A：真实冷启动（autoBootstrap: true）处于 booting 期，随后鉴权通过切入 live。
      final sessionHoldA = Completer<void>();
      final apiLive = _RaceControlApi()..sessionHolder = sessionHoldA;
      final storeLive = MemoryKeyValueStore();
      await storeLive.write(StorageKeys.authToken, 'race-live-token');
      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final gwLive = _LifecycleWidgetGateway(initialDeepLink: WidgetDeepLinkTarget.body);
      final ctrlLive = BodyTraceController(
        secureStore: storeLive, prefs: prefs, apiClient: apiLive,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(),
      );
      final containerLive = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => ctrlLive),
        widgetBridgeGatewayProvider.overrideWithValue(gwLive),
        healthSyncGatewayProvider.overrideWithValue(_CountingHealthGateway(supported: false)),
        localNotificationGatewayProvider.overrideWithValue(_SilentNotificationGateway()),
      ]);
      addTearDown(containerLive.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(container: containerLive, child: const BodyTraceApp()));
      await tester.pump();
      expect(ctrlLive.state.mode, AppSessionMode.booting);
      expect(containerLive.read(widgetSyncControllerProvider).pendingDeepLink, WidgetDeepLinkTarget.body);

      sessionHoldA.complete();
      await tester.pumpAndSettle();
      expect(ctrlLive.state.mode, AppSessionMode.live);
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 2);
      expect(containerLive.read(widgetSyncControllerProvider).pendingDeepLink, isNull);

      // 场景 B：真实冷启动处于 booting 期缓存了 bodytrace://capture，但会话 401 落入 signedOut。
      final sessionHoldB = Completer<void>();
      final apiOut = _RaceControlApi()
        ..sessionHolder = sessionHoldB
        ..sessionUnauthorized = true;
      final storeOut = MemoryKeyValueStore();
      await storeOut.write(StorageKeys.authToken, 'expired-token');
      final gwOut = _LifecycleWidgetGateway(initialDeepLink: WidgetDeepLinkTarget.capture);
      final ctrlOut = BodyTraceController(
        secureStore: storeOut, prefs: prefs, apiClient: apiOut,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(),
      );
      final containerOut = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => ctrlOut),
        widgetBridgeGatewayProvider.overrideWithValue(gwOut),
        healthSyncGatewayProvider.overrideWithValue(_CountingHealthGateway(supported: false)),
        localNotificationGatewayProvider.overrideWithValue(_SilentNotificationGateway()),
      ]);
      addTearDown(containerOut.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        key: const ValueKey('app-out'),
        container: containerOut,
        child: const BodyTraceApp(),
      ));
      await tester.pump();
      expect(ctrlOut.state.mode, AppSessionMode.booting);
      expect(containerOut.read(widgetSyncControllerProvider).pendingDeepLink, WidgetDeepLinkTarget.capture);

      // 放行 401 鉴权结果进入 signedOut -> 必须立即擦除挂起深链，且在登录页继续忽略新深链。
      sessionHoldB.complete();
      await tester.pumpAndSettle();
      expect(ctrlOut.state.mode, AppSessionMode.signedOut);
      expect(containerOut.read(widgetSyncControllerProvider).pendingDeepLink, isNull);

      gwOut.emitDeepLink(WidgetDeepLinkTarget.supplements);
      await tester.pump();
      expect(containerOut.read(widgetSyncControllerProvider).pendingDeepLink, isNull);

      // 随后用户手动进入演示模式：停留在默认 Tab 0 且绝不误弹 QuickCaptureScreen。
      ctrlOut.enterDemoMode();
      await tester.pumpAndSettle();
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
      expect(find.byType(QuickCaptureScreen), findsNothing);
    });
  });

  group('Step 10 · 前台恢复 AppLifecycleState.resumed 静默刷新与防抖节流（#93 P1 #2）', () {
    testWidgets('从后台切回前台自动静默刷新步数且 10s 内防抖节流，其余 3 个根 Tab 0 重建', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      var nowUtc = DateTime.utc(2026, 12, 10, 4, 0, 0);
      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(), prefs: prefs,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      )..enterDemoMode();
      final today = controller.state.today;
      final healthGateway = _CountingHealthGateway(supported: true);
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 260, basalEnergyKcal: 540, steps: 5200,
      );

      final container = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => controller),
        healthSyncGatewayProvider.overrideWithValue(healthGateway),
        healthSyncClockProvider.overrideWithValue(() => nowUtc),
        widgetBridgeGatewayProvider.overrideWithValue(_LifecycleWidgetGateway()),
        localNotificationGatewayProvider.overrideWithValue(_SilentNotificationGateway()),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('身体'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('health-connect-btn')));
      await tester.pumpAndSettle();
      expect(find.text('🚶 5,200 步'), findsOneWidget);

      // 1. 模拟后台步行至 8,400 步后切回前台（resumed）：自动静默刷新且无关 Tab 0 重建。
      JournalScreen.debugBuildCount = 0;
      SupplementsScreen.debugBuildCount = 0;
      ProfileScreen.debugBuildCount = 0;
      BodyScreen.debugBuildCount = 0;
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 390, basalEnergyKcal: 600, steps: 8400,
      );
      final readsBeforeResume = healthGateway.dailyActivityReads;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('🚶 8,400 步'), findsOneWidget);
      expect(healthGateway.dailyActivityReads, greaterThan(readsBeforeResume));
      expect(JournalScreen.debugBuildCount, 0);
      expect(SupplementsScreen.debugBuildCount, 0);
      expect(ProfileScreen.debugBuildCount, 0);
      expect(BodyScreen.debugBuildCount, 0);

      // 2. 3 秒内再次切回前台（< 10s 节流窗口）：跳过重复 HealthKit 查询。
      nowUtc = nowUtc.add(const Duration(seconds: 3));
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 430, basalEnergyKcal: 620, steps: 9150,
      );
      final readsInThrottle = healthGateway.dailyActivityReads;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(healthGateway.dailyActivityReads, readsInThrottle);
      expect(find.text('🚶 8,400 步'), findsOneWidget);

      // 3. 超过 10s 节流窗口后切回前台：正常刷新最新 9,150 步。
      nowUtc = nowUtc.add(const Duration(seconds: 11));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('🚶 9,150 步'), findsOneWidget);
    });
  });

  group('Step 10 · 在线首载 0 kcal 竞态拦截、历史切日防闪烁与部分失败幂等重试（#93 P1 #3 & P2）', () {
    test('GET /api/v1/summary 在途时不提前推送 0 kcal 快照，且切往日加载中不闪现今日热量差', () async {
      final today = BizDate.today();
      final pastDate = BizDate.shift(today, -3);
      final todaySummaryHold = Completer<void>();
      final pastSummaryHold = Completer<void>();
      final api = _RaceControlApi()
        ..summaryHolders[today] = todaySummaryHold
        ..summaryHolders[pastDate] = pastSummaryHold;

      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final scopeId = healthSyncAccountScopeId(
        mode: AppSessionMode.live, baseUrl: 'https://www.aigcwe.com', userId: 'u-race-1',
      );
      await prefs.setString(HealthSyncScopedPrefs.connectedKey(scopeId), '1');

      final healthGateway = _CountingHealthGateway(supported: true);
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 350, basalEnergyKcal: 500, steps: 7600,
      );
      healthGateway.activityByDate[pastDate] = HealthDailyActivity(
        date: pastDate, activeEnergyKcal: 280, basalEnergyKcal: 1290, steps: 6800,
      );
      final widgetGateway = _LifecycleWidgetGateway();
      final store = MemoryKeyValueStore();
      await store.write(StorageKeys.authToken, 'race-live-token');

      final controller = BodyTraceController(
        secureStore: store, prefs: prefs, apiClient: api,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      );
      final container = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => controller),
        healthSyncGatewayProvider.overrideWithValue(healthGateway),
        widgetBridgeGatewayProvider.overrideWithValue(widgetGateway),
      ]);
      addTearDown(container.dispose);

      final subW = container.listen(widgetSyncControllerProvider.select((s) => s.scopeKey), (_, _) {});
      final subH = container.listen(healthSyncControllerProvider.select((s) => s.todayBalance), (_, _) {});
      addTearDown(() {
        subW.close();
        subH.close();
      });

      // 启动在线 bootstrap：summary 被挂起在途，而本地 HealthKit 立即返回今日消耗。
      final bootFuture = controller.bootstrap();
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      await container.read(widgetSyncControllerProvider.notifier).flushQueueForTest();

      // 核心断言 1：在 summary 返回前（busy == true），绝不抢先向小组件推送 consumedKcal: 0 的假快照！
      expect(controller.state.busy, isTrue);
      expect(widgetGateway.updatedSnapshots, isEmpty);

      // 放行今日 summary（1460 kcal）：首帧落盘快照直接携带真实 1460 kcal 摄入。
      todaySummaryHold.complete();
      await bootFuture;
      await container.pump();
      await container.read(widgetSyncControllerProvider.notifier).flushQueueForTest();
      expect(widgetGateway.updatedSnapshots, isNotEmpty);
      final firstSnap = Map<String, dynamic>.from(jsonDecode(widgetGateway.updatedSnapshots.first) as Map);
      expect(firstSnap['consumedKcal'], 1460);

      // 核心断言 2：切换到 3 天前历史日期且往日 summary 尚在加载中时，selectedDateBalance 必须置 null 防闪烁！
      final selectFuture = controller.selectDate(pastDate);
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(container.read(healthSyncControllerProvider).selectedDateBalance, isNull);

      pastSummaryHold.complete();
      await selectFuture;
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      final pastBal = container.read(healthSyncControllerProvider).selectedDateBalance;
      expect(pastBal, isNotNull);
      expect(pastBal!.date, pastDate);
      expect(pastBal.consumedKcal, 980);
      expect(pastBal.totalBurnedKcal, 1290 + 280);
    });

    testWidgets('批量导入第 2 条 503 失败时：第 1 条已幂等落库不重复发送，且关闭弹层后主卡零残留错误横幅', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final api = _RaceControlApi()..failOnMeasurementPostNumber = 2;
      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final healthGateway = _CountingHealthGateway(supported: true);
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(), prefs: prefs, apiClient: api,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      );
      final container = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => controller),
        healthSyncGatewayProvider.overrideWithValue(healthGateway),
        widgetBridgeGatewayProvider.overrideWithValue(_LifecycleWidgetGateway()),
        localNotificationGatewayProvider.overrideWithValue(_SilentNotificationGateway()),
      ]);
      addTearDown(container.dispose);

      await controller.signInWithPhoneOtp(phone: '+8613800138099', code: '123456');
      final today = controller.state.today;
      final s1 = HealthMeasurementSample(
        uuid: 'hk-part-1', kind: MeasurementKind.bodyFat, date: today, time: '09:00', value: 18.4,
      );
      final s2 = HealthMeasurementSample(
        uuid: 'hk-part-2', kind: MeasurementKind.weight, date: today, time: '08:00', value: 59.6,
      );
      healthGateway.samples = [s1, s2];
      final req1 = CalorieBalanceCalculator.buildImportRequestId(userId: 'u-race-1', sample: s1);
      final req2 = CalorieBalanceCalculator.buildImportRequestId(userId: 'u-race-1', sample: s2);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: BodyScreen(selectedKind: MeasurementKind.weight, onKindChanged: (_) {}),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('health-connect-btn')));
      await tester.pumpAndSettle();
      expect(find.text('发现 2 条 Apple 健康新指标 · 预览并导入 ›'), findsOneWidget);

      // 打开预览抽屉点击一键导入：第 1 条成功、第 2 条触发 503。
      await tester.tap(find.byKey(const ValueKey('health-import-banner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('health-import-confirm-btn')));
      await tester.pumpAndSettle();

      expect(api.capturedRequestIds, [req1, req2]);
      expect(find.text('服务繁忙，请稍后重试'), findsOneWidget);
      expect(container.read(healthSyncControllerProvider).pendingImportCandidates.map((c) => c.uuid), ['hk-part-2']);

      // 关闭预览抽屉：主卡仅剩 1 条待导入提示，且无残留错误横幅。
      Navigator.of(tester.element(find.byKey(const ValueKey('health-import-confirm-btn')))).pop();
      await tester.pumpAndSettle();
      expect(container.read(healthSyncControllerProvider).errorMessage, isNull);
      expect(find.text('服务繁忙，请稍后重试'), findsNothing);
      expect(find.text('发现 1 条 Apple 健康新指标 · 预览并导入 ›'), findsOneWidget);

      // 重新打开抽屉重试：仅发送剩余的第 2 条（携带相同 UUID v5 req2），第 1 条绝不重复提交。
      api.capturedRequestIds.clear();
      await tester.tap(find.byKey(const ValueKey('health-import-banner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('health-import-confirm-btn')));
      await tester.pumpAndSettle();

      expect(api.capturedRequestIds, [req2]);
      expect(container.read(healthSyncControllerProvider).pendingImportCandidates, isEmpty);
    });
  });
}
