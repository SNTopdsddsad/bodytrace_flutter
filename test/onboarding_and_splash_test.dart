import 'dart:async';
import 'dart:io';

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/auth/login_screen.dart';
import 'package:bodytrace_flutter/features/onboarding/boot_splash_screen.dart';
import 'package:bodytrace_flutter/features/onboarding/onboarding_screen.dart';
import 'package:bodytrace_flutter/features/onboarding/widgets/onboarding_card_fan_stage.dart';
import 'package:bodytrace_flutter/features/onboarding/widgets/onboarding_gravity_box_stage.dart';
import 'package:bodytrace_flutter/features/onboarding/widgets/onboarding_sticker_burst_stage.dart';
import 'package:bodytrace_flutter/features/profile/profile_settings_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OfflineStubApi extends BodyTraceApiClient {
  _OfflineStubApi() : super(baseUrl: 'https://www.aigcwe.com');

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    throw const ApiException(message: '离线网络', statusCode: 503);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('BootSplash & Onboarding 四页互动引导流程', () {
    testWidgets(
      '全新冷启动依次展示 BootSplash -> 4 页互动引导（月历开关、重力贴纸盒、贴纸簇）-> 持久化并进入登录页',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final prefs = await AppPreferences.create();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appPreferencesProvider.overrideWithValue(prefs),
              bodyTraceControllerProvider.overrideWith(
                (_) => BodyTraceController(
                  secureStore: MemoryKeyValueStore(),
                  prefs: prefs,
                  stickerCache: StickerCacheStore.memory(),
                  snapshotCache: LocalSnapshotCache.memory(),
                ),
              ),
            ],
            child: const BodyTraceApp(),
          ),
        );

        // 首帧处于冷启动阶段时展示 BootSplashScreen
        expect(find.byType(BootSplashScreen), findsOneWidget);

        await tester.pumpAndSettle();

        // 第 1 页：斜拼贴纸卡片与标题
        expect(find.byType(OnboardingScreen), findsOneWidget);
        expect(find.text('把每一天贴进生活口袋'), findsOneWidget);
        expect(find.text('早餐'), findsOneWidget);
        expect(find.text('补剂'), findsOneWidget);
        expect(find.text('身体'), findsOneWidget);
        expect(find.byKey(const Key('onboarding-skip-button')), findsOneWidget);

        // 点击任意贴纸卡片触发微交互后点击「继续」进入第 2 页
        await tester.tap(find.text('早餐'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-primary-button')));
        await tester.pumpAndSettle();

        // 第 2 页：贴纸月历 + 「单图模式」开关 + 「点这里试试」气泡
        expect(find.text('食光贴纸月历'), findsOneWidget);
        expect(find.text('单图模式'), findsOneWidget);
        expect(find.text('点这里试试'), findsOneWidget);

        final switchFinder = find.byKey(
          const Key('onboarding-calendar-mode-switch'),
        );
        expect(tester.widget<Switch>(switchFinder).value, isFalse);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(switchFinder).value, isTrue);

        // 点击「继续」进入第 3 页
        await tester.tap(find.byKey(const Key('onboarding-primary-button')));
        await tester.pumpAndSettle();

        // 第 3 页：物理重力掉落堆叠贴纸盒 + 点击掉落补充贴纸（可收敛）
        expect(find.text('有趣的日常堆叠'), findsOneWidget);
        final boxFinder = find.byKey(const Key('onboarding-gravity-box'));
        expect(boxFinder, findsOneWidget);
        await tester.tap(boxFinder);
        await tester.pumpAndSettle();

        // 点击「继续」进入第 4 页
        await tester.tap(find.byKey(const Key('onboarding-primary-button')));
        await tester.pumpAndSettle();

        // 第 4 页：贴纸雨爆发定格簇 + 「开始记录」与演示入口
        expect(find.text('一拍即贴，轻盈记录'), findsOneWidget);
        expect(find.text('开始记录'), findsOneWidget);
        expect(
          find.byKey(const Key('onboarding-skip-button')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('onboarding-demo-button')),
          findsOneWidget,
        );

        // 点击「开始记录」进入登录页并持久化 onboardingSeen
        await tester.tap(find.byKey(const Key('onboarding-primary-button')));
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(prefs.getString(StorageKeys.onboardingSeen), '1');

        // 模拟二次冷启动：直接落入登录页，不再重复展示引导页
        final secondController = BodyTraceController(
          secureStore: MemoryKeyValueStore(),
          prefs: prefs,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appPreferencesProvider.overrideWithValue(prefs),
              bodyTraceControllerProvider.overrideWith((_) => secondController),
            ],
            child: const BodyTraceApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(OnboardingScreen), findsNothing);
      },
    );

    testWidgets('第 4 页可直接进入贴纸演示模式，退出后回到登录页而非引导页', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final prefs = await AppPreferences.create();
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        prefs: prefs,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(prefs),
            bodyTraceControllerProvider.overrideWith((_) => controller),
          ],
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 滑到最后一页
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('onboarding-primary-button')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('onboarding-demo-button')));
      await tester.pumpAndSettle();

      expect(find.byType(AppShell), findsOneWidget);
      expect(prefs.getString(StorageKeys.onboardingSeen), '1');

      await controller.signOut();
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
    });

    testWidgets('已有 Token 老用户即使无 onboardingSeen 标记也绝不被首次引导页打扰', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final prefs = await AppPreferences.create();
      final store = MemoryKeyValueStore();
      await store.write(StorageKeys.authToken, 'existing-user-token');
      final controller = BodyTraceController(
        secureStore: store,
        prefs: prefs,
        apiClient: _OfflineStubApi(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(prefs),
            bodyTraceControllerProvider.overrideWith((_) => controller),
          ],
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byKey(const Key('saved-session-reconnect-card')), findsOneWidget);
    });

    testWidgets('登录页与设置页均可打开重看模式并在暗夜与紧凑小屏下零溢出', (
      tester,
    ) async {
      // 使用紧凑 iPhone SE 尺寸（375x667）与暗夜主题压测布局。
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(375, 667);
      addTearDown(tester.view.reset);

      final prefs = await AppPreferences.create();
      await prefs.setString(StorageKeys.onboardingSeen, '1');
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        prefs: prefs,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      );
      await controller.setThemeMode(ThemeMode.dark);

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.dark,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('login-replay-onboarding-button')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('login-replay-onboarding-button')));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(
        find.byKey(const Key('onboarding-replay-close-button')),
        findsOneWidget,
      );
      // 遍历 4 页确保小屏暗夜零溢出
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('onboarding-primary-button')));
        await tester.pumpAndSettle();
      }
      expect(find.text('回到手账'), findsOneWidget);
      await tester.tap(find.byKey(const Key('onboarding-primary-button')));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      // 设置页「欢迎引导页」重看入口测试
      controller.enterDemoMode();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            key: const ValueKey('settings-replay-app'),
            theme: AppTheme.light(),
            home: const ProfileSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final replayTile = find.byKey(
        const ValueKey('settings-replay-onboarding-tile'),
      );
      await tester.scrollUntilVisible(
        replayTile,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(replayTile);
      await tester.pumpAndSettle();
      await tester.tap(replayTile);
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('onboarding-replay-close-button')));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileSettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '第 3 页重力贴纸盒响应上下左右倾斜与摇晃，四壁不溢出且离开页即停传感器',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final motionCtrl = StreamController<Offset>();
        addTearDown(motionCtrl.close);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: OnboardingGravityBoxStage(
                  isActive: true,
                  motionStream: motionCtrl.stream,
                ),
              ),
            ),
          ),
        );
        // 等待首批 12 枚贴纸完成落定
        await tester.pumpAndSettle();
        expect(motionCtrl.hasListener, isTrue);

        final boxRect = tester.getRect(
          find.byKey(const Key('onboarding-gravity-box')),
        );

        Offset measureCentroid() {
          var sumX = 0.0;
          var sumY = 0.0;
          for (var i = 0; i < 12; i++) {
            final rect = tester.getRect(
              find.byKey(ValueKey('gravity-sticker-$i')),
            );
            // 验证贴纸始终处于盒子四壁之内
            expect(rect.left, greaterThanOrEqualTo(boxRect.left - 1));
            expect(rect.right, lessThanOrEqualTo(boxRect.right + 1));
            expect(rect.top, greaterThanOrEqualTo(boxRect.top - 1));
            expect(rect.bottom, lessThanOrEqualTo(boxRect.bottom + 1));
            sumX += rect.center.dx;
            sumY += rect.center.dy;
          }
          return Offset(sumX / 12, sumY / 12);
        }

        final baseCentroid = measureCentroid();

        // 1. 向右倾斜：贴纸质心明显右移
        for (var k = 0; k < 6; k++) {
          motionCtrl.add(const Offset(1.1, 0.2));
          await tester.pump(const Duration(milliseconds: 90));
        }
        final rightCentroid = measureCentroid();
        expect(rightCentroid.dx, greaterThan(baseCentroid.dx + 25));

        // 2. 向左倾斜：贴纸质心明显左移
        for (var k = 0; k < 8; k++) {
          motionCtrl.add(const Offset(-1.1, 0.2));
          await tester.pump(const Duration(milliseconds: 90));
        }
        final leftCentroid = measureCentroid();
        expect(leftCentroid.dx, lessThan(rightCentroid.dx - 40));

        // 3. 向上猛摇 / 倒置：贴纸向上浮起且不突破盒顶天花板
        for (var k = 0; k < 5; k++) {
          motionCtrl.add(const Offset(0.0, -1.6));
          await tester.pump(const Duration(milliseconds: 80));
        }
        final upCentroid = measureCentroid();
        expect(upCentroid.dy, lessThan(baseCentroid.dy - 30));

        // 4. 自然 45° 斜持静止（持续推送稳定 Offset(0.0, 0.7)）应能收敛停机不空转
        for (var k = 0; k < 4; k++) {
          motionCtrl.add(const Offset(0.0, 0.7));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();

        // 5. 平放桌面（Offset(0.0, 0.0)）时仍保留柔和向下偏置让贴纸落底
        motionCtrl.add(Offset.zero);
        await tester.pumpAndSettle();
        final flatCentroid = measureCentroid();
        expect(flatCentroid.dy, greaterThan(boxRect.center.dy));

        // 6. 离开第 3 页（isActive = false）后立即释放传感器监听
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: OnboardingGravityBoxStage(
                  isActive: false,
                  motionStream: motionCtrl.stream,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(motionCtrl.hasListener, isFalse);
      },
    );

    testWidgets(
      '第 1/3/4 页入场、物理碰撞及摇晃均按节奏和强度分级触发触觉震动',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final haptics = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add('${call.arguments}');
          }
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );

        // 1. 第 1 页 5 卡依次弹入 -> 5 次轻震
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: Center(child: OnboardingCardFanStage(isActive: true)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          haptics.where((h) => h == 'HapticFeedbackType.lightImpact').length,
          5,
        );

        // 2. 第 3 页掉落与体感猛烈晃动 -> 触发分级碰撞与摇晃震动且受节流保护
        haptics.clear();
        final motionCtrl = StreamController<Offset>();
        addTearDown(motionCtrl.close);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: OnboardingGravityBoxStage(
                  isActive: true,
                  motionStream: motionCtrl.stream,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final dropHapticCount = haptics.length;
        expect(dropHapticCount, greaterThanOrEqualTo(2));

        // 施加左右及倒置甩动冲击
        motionCtrl.add(const Offset(1.8, -1.2));
        await tester.pump(const Duration(milliseconds: 180));
        motionCtrl.add(const Offset(-1.8, 0.4));
        await tester.pump(const Duration(milliseconds: 180));
        motionCtrl.add(const Offset(0.0, 1.0));
        await tester.pumpAndSettle();

        expect(haptics.length, greaterThan(dropHapticCount));
        expect(
          haptics.any(
            (h) =>
                h == 'HapticFeedbackType.mediumImpact' ||
                h == 'HapticFeedbackType.lightImpact',
          ),
          isTrue,
        );
        // 节流保护：不会无限刷屏
        expect(haptics.length, lessThan(80));

        // 3. 第 4 页贴纸爆发 -> 外圈微震 + 中心生煎包 mediumImpact
        haptics.clear();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: Center(child: OnboardingStickerBurstStage(isActive: true)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          haptics.where((h) => h == 'HapticFeedbackType.selectionClick').length,
          4,
        );
        expect(
          haptics.where((h) => h == 'HapticFeedbackType.mediumImpact').length,
          1,
        );
      },
    );
  });

  test('onboarding 与 auth 目录文件均严格遵守 <= 600 行架构红线', () {
    for (final dirPath in const [
      'lib/features/onboarding',
      'lib/features/auth',
    ]) {
      final dir = Directory(dirPath);
      expect(dir.existsSync(), isTrue);
      for (final file in dir.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final lines = file.readAsLinesSync().length;
        expect(
          lines,
          lessThanOrEqualTo(600),
          reason: '${file.path} 行数（$lines）超过 600 行红线',
        );
      }
    }
  });
}
