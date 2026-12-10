/// Step 10 · Apple HealthKit 只读健康同步、每日热量差引擎、UUID v5 幂等导入、
/// WidgetKit 桌面/锁屏小组件脱敏快照与深链防叠栈及 Guideline 5.1.3 合规自动化回归测试。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/health/health_sync_provider.dart';
import 'package:bodytrace_flutter/core/legal/legal_documents.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_models.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_provider.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_service.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/core/widgets_bridge/widget_sync_provider.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/body/widgets/body_energy_balance_card.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控内存 HealthKit 只读网关桩，覆盖 iOS 支持态、Android 不支持态、动态刷新与近 30 天指标样本。
class _FakeHealthSyncGateway implements HealthSyncGateway {
  _FakeHealthSyncGateway({this.supported = true});
  bool supported;
  final Map<String, HealthDailyActivity> activityByDate = {};
  List<HealthMeasurementSample> samples = const [];

  @override
  Future<HealthAvailability> getAvailability() async => HealthAvailability(
    supported: supported, platform: supported ? 'ios' : 'android', reason: supported ? null : 'unavailable',
  );
  @override
  Future<bool> requestReadAuthorization() async => supported;
  @override
  Future<HealthDailyActivity> readDailyActivity(String date) async =>
      activityByDate[date] ?? HealthDailyActivity.empty(date);
  @override
  Future<List<HealthMeasurementSample>> readRecentMeasurements({int days = 30}) async =>
      List<HealthMeasurementSample>.unmodifiable(samples);
}

/// 可控内存 WidgetKit 桥接网关桩，记录全部快照写入、清场调用与深链事件。
class _FakeWidgetBridgeGateway implements WidgetBridgeGateway {
  final _deepLinks = StreamController<WidgetDeepLinkTarget>.broadcast();
  final List<String> updatedRawSnapshots = [];
  int clearCount = 0;

  @override
  Stream<WidgetDeepLinkTarget> get onDeepLink => _deepLinks.stream;
  @override
  Future<bool> updateSnapshot(String json) async {
    updatedRawSnapshots.add(json);
    return true;
  }
  @override
  Future<bool> clearSnapshot() async {
    clearCount++;
    return true;
  }
  @override
  Future<WidgetDeepLinkTarget?> consumeInitialDeepLink() async => null;
  void emitDeepLink(WidgetDeepLinkTarget target) => _deepLinks.add(target);
  @override
  void dispose() => unawaited(_deepLinks.close());
}

/// 静默本地通知网关桩，避免 Widget 测试访问原生通知通道。
class _NoopNotificationGateway implements LocalNotificationGateway {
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

/// 面向 Step 10 在线会话测试的轻量 API 客户端桩，捕获指标幂等 `requestId` 并支持历史日期与清场路由。
class _StubStep10Api extends BodyTraceApiClient {
  _StubStep10Api() : super(baseUrl: 'https://www.aigcwe.com');
  final List<String> capturedRequestIds = [];
  final List<Map<String, dynamic>> entries = [];
  Map<String, dynamic> goalsJson = {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55};
  String supplementDisplayName = '甘氨酸镁';
  int _nextId = 1;

  @override
  Future<Response<dynamic>> postWithResponse(String path, {Object? data, Map<String, dynamic>? queryParameters}) async =>
      Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        headers: Headers.fromMap({'set-auth-token': ['step10-secret-bearer-token']}),
        data: path == '/api/auth/phone-number/verify'
            ? {
                'token': 'step10-secret-bearer-token',
                'user': {
                  'id': 'user-step10-uid', 'name': '林小禾',
                  'email': 'private_owner@aigcwe.com', 'phoneNumber': '+8613800138010', 'phoneNumberVerified': true,
                },
              }
            : {'ok': true},
      );

  @override
  Future<dynamic> post(String path, {Object? data, Map<String, dynamic>? queryParameters}) async {
    if (path == '/api/v1/measurements') {
      final body = Map<String, dynamic>.from(data as Map);
      capturedRequestIds.add((body['requestId'] ?? '').toString());
      final entry = <String, dynamic>{
        'id': 'm-${_nextId++}', 'version': 1, 'createdAt': '2026-12-10T06:00:00Z',
        ...Map<String, dynamic>.from(body['measurement'] as Map),
      };
      entries.insert(0, entry);
      return {'entry': entry};
    }
    return {'ok': true};
  }

