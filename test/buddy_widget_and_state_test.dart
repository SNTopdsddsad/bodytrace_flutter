/// 1 对 1 饭搭子与共享小组件状态控制器、隐私脱敏、生命周期清场与 390×844 页面交互回归测试。
library;

import 'dart:async';
import 'dart:convert';

import 'package:bodytrace_flutter/core/buddy/buddy_provider.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets_bridge/widget_bridge_gateway.dart';
import 'package:bodytrace_flutter/features/buddy/buddy_space_screen.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 内存桩：记录所有原生小组件快照同步、缩略图参数与清场调用。
class _FakeBuddyNativeBridge implements BuddyNativeBridgeGateway {
  final _tokenController = StreamController<BuddyPushTokenEvent>.broadcast();
  final _remoteSyncController = StreamController<void>.broadcast();

  final List<Map<String, Object?>> syncCalls = <Map<String, Object?>>[];
  int clearCalls = 0;
  int permissionRequests = 0;

  @override
  Stream<BuddyPushTokenEvent> get onPushToken => _tokenController.stream;

  @override
  Stream<void> get onRemoteBuddySync => _remoteSyncController.stream;

  @override
  Future<BuddyPushTokenEvent?> registerForRemoteNotifications() async => null;

  @override
  Future<bool> requestNotificationPermission() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<bool> syncBuddyWidget({
    required String snapshotJson,
    String? buddyThumbUrl,
    String? buddyThumbKey,
    String? meThumbUrl,
    String? meThumbKey,
    String? baseUrl,
    String? widgetToken,
  }) async {
    syncCalls.add(<String, Object?>{
      'json': snapshotJson,
      'buddyThumbUrl': buddyThumbUrl,
      'buddyThumbKey': buddyThumbKey,
      'meThumbUrl': meThumbUrl,
      'meThumbKey': meThumbKey,
      'baseUrl': baseUrl,
      'widgetToken': widgetToken,
    });
    return true;
  }

  void emitPushToken(BuddyPushTokenEvent event) {
    _tokenController.add(event);
  }

  @override
  Future<bool> clearBuddyWidget() async {
    clearCalls++;
    return true;
  }

  @override
  void dispose() {
    unawaited(_tokenController.close());
    unawaited(_remoteSyncController.close());
  }
}

/// 并发竞态与已读同步测试用的仓储内存桩。
class _RaceTestBuddyRepository extends BuddyRepository {
  _RaceTestBuddyRepository({
    required this.onRegister,
    required this.unreadDashboard,
  }) : super(BodyTraceApiClient(baseUrl: 'https://api.example.com'));

  final Future<DevicePushRegistration> Function(String? apnsToken) onRegister;
  final BuddyTodayDashboard unreadDashboard;

  @override
  Future<DevicePushRegistration> registerDevicePushToken({
    required String deviceId,
    required String platform,
    String? apnsToken,
    String apnsEnvironment = 'production',
  }) => onRegister(apnsToken);

  @override
  Future<BuddyTodayDashboard> fetchToday() async => unreadDashboard;

  @override
  Future<void> markNudgesRead() async {}
}