  @override
  Future<dynamic> put(String path, {Object? data, Map<String, dynamic>? queryParameters}) async {
    if (path == '/api/v1/goals' && data is Map) return {'goals': goalsJson = Map<String, dynamic>.from(data)};
    return {'ok': true};
  }

  @override
  Future<dynamic> delete(String path, {Object? data, Map<String, dynamic>? queryParameters}) async {
    if (path == '/api/v1/records') {
      entries.clear();
      return {'ok': true, 'cleared': {'mealEntries': 2, 'measurements': 2, 'mealPhotos': 0, 'supplementIntakes': 1, 'workoutLogs': 0}};
    }
    if (path == '/api/v1/account') {
      return {'ok': true, 'graceDays': 7, 'deletionRequestedAt': '2026-12-10T06:30:00Z', 'effectiveAt': '2026-12-17T06:30:00Z'};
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
    if (path == '/api/v1/summary') {
      return {
        'date': date, 'goals': goalsJson, 'byMeal': <dynamic>[],
        'totals': {'calories': date == today ? 1320 : 410, 'protein': 98, 'carbs': 142, 'fat': 38},
      };
    }
    if (path == '/api/v1/measurements') {
      Map<String, dynamic>? latestOf(String k) => entries.where((e) => e['kind'] == k).firstOrNull;
      return {
        'range': (queryParameters?['range'] as String?) ?? '30', 'today': today, 'targetWeightKg': 56.0,
        'entries': List<Map<String, dynamic>>.of(entries),
        'latest': {'weight': latestOf('weight'), 'bodyFat': latestOf('bodyFat'), 'bloodPressure': latestOf('bloodPressure')},
      };
    }
    if (path == '/api/v1/supplements') {
      return {
        'date': date, 'today': today, 'intakes': <dynamic>[], 'windowIntakes': <dynamic>[], 'recentDays': <dynamic>[],
        'supplements': [
          {
            'id': 'supp-mg', 'name': supplementDisplayName, 'defaultQuantity': 2, 'unit': '粒',
            'mode': 'scheduled', 'status': 'active', 'schedule': [{'slot': 'bedtime', 'quantity': 2}],
          },
        ],
      };
    }
    if (path == '/api/v1/goals') return {'goals': goalsJson};
    if (path == '/api/v1/profile') return {'profile': {'gender': 'female', 'heightCm': 165.0, 'weightKg': 60.0, 'targetWeightKg': 56.0}};
    if (path == '/api/v1/meals/recent') return {'meals': <dynamic>[]};
    if (path.startsWith('/api/v1/foods')) return {'foods': <dynamic>[], 'items': <dynamic>[]};
    return {'ok': true};
  }
}

/// 将四大根保活 Tab 的调试构建计数器统一归零。
void _resetTabBuildCounts() {
  JournalScreen.debugBuildCount = 0;
  SupplementsScreen.debugBuildCount = 0;
  BodyScreen.debugBuildCount = 0;
  ProfileScreen.debugBuildCount = 0;
}

/// 构建演示模式测试控制器。
BodyTraceController _makeDemoController([AppPreferences? prefs]) => BodyTraceController(
  secureStore: MemoryKeyValueStore(),
  stickerCache: StickerCacheStore.memory(),
  snapshotCache: LocalSnapshotCache.memory(),
  prefs: prefs ?? AppPreferences(null),
  autoBootstrap: false,
)..enterDemoMode();

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _resetTabBuildCounts();
  });

  group('Step 10 · 每日热量差计算引擎（今日防假盈余与历史日实测优先）', () {
    const profile = UserProfile(gender: 'female', heightCm: 165, weightKg: 60, targetWeightKg: 56);

    test('今日取 max(estimatedBmr, hkBasal) + hkActive 并覆盖缺口/平衡/盈余三档，往日优先实测', () {
      // 女性 165cm / 60kg / 默认 28 岁 Mifflin-St Jeor 估算全天 BMR = 1330 kcal。
      expect(CalorieBalanceCalculator.estimateFullDayBmr(profile), 1330);

      // 1. 今日午间 hkBasal 偏低（480 kcal）时采用全天估算 1330，消除午间假性热量盈余 -> 缺口 (< -50)。
      final deficit = CalorieBalanceCalculator.calculate(
        date: '2026-12-10', today: '2026-12-10', consumedKcal: 1150, profile: profile,
        activity: const HealthDailyActivity(date: '2026-12-10', activeEnergyKcal: 320, basalEnergyKcal: 480, steps: 5600),
      );
      expect(deficit.basalKcal, 1330);
      expect(deficit.usesEstimatedBmr, isTrue);
      expect(deficit.calorieBalanceKcal, -500);
      expect(deficit.tone, CalorieBalanceTone.deficit);

      // 2. 无 Apple Watch（hkBasal == 0）时同样取估算 1330，准确判定平衡 (-50..50) 与盈余 (> 50)。
      const noWatchAct = HealthDailyActivity(date: '2026-12-10', activeEnergyKcal: 210, basalEnergyKcal: 0, steps: 6200);
      final balanced = CalorieBalanceCalculator.calculate(
        date: '2026-12-10', today: '2026-12-10', consumedKcal: 1510, activity: noWatchAct, profile: profile,
      );
      expect(balanced.calorieBalanceKcal, -30);
      expect(balanced.tone, CalorieBalanceTone.balanced);

      final surplus = CalorieBalanceCalculator.calculate(
        date: '2026-12-10', today: '2026-12-10', consumedKcal: 1890, activity: noWatchAct, profile: profile,
      );
      expect(surplus.calorieBalanceKcal, 350);
      expect(surplus.tone, CalorieBalanceTone.surplus);

      // 3. 历史完成日（date < today）当 hkBasal > 0 时优先使用实测 hkBasal + hkActive。
      final pastMeasured = CalorieBalanceCalculator.calculate(
        date: '2026-12-08', today: '2026-12-10', consumedKcal: 1400, profile: profile,
        activity: const HealthDailyActivity(date: '2026-12-08', activeEnergyKcal: 290, basalEnergyKcal: 1260, steps: 7100),
      );
      expect(pastMeasured.basalKcal, 1260);
      expect(pastMeasured.usesEstimatedBmr, isFalse);
      expect(pastMeasured.totalBurnedKcal, 1550);
    });
  });

  group('Step 10 · UUID v5 确定性幂等指标去重与批量导入', () {
    test('UUID v5 跨运行稳定、0.182->18.2% 归一化、上海晨夜血压配对、过滤已存在记录并导入', () async {
      final api = _StubStep10Api();
      final healthGateway = _FakeHealthSyncGateway(supported: true);
      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(), prefs: prefs, apiClient: api,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(), autoBootstrap: false,
      );
      final container = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => controller),
        healthSyncGatewayProvider.overrideWithValue(healthGateway),
      ]);
      addTearDown(container.dispose);

      await controller.signInWithPhoneOtp(phone: '+8613800138010', code: '123456');
      final today = controller.state.today;
      final yesterday = BizDate.shift(today, -1);

      // 预先写入今日 60.0kg 体重，验证同日 60.03kg 近似样本自动去重过滤。
      await controller.recordMeasurement(MeasurementWritePayload.weight(date: today, kg: 60.0));
      api.capturedRequestIds.clear();

      final rawFat = HealthMeasurementSample.tryFromMap({
        'uuid': 'hk-fat-001', 'kind': 'bodyFat', 'date': today, 'time': '08:10', 'value': 0.182,
      })!;
      final morningBp = HealthMeasurementSample.tryFromMap({
        'uuid': 'hk-bp-am', 'kind': 'bloodPressure', 'date': yesterday, 'time': '07:35', 'systolic': 116, 'diastolic': 74,
      })!;
      final eveningBp = HealthMeasurementSample.tryFromMap({
        'uuid': 'hk-bp-pm', 'kind': 'bloodPressure', 'date': yesterday, 'time': '12:00', 'systolic': 122, 'diastolic': 79,
      })!;
      expect(rawFat.value, 18.2);
      expect(morningBp.period, BpPeriod.morning);
      expect(eveningBp.period, BpPeriod.evening);

      // 校验确定性 UUID v5 格式、重复计算稳定性与跨用户隔离。
      final fatReqId = CalorieBalanceCalculator.buildImportRequestId(userId: 'user-step10-uid', sample: rawFat);
      expect(CalorieBalanceCalculator.buildImportRequestId(userId: 'user-step10-uid', sample: rawFat), fatReqId);
      expect(fatReqId, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(CalorieBalanceCalculator.buildImportRequestId(userId: 'other', sample: rawFat), isNot(fatReqId));

      healthGateway.samples = [
        HealthMeasurementSample(uuid: 'hk-dup-weight', kind: MeasurementKind.weight, date: today, value: 60.03),
        rawFat, morningBp, eveningBp,
      ];

      final healthCtrl = container.read(healthSyncControllerProvider.notifier);
      expect(await healthCtrl.connect(), isTrue);
      final candidates = container.read(healthSyncControllerProvider).pendingImportCandidates;
      expect(candidates.map((c) => c.uuid), containsAll(['hk-fat-001', 'hk-bp-am', 'hk-bp-pm']));
      expect(candidates.any((c) => c.uuid == 'hk-dup-weight'), isFalse);

      // 选择导入体脂与夜间血压，验证携带确定性 UUID v5 落库并从待导入列表移除。
      final chosen = candidates.where((c) => c.uuid != 'hk-bp-am').toList();
      expect(await healthCtrl.importCandidates(chosen), 2);
      expect(api.capturedRequestIds, contains(fatReqId));
      expect(controller.state.measurements?.latestBodyFat?.numericValue, 18.2);
      expect(container.read(healthSyncControllerProvider).pendingImportCandidates.map((c) => c.uuid), ['hk-bp-am']);
    });
  });

  group('Step 10 · BodyScreen 热量差 UI、不支持平台折叠与 4-Tab 重建隔离', () {
    testWidgets('Android 不支持网关下 BodyEnergyBalanceCard 干净折叠，零报错', (tester) async {
      final controller = _makeDemoController();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
          healthSyncGatewayProvider.overrideWithValue(_FakeHealthSyncGateway(supported: false)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: BodyScreen(selectedKind: MeasurementKind.weight, onKindChanged: (_) {}),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(BodyEnergyBalanceCard), findsOneWidget);
      expect(find.byKey(const ValueKey('health-onboarding-card')), findsNothing);
      expect(find.byKey(const ValueKey('health-balance-card')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('iOS 支持网关连接展示热量差/步数/运动芯片与导入预览抽屉，刷新健康态其余 3 Tab 0 重建', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final controller = _makeDemoController(prefs);
      final today = controller.state.today;
      final healthGateway = _FakeHealthSyncGateway(supported: true);
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 340, basalEnergyKcal: 620, steps: 7840,
        workouts: const [
          HealthWorkoutItem(uuid: 'wk-1', activityType: 'strength', label: '力量训练', durationMinutes: 52, energyKcal: 245),
        ],
      );
      healthGateway.samples = [
        HealthMeasurementSample(
          uuid: 'hk-new-bp', kind: MeasurementKind.bloodPressure, date: today, time: '08:20',
          systolic: 115, diastolic: 73, period: BpPeriod.morning,
        ),
      ];

      final container = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => controller),
        healthSyncGatewayProvider.overrideWithValue(healthGateway),
        widgetBridgeGatewayProvider.overrideWithValue(_FakeWidgetBridgeGateway()),
        localNotificationGatewayProvider.overrideWithValue(_NoopNotificationGateway()),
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

      expect(find.byKey(const ValueKey('health-balance-card')), findsOneWidget);
      expect(find.text('🚶 7,840 步'), findsOneWidget);
      expect(find.text('力量训练 52 分钟 · 245 kcal'), findsOneWidget);
      expect(find.byKey(const ValueKey('health-import-banner')), findsOneWidget);

      // 刷新 HealthKit 步数与消耗：JournalScreen、SupplementsScreen、ProfileScreen（及父 BodyScreen）0 重建。
      _resetTabBuildCounts();
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 490, basalEnergyKcal: 680, steps: 9620,
      );
      await tester.tap(find.byKey(const ValueKey('health-refresh-btn')));
      await tester.pumpAndSettle();

      expect(find.text('🚶 9,620 步'), findsOneWidget);
      expect(JournalScreen.debugBuildCount, 0);
      expect(SupplementsScreen.debugBuildCount, 0);
      expect(ProfileScreen.debugBuildCount, 0);
      expect(BodyScreen.debugBuildCount, 0);

      // 打开 BodyTraceSheetFrame 预览抽屉并一键导入新血压记录。
      await tester.tap(find.byKey(const ValueKey('health-import-banner')));
      await tester.pumpAndSettle();
      expect(find.byType(BodyTraceSheetFrame), findsOneWidget);
      expect(find.text('115/73 mmHg · 晨间'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('health-import-confirm-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('health-import-banner')), findsNothing);
      expect(controller.state.measurements?.entries.any((e) => e.systolic == 115 && e.diastolic == 73), isTrue);
    });
  });

  group('Step 10 · WidgetKit 快照契约、脱敏、历史日期保护、清场擦除与深链路由', () {
    test('JSON 与 SwiftUI 24 键 1:1 对齐、含热量差、历史日期保护、零凭证泄漏且三类清场即刻擦除', () async {
      final api = _StubStep10Api()
        ..supplementDisplayName = '甘氨酸镁 leak@aigcwe.com sk-secretkey998877 13800138010';
      final secureStore = MemoryKeyValueStore();
      await secureStore.write(StorageKeys.deepSeekApiKey, 'sk-byok-private-key');
      final prefs = AppPreferences(await SharedPreferences.getInstance());
      final healthGateway = _FakeHealthSyncGateway(supported: true);
      final widgetGateway = _FakeWidgetBridgeGateway();

      final controller = BodyTraceController(
        secureStore: secureStore, prefs: prefs, apiClient: api,
        stickerCache: StickerCacheStore.memory(), snapshotCache: LocalSnapshotCache.memory(), autoBootstrap: false,
      );
      final container = ProviderContainer(overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        bodyTraceControllerProvider.overrideWith((_) => controller),
        healthSyncGatewayProvider.overrideWithValue(healthGateway),
        widgetBridgeGatewayProvider.overrideWithValue(widgetGateway),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(widgetSyncControllerProvider.select((s) => s.scopeKey), (_, _) {});
      addTearDown(sub.close);

      await controller.signInWithPhoneOtp(phone: '+8613800138010', code: '123456');
      final today = controller.state.today;
      healthGateway.activityByDate[today] = HealthDailyActivity(
        date: today, activeEnergyKcal: 360, basalEnergyKcal: 500, steps: 8200,
      );
      await container.read(healthSyncControllerProvider.notifier).connect();
      await container.pump();
      final widgetCtrl = container.read(widgetSyncControllerProvider.notifier);
      await widgetCtrl.flushQueueForTest();

      final decoded = Map<String, dynamic>.from(jsonDecode(widgetGateway.updatedRawSnapshots.last) as Map);

      // 1. 解析 SwiftUI BodyTraceWidgetSnapshot.CodingKeys 源码，断言 24 个字段名 1:1 对齐。
      final swiftSource = File('ios/BodyTraceWidgetExtension/BodyTraceWidgetModels.swift').readAsStringSync();
      final block = RegExp(r'enum CodingKeys:\s*String,\s*CodingKey\s*\{([^}]*)\}').firstMatch(swiftSource)!.group(1)!;
      final swiftKeys = RegExp(r'case\s+(\w+)').allMatches(block).map((m) => m.group(1)!).toSet();
      expect(swiftKeys.length, 24);
      expect(decoded.keys.toSet(), equals(swiftKeys));
      expect(decoded['consumedKcal'], 1320);
      expect(decoded['hasCalorieBalance'], isTrue);
      expect(decoded['calorieBalanceKcal'], 1320 - (1330 + 360));

      // 2. 浏览 5 天前历史日期（410 kcal）并修改目标：小组件保持今日 1320 kcal 不被覆盖。
      await controller.selectDate(BizDate.shift(today, -5));
      await controller.saveGoals(controller.state.goals.copyWith(calories: 2050));
      await container.pump();
      await widgetCtrl.flushQueueForTest();
      final afterBrowse = WidgetSnapshotPayload.fromRawJson(widgetGateway.updatedRawSnapshots.last);
      expect(afterBrowse.bizDate, today);
      expect(afterBrowse.consumedKcal, 1320);
      expect(afterBrowse.goalKcal, 2050);

      // 3. 断言全部小组件快照 JSON 绝不包含 Token、BYOK Key、用户 ID、邮箱或手机号。
      for (final snap in widgetGateway.updatedRawSnapshots) {
        for (final secret in [
          'step10-secret-bearer-token', 'sk-byok-private-key', 'sk-secretkey998877',
          'user-step10-uid', 'private_owner@aigcwe.com', 'leak@aigcwe.com', '13800138010',
        ]) {
          expect(snap, isNot(contains(secret)));
        }
      }

      // 4. 清空记录、退出登录、申请注销三类动作均立即触发 clearSnapshot()。
      final c0 = widgetGateway.clearCount;
      await controller.clearAllRecords();
      await container.pump();
      await widgetCtrl.flushQueueForTest();
      expect(widgetGateway.clearCount, greaterThan(c0));

      final c1 = widgetGateway.clearCount;
      await controller.signOut();
      await container.pump();
      await widgetCtrl.flushQueueForTest();
      expect(widgetGateway.clearCount, greaterThan(c1));

      await controller.signInWithPhoneOtp(phone: '+8613800138010', code: '123456');
      await container.pump();
      await widgetCtrl.flushQueueForTest();
      final c2 = widgetGateway.clearCount;
      await controller.requestAccountDeletion();
      await container.pump();
      await widgetCtrl.flushQueueForTest();
      expect(widgetGateway.clearCount, greaterThan(c2));
    });

    testWidgets('AppShell 响应四类 bodytrace:// 深链切换 Tab 并防止 capture 重复叠栈', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final widgetGateway = _FakeWidgetBridgeGateway();
      final controller = _makeDemoController();
      final container = ProviderContainer(overrides: [
        bodyTraceControllerProvider.overrideWith((_) => controller),
        widgetBridgeGatewayProvider.overrideWithValue(widgetGateway),
        healthSyncGatewayProvider.overrideWithValue(_FakeHealthSyncGateway(supported: false)),
        localNotificationGatewayProvider.overrideWithValue(_NoopNotificationGateway()),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
      ));
      await tester.pumpAndSettle();

      int activeTab() => tester.widget<IndexedStack>(find.byType(IndexedStack)).index!;
      widgetGateway.emitDeepLink(WidgetDeepLinkTarget.tryParse('bodytrace://supplements')!);
      await tester.pumpAndSettle();
      expect(activeTab(), 1);

      widgetGateway.emitDeepLink(WidgetDeepLinkTarget.tryParse('bodytrace://body')!);
      await tester.pumpAndSettle();
      expect(activeTab(), 2);

      widgetGateway.emitDeepLink(WidgetDeepLinkTarget.tryParse('bodytrace://journal')!);
      await tester.pumpAndSettle();
      expect(activeTab(), 0);

      // 连续发送两次 bodytrace://capture，仅打开单个 QuickCaptureScreen 绝不叠栈。
      widgetGateway.emitDeepLink(WidgetDeepLinkTarget.tryParse('bodytrace://capture')!);
      await tester.pump();
      widgetGateway.emitDeepLink(WidgetDeepLinkTarget.tryParse('bodytrace://capture')!);
      await tester.pumpAndSettle();
      expect(find.byType(QuickCaptureScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(QuickCaptureScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(QuickCaptureScreen), findsNothing);
    });
  });

  group('Step 10 · Apple Guideline 5.1.3 隐私合规条款断言', () {
    test('内置离线隐私政策显式披露 HealthKit 只读用途与绝不用于广告及第三方共享承诺', () {
      final privacy = LegalDocuments.fallback(LegalDocType.privacy);
      final fullText = privacy.sections.map((s) => '${s.heading}\n${s.paragraphs.join('\n')}').join('\n');
      expect(fullText, contains('HealthKit'));
      expect(
        fullText,
        contains('通过 Apple HealthKit 读取的所有健康与运动数据绝不用于广告宣传、精准营销或数据挖掘，绝不发送给第三方 AI 模型，也绝不出售或共享给任何第三方广告商及数据经纪商'),
      );
    });
  });
}