void main() {
  test('脱敏小组件快照严格执行隐私开关，且深链解析支持 buddy 与 6 位邀请码提取', () {
    expect(
      WidgetDeepLinkTarget.tryParse('bodytrace://buddy'),
      WidgetDeepLinkTarget.buddy,
    );
    expect(
      WidgetDeepLinkTarget.tryParse('bodytrace://buddy/join?code=482916'),
      WidgetDeepLinkTarget.buddy,
    );
    expect(
      WidgetDeepLinkTarget.tryExtractBuddyInviteCode(
        'bodytrace://buddy/join?code=482916',
      ),
      '482916',
    );
    expect(
      WidgetDeepLinkTarget.tryExtractBuddyInviteCode(
        'bodytrace://buddy/join?code=abc123',
      ),
      isNull,
    );

    final hiddenPerson = BuddyPersonSummary(
      displayName: '林小满',
      bizDate: '2026-12-10',
      mealSlots: const BuddyMealSlots(breakfast: true, lunch: true),
      mealsCount: 2,
      caloriesShared: false,
      photosShared: false,
      consumedKcal: 900,
      goalKcal: 1800,
      remainingKcal: 900,
      latestMeal: const BuddyLatestMeal(
        mealType: MealType.lunch,
        label: '午餐',
        foodName: '鸡胸肉沙拉',
        calories: 380,
        timeHHmm: '12:15',
        thumbUrl: 'https://cos.invalid/secret_thumb.webp',
        thumbKey: 'bodytrace/meal-photos/secret.webp',
      ),
    );
    final widgetJson = hiddenPerson.toWidgetJson();
    expect(widgetJson['consumedKcal'], isNull);
    expect(widgetJson['goalKcal'], isNull);
    expect(widgetJson['latestMealKcal'], isNull);
    expect(widgetJson['latestThumbKey'], isNull);
    expect(widgetJson.containsKey('latestThumbUrl'), isFalse);
    expect(widgetJson['mealsCount'], 2);
  });

  test('BuddyController 响应登出立即清场，并在演示模式下支持发送提醒冷却与解绑', () async {
    final bridge = _FakeBuddyNativeBridge();
    final container = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        buddyNativeBridgeProvider.overrideWithValue(bridge),
        bodyTraceControllerProvider.overrideWith(
          (ref) => BodyTraceController(
            secureStore: ref.watch(secureStoreProvider),
            autoBootstrap: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    // 切入演示模式，触发搭子看板初始化并同步桌面快照
    container.read(bodyTraceControllerProvider.notifier).enterDemoMode();
    final buddyNotifier = container.read(buddyControllerProvider.notifier);
    await buddyNotifier.flushWidgetIoForTest();

    expect(container.read(buddyControllerProvider).isBound, isTrue);
    expect(bridge.syncCalls, isNotEmpty);

    // 发送温和提醒 -> 进入 15 分钟冷却，重复发送被拒绝
    final nudgeRes = await buddyNotifier.sendNudge(
      BuddyNudgePresetKey.remindMeal,
    );
    expect(nudgeRes.cooldownSeconds, 900);
    expect(
      () => buddyNotifier.sendNudge(BuddyNudgePresetKey.cheer),
      throwsFormatException,
    );

    // 退出登录 -> 立即触发 clearBuddyWidget 并清空内存态
    final clearsBefore = bridge.clearCalls;
    await container.read(bodyTraceControllerProvider.notifier).signOut();
    await buddyNotifier.flushWidgetIoForTest();
    expect(bridge.clearCalls, greaterThan(clearsBefore));
    expect(container.read(buddyControllerProvider).dashboard, isNull);
  });

  test('markNudgesRead 清除桌面未读纸条，且并发设备令牌注册乱序返回不覆盖新 widgetToken', () async {
    final firstCompleter = Completer<DevicePushRegistration>();
    final secondCompleter = Completer<DevicePushRegistration>();
    var registerCalls = 0;

    final fakeRepo = _RaceTestBuddyRepository(
      onRegister: (apnsToken) {
        registerCalls++;
        return registerCalls == 1
            ? firstCompleter.future
            : secondCompleter.future;
      },
      unreadDashboard: BuddyTodayDashboard(
        isBound: true,
        bizDate: '2026-12-10',
        linkId: 'link-1',
        streakDays: 3,
        myPreferences: const BuddyPreferences(),
        buddy: const BuddyPersonSummary(
          displayName: '林小满',
          bizDate: '2026-12-10',
          mealSlots: BuddyMealSlots(breakfast: true),
          mealsCount: 1,
          caloriesShared: true,
          photosShared: true,
          latestMeal: BuddyLatestMeal(
            mealType: MealType.breakfast,
            label: '早餐',
            foodName: '生煎包',
            timeHHmm: '08:15',
            thumbUrl: 'https://cos.example/a.jpg',
            thumbKey: 'bodytrace/a.jpg',
          ),
        ),
        me: const BuddyPersonSummary(
          displayName: '我',
          bizDate: '2026-12-10',
          mealSlots: BuddyMealSlots(),
          mealsCount: 0,
          caloriesShared: true,
          photosShared: true,
        ),
        latestReceivedNudge: const BuddyNudgeItem(
          id: 'n-unread',
          presetKey: BuddyNudgePresetKey.remindMeal,
          message: '记得按时吃饭呀 🥗',
          senderName: '林小满',
          isFromMe: false,
          createdAt: '2026-12-10T04:00:00.000Z',
        ),
        unreadNudgeCount: 1,
      ),
    );
    final bridge = _FakeBuddyNativeBridge();
    final controller = BuddyController(
      repo: fakeRepo,
      nativeBridge: bridge,
      secureStore: MemoryKeyValueStore(),
      nowUtc: () => DateTime.utc(2026, 12, 10, 5, 0),
      readJournalTuple: () => ('2026-12-10', null, DailyGoals.defaults, 0),
    );
    addTearDown(controller.dispose);

    controller.bootstrap(
      const SessionLifecycleSnapshot(
        mode: AppSessionMode.live,
        isAuthenticated: true,
        baseUrl: 'https://api.example.com',
        userId: 'u-1',
        sessionEpoch: 1,
        dataClearEpoch: 0,
      ),
    );
    // 等第一次（无 apnsToken）注册发出后，再触发系统异步回调的新 APNs 令牌
    await Future<void>.delayed(Duration.zero);
    expect(registerCalls, 1);
    bridge.emitPushToken(
      const BuddyPushTokenEvent(
        token: 'aabbccddeeff00112233445566778899',
        environment: 'sandbox',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    // 串行排队：第一次未结束前绝不并发发出第二次，彻底杜绝服务端乱序覆盖 apnsEnvironment
    expect(registerCalls, 1);

    // 第一次返回后自动串行发出第二次，且最新令牌胜出
    firstCompleter.complete(
      const DevicePushRegistration(
        deviceId: 'dev-1',
        widgetToken: 'STALE_TOKEN_V1',
        apnsConfigured: true,
        hasApnsToken: false,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(registerCalls, 2);
    secondCompleter.complete(
      const DevicePushRegistration(
        deviceId: 'dev-1',
        widgetToken: 'NEW_TOKEN_V2',
        apnsConfigured: true,
        hasApnsToken: true,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await controller.flushWidgetIoForTest();

    expect(controller.state.apnsRegistered, isTrue);
    expect(bridge.syncCalls, isNotEmpty);
    expect(bridge.syncCalls.last['widgetToken'], 'NEW_TOKEN_V2');
    expect(bridge.syncCalls.last['buddyThumbKey'], 'bodytrace/a.jpg');
    final beforeRead =
        jsonDecode(bridge.syncCalls.last['json'] as String)
            as Map<String, dynamic>;
    expect(beforeRead['incomingNudge'], isNotNull);

    // 标记已读后，小组件快照的 incomingNudge 必须立即归 null
    await controller.markNudgesRead();
    await controller.flushWidgetIoForTest();
    final afterRead =
        jsonDecode(bridge.syncCalls.last['json'] as String)
            as Map<String, dynamic>;
    expect(afterRead['incomingNudge'], isNull);
    expect(controller.state.dashboard?.latestReceivedNudge?.isUnread, isFalse);
  });

  testWidgets('390×844 饭搭子空间：双栏展示、提醒打卡、解绑回口令页、重绑与 4-Tab 零重建', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bridge = _FakeBuddyNativeBridge();
    final container = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        buddyNativeBridgeProvider.overrideWithValue(bridge),
        bodyTraceControllerProvider.overrideWith(
          (ref) => BodyTraceController(
            secureStore: ref.watch(secureStoreProvider),
            autoBootstrap: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(bodyTraceControllerProvider.notifier).enterDemoMode();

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

    // 验证首页顶栏「饭搭子」轻胶囊不触发 4-Tab 重建：变更搭子状态后四个根 Tab 零重建
    final jBefore = JournalScreen.debugBuildCount;
    final sBefore = SupplementsScreen.debugBuildCount;
    final bBefore = BodyScreen.debugBuildCount;
    final pBefore = ProfileScreen.debugBuildCount;

    await container
        .read(buddyControllerProvider.notifier)
        .updatePreferences(sharePhotos: false);
    await tester.pump();

    expect(JournalScreen.debugBuildCount, jBefore);
    expect(SupplementsScreen.debugBuildCount, sBefore);
    expect(BodyScreen.debugBuildCount, bBefore);
    expect(ProfileScreen.debugBuildCount, pBefore);

    // 点击首页顶栏搭子轻胶囊进入饭搭子空间
    await tester.tap(find.byKey(const ValueKey('journal-buddy-entry-pill')));
    await tester.pumpAndSettle();

    expect(find.text('今日双人食光'), findsOneWidget);
    expect(find.text('林小满 的今日餐单'), findsOneWidget);

    // 点「夸一夸」触发温和提醒与防打扰冷却
    await tester.tap(find.byKey(const ValueKey('buddy-nudge-cheer')));
    await tester.pumpAndSettle();
    expect(find.textContaining('防打扰冷却'), findsOneWidget);

    // 滑到底部解除绑定 -> 弹出手账风确认抽屉 -> 切回 6 位口令绑定页
    await tester.ensureVisible(find.byKey(const ValueKey('buddy-unbind-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('buddy-unbind-btn')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('buddy-confirm-unbind-sheet-btn')),
    );
    await tester.pumpAndSettle();

    expect(find.text('把两个人的餐桌放上桌面'), findsOneWidget);
    expect(find.byKey(const ValueKey('buddy-bind-code-input')), findsOneWidget);

    // 输入 6 位数字口令重新绑定成功
    await tester.enterText(
      find.byKey(const ValueKey('buddy-bind-code-input')),
      '482916',
    );
    await tester.tap(find.byKey(const ValueKey('buddy-confirm-bind-btn')));
    await tester.pumpAndSettle();

    expect(find.text('今日双人食光'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深链传入 6 位邀请码时 BuddySpaceScreen 自动预填绑定输入框', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bridge = _FakeBuddyNativeBridge();
    final container = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        buddyNativeBridgeProvider.overrideWithValue(bridge),
        bodyTraceControllerProvider.overrideWith(
          (ref) => BodyTraceController(
            secureStore: ref.watch(secureStoreProvider),
            autoBootstrap: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(bodyTraceControllerProvider.notifier).enterDemoMode();
    await container.read(buddyControllerProvider.notifier).unbind();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const BuddySpaceScreen(initialInviteCode: '654321'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('buddy-bind-code-input')),
    );
    expect(field.controller?.text, '654321');
    expect(tester.takeException(), isNull);
  });

  testWidgets('360×800 窄屏 1.3x 大字号下首页搭子胶囊与饭搭子空间均零溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bridge = _FakeBuddyNativeBridge();
    final container = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        buddyNativeBridgeProvider.overrideWithValue(bridge),
        bodyTraceControllerProvider.overrideWith(
          (ref) => BodyTraceController(
            secureStore: ref.watch(secureStoreProvider),
            autoBootstrap: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(bodyTraceControllerProvider.notifier).enterDemoMode();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const AppShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('journal-buddy-entry-pill')));
    await tester.pumpAndSettle();
    expect(find.text('今日双人食光'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
