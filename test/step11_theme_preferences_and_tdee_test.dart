import 'dart:math' as math;

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/tdee_calculator.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/theme/bodytrace_tokens.dart';
import 'package:bodytrace_flutter/features/auth/login_screen.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/foods/food_library_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_editor_sheets.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_settings_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/trends/diet_trends_screen.dart';
import 'package:bodytrace_flutter/features/workouts/workouts_screen.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

class _RecordingGoalsApi extends BodyTraceApiClient {
  _RecordingGoalsApi() : super(baseUrl: 'https://example.test');

  final putGoalsPayloads = <Map<String, dynamic>>[];
  final putProfilePayloads = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': 'u-step11', 'name': '测试手账员'},
      };
    }
    if (path == '/api/v1/goals') {
      return {
        'goals': {'calories': 2000, 'protein': 120, 'carbs': 220, 'fat': 60},
      };
    }
    if (path == '/api/v1/profile') {
      return {
        'profile': {
          'gender': 'female',
          'heightCm': 165.0,
          'weightKg': 58.0,
          'targetWeightKg': 52.0,
        },
      };
    }
    return <String, dynamic>{
      'date': queryParameters?['date'] ?? BizDate.today(),
      'today': BizDate.today(),
      'foods': <dynamic>[],
      'meals': <dynamic>[],
    };
  }

  @override
  Future<dynamic> put(String path, {Object? data}) async {
    final map = Map<String, dynamic>.from(data as Map);
    if (path == '/api/v1/goals') {
      putGoalsPayloads.add(map);
      return {'goals': map};
    }
    if (path == '/api/v1/profile') {
      putProfilePayloads.add(map);
      return {'profile': map};
    }
    return {'ok': true};
  }
}

BodyTraceController _demoController({AppPreferences? prefs}) {
  return BodyTraceController(
    secureStore: MemoryKeyValueStore(),
    stickerCache: StickerCacheStore.memory(),
    snapshotCache: LocalSnapshotCache.memory(),
    prefs: prefs ?? AppPreferences(null),
    autoBootstrap: false,
  )..enterDemoMode();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Step 11 · BodyTraceTokens.dark 与 AppTheme.dark 对比度红线', () {
    test('暗夜令牌精确对齐暖深炭纸面规范且所有文字/反色胶囊对比度达标', () {
      const dark = BodyTraceTokens.dark;
      expect(dark.isDark, isTrue);
      expect(dark.canvas, const Color(0xFF141312));
      expect(dark.card, const Color(0xFF1E1C1A));
      expect(dark.pill, const Color(0xFF2A2724));
      expect(dark.inkPrimary, const Color(0xFFF2EFEA));
      expect(dark.charcoal, const Color(0xFFF2EFEA));

      expect(_contrastRatio(dark.inkPrimary, dark.canvas), greaterThan(14));
      expect(_contrastRatio(dark.inkPrimary, dark.card), greaterThan(13));
      expect(_contrastRatio(dark.inkSecondary, dark.card), greaterThan(4.5));
      expect(_contrastRatio(dark.inkMuted, dark.card), greaterThan(4.5));
      expect(_contrastRatio(dark.inkOnDark, dark.charcoal), greaterThan(14));
      expect(_contrastRatio(dark.inkOnDark, dark.coral), greaterThan(4.5));
      expect(
        _contrastRatio(dark.coralOnDark, dark.charcoal),
        greaterThan(4.5),
      );
      expect(
        _contrastRatio(dark.honeyOnCharcoal, dark.charcoal),
        greaterThan(4.5),
      );
      expect(
        _contrastRatio(dark.sageOnCharcoal, dark.charcoal),
        greaterThan(4.5),
      );

      // 顶部暗色粉彩晕染与餐次柔光均无浅色硬编码溢出
      for (final wash in AmbientWash.values) {
        final gradient = dark.ambientGradient(wash);
        expect(gradient.colors.first.computeLuminance(), lessThan(0.05));
        expect(gradient.colors.last, dark.canvas);
      }
      for (final meal in const ['breakfast', 'lunch', 'dinner', 'snack']) {
        final pouch = dark.mealPouchGradient(meal);
        expect(pouch.colors.first.computeLuminance(), lessThan(0.05));
        expect(pouch.colors.last, dark.card);
      }

      // SnackBar 与 Switch 均使用反色前景色，暗夜模式无白底白字/白底白圆
      final darkTheme = AppTheme.dark();
      expect(darkTheme.brightness, Brightness.dark);
      expect(darkTheme.scaffoldBackgroundColor, dark.canvas);
      expect(darkTheme.snackBarTheme.backgroundColor, dark.charcoal);
      expect(
        darkTheme.snackBarTheme.contentTextStyle?.color,
        dark.inkOnDark,
      );
      expect(
        darkTheme.switchTheme.trackColor?.resolve({WidgetState.selected}),
        dark.charcoal,
      );
      expect(
        darkTheme.switchTheme.thumbColor?.resolve({WidgetState.selected}),
        dark.inkOnDark,
      );

      // 浅色 ↔ 暗夜插值平稳无异常
      final mid = BodyTraceTokens.light.lerp(BodyTraceTokens.dark, 0.5);
      expect(mid.brightness, Brightness.dark);
    });
  });

  group('Step 11 · ThemeMode 与底部 + 默认打开持久化', () {
    test('三态主题与底部 + 默认偏好即时生效、重启持久化、退出/切模式不丢失且非法值安全回退', () async {
      final prefs = AppPreferences(null);
      final first = _demoController(prefs: prefs);
      addTearDown(first.dispose);

      expect(first.state.themeMode, ThemeMode.system);
      expect(first.state.captureDefaultMode, CaptureDefaultMode.lastUsed);
      expect(first.resolveDefaultCaptureMode(), CaptureMode.camera);

      await first.setThemeMode(ThemeMode.dark);
      await first.setCaptureDefaultMode(CaptureDefaultMode.input);
      expect(first.state.themeMode, ThemeMode.dark);
      expect(first.state.captureDefaultMode, CaptureDefaultMode.input);
      expect(prefs.getString(StorageKeys.themeMode), 'dark');
      expect(prefs.getString(StorageKeys.captureDefaultMode), 'input');
      expect(first.resolveDefaultCaptureMode(), CaptureMode.input);

      // 退出登录 & 重新进入演示模式均保持设备外观偏好
      await first.signOut();
      expect(first.state.themeMode, ThemeMode.dark);
      expect(first.state.captureDefaultMode, CaptureDefaultMode.input);
      first.enterDemoMode();
      expect(first.state.themeMode, ThemeMode.dark);
      expect(first.state.captureDefaultMode, CaptureDefaultMode.input);

      // 冷启动新建 controller 同步恢复持久化偏好
      final restarted = _demoController(prefs: prefs);
      addTearDown(restarted.dispose);
      expect(restarted.state.themeMode, ThemeMode.dark);
      expect(restarted.state.captureDefaultMode, CaptureDefaultMode.input);

      // 非法持久化值安全回退默认值
      await prefs.setString(StorageKeys.themeMode, 'neon_green');
      await prefs.setString(StorageKeys.captureDefaultMode, 'invalid_tab');
      final fallback = _demoController(prefs: prefs);
      addTearDown(fallback.dispose);
      expect(fallback.state.themeMode, ThemeMode.system);
      expect(fallback.state.captureDefaultMode, CaptureDefaultMode.lastUsed);
    });

    test('bootstrap 异步恢复偏好且不覆盖用户启动期已修改的值', () async {
      final prefs = AppPreferences(null);
      await prefs.setString(StorageKeys.themeMode, 'light');
      await prefs.setString(StorageKeys.captureDefaultMode, 'camera');
      final api = _RecordingGoalsApi();
      final ctrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: prefs,
        autoBootstrap: false,
      );
      addTearDown(ctrl.dispose);

      // 模拟用户先在内存切换后再触发 bootstrap，不得被旧值覆盖
      await ctrl.setThemeMode(ThemeMode.dark);
      await ctrl.bootstrap();
      expect(ctrl.state.themeMode, ThemeMode.dark);
      expect(ctrl.state.captureDefaultMode, CaptureDefaultMode.camera);
    });

    test('未初始化 prefs 时快速连续切换偏好，最终落盘始终保留最后一次选择', () async {
      final ctrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      );
      addTearDown(ctrl.dispose);

      final f1 = ctrl.setThemeMode(ThemeMode.light);
      final f2 = ctrl.setThemeMode(ThemeMode.dark);
      final c1 = ctrl.setCaptureDefaultMode(CaptureDefaultMode.camera);
      final c2 = ctrl.setCaptureDefaultMode(CaptureDefaultMode.input);
      await Future.wait([f1, f2, c1, c2]);

      final sp = await SharedPreferences.getInstance();
      expect(ctrl.state.themeMode, ThemeMode.dark);
      expect(sp.getString(StorageKeys.themeMode), 'dark');
      expect(ctrl.state.captureDefaultMode, CaptureDefaultMode.input);
      expect(sp.getString(StorageKeys.captureDefaultMode), 'input');
    });
  });

  group('Step 11 · Mifflin-St Jeor TDEE 参考估算领域单测', () {
    test('男性/女性/中性公式计算、活动系数与减脂/维持/增肌宏量配比准确', () {
      // 男 175cm / 70kg / 28岁 / 中度 1.55
      // BMR = 700 + 1093.75 - 140 + 5 = 1658.75 -> 1659
      // TDEE = 1658.75 * 1.55 = 2571.0625 -> 2571
      final maleCut = TdeeCalculator.calculate(
        sex: TdeeSex.male,
        heightCm: 175,
        weightKg: 70,
        age: 28,
        activity: TdeeActivityLevel.moderate,
        intent: TdeeGoalIntent.cut,
      )!;
      expect(maleCut.bmr, 1659);
      expect(maleCut.tdee, 2571);
      expect(maleCut.recommendedCalories, 2190);
      expect(maleCut.carbs, 219);
      expect(maleCut.protein, 192);
      expect(maleCut.fat, 61);
      expect(maleCut.floorApplied, isFalse);

      final maleMaintain = TdeeCalculator.calculate(
        sex: TdeeSex.male,
        heightCm: 175,
        weightKg: 70,
        age: 28,
        activity: TdeeActivityLevel.moderate,
        intent: TdeeGoalIntent.maintain,
      )!;
      expect(maleMaintain.recommendedCalories, 2570);

      final maleBulk = TdeeCalculator.calculate(
        sex: TdeeSex.male,
        heightCm: 175,
        weightKg: 70,
        age: 28,
        activity: TdeeActivityLevel.moderate,
        intent: TdeeGoalIntent.bulk,
      )!;
      expect(maleBulk.recommendedCalories, 2880);
      expect(maleBulk.recommendedCalories, greaterThan(maleMaintain.tdee));

      // 女 165cm / 55kg / 26岁 / 轻度 1.375
      // BMR = 550 + 1031.25 - 130 - 161 = 1290.25 -> 1290
      // TDEE = 1290.25 * 1.375 = 1774.09 -> 1774
      final femaleMaintain = TdeeCalculator.calculate(
        sex: TdeeSex.female,
        heightCm: 165,
        weightKg: 55,
        age: 26,
        activity: TdeeActivityLevel.light,
        intent: TdeeGoalIntent.maintain,
      )!;
      expect(femaleMaintain.bmr, 1290);
      expect(femaleMaintain.tdee, 1774);
      expect(femaleMaintain.recommendedCalories, 1770);

      // 中性性别偏移量 -78
      expect(TdeeSex.fromProfileGender(null), TdeeSex.neutral);
      expect(TdeeSex.fromProfileGender('other'), TdeeSex.neutral);
      final neutral = TdeeCalculator.calculate(
        sex: TdeeSex.neutral,
        heightCm: 170,
        weightKg: 62,
        age: 30,
        activity: TdeeActivityLevel.sedentary,
        intent: TdeeGoalIntent.maintain,
      )!;
      expect(neutral.bmr, 1455);
      expect(neutral.tdee, 1745);
    });

    test('小体重减脂触发 1,200 kcal 安全下限，越界与非法输入安全拦截', () {
      final smallCut = TdeeCalculator.calculate(
        sex: TdeeSex.female,
        heightCm: 155,
        weightKg: 48,
        age: 28,
        activity: TdeeActivityLevel.sedentary,
        intent: TdeeGoalIntent.cut,
      )!;
      expect(smallCut.tdee, greaterThan(1200));
      expect(smallCut.recommendedCalories, 1200);
      expect(smallCut.floorApplied, isTrue);

      // 极大值钳制在 PUT /api/v1/goals 合法区间内
      final maxCase = TdeeCalculator.calculate(
        sex: TdeeSex.male,
        heightCm: 250,
        weightKg: 300,
        age: 18,
        activity: TdeeActivityLevel.active,
        intent: TdeeGoalIntent.bulk,
      )!;
      expect(maxCase.recommendedCalories, inInclusiveRange(500, 8000));
      expect(maxCase.carbs, inInclusiveRange(0, 1200));
      expect(maxCase.protein, inInclusiveRange(0, 600));
      expect(maxCase.fat, inInclusiveRange(0, 500));

      // 非法值返回 null
      expect(
        TdeeCalculator.calculate(
          sex: TdeeSex.male,
          heightCm: 80,
          weightKg: 70,
          age: 28,
          activity: TdeeActivityLevel.light,
          intent: TdeeGoalIntent.maintain,
        ),
        isNull,
      );
      expect(
        TdeeCalculator.calculate(
          sex: TdeeSex.male,
          heightCm: 175,
          weightKg: double.nan,
          age: 28,
          activity: TdeeActivityLevel.light,
          intent: TdeeGoalIntent.maintain,
        ),
        isNull,
      );
      expect(
        TdeeCalculator.calculate(
          sex: TdeeSex.male,
          heightCm: 175,
          weightKg: 70,
          age: 10,
          activity: TdeeActivityLevel.light,
          intent: TdeeGoalIntent.maintain,
        ),
        isNull,
      );

      expect(
        TdeeGoalIntent.inferFromWeights(
          currentWeightKg: 70,
          targetWeightKg: 64,
        ),
        TdeeGoalIntent.cut,
      );
      expect(
        TdeeGoalIntent.inferFromWeights(
          currentWeightKg: 60,
          targetWeightKg: 66,
        ),
        TdeeGoalIntent.bulk,
      );
      expect(
        TdeeGoalIntent.inferFromWeights(
          currentWeightKg: 65,
          targetWeightKg: 65.2,
        ),
        TdeeGoalIntent.maintain,
      );
    });
  });

  group('Step 11 · 设置页偏好切换、暗夜全站渲染与底部 + 默认入口 Widget 测试', () {
    testWidgets('在设置页即时切换深色/浅色/跟随系统，全站 4 Tab 在暗夜模式下零溢出渲染', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final prefs = AppPreferences(null);
      final ctrl = _demoController(prefs: prefs);
      final container = ProviderContainer(
        overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 进入 我的 -> 设置
      await _tap(tester, find.text('我的'));
      await _tap(tester, find.text('设置'));
      expect(find.byType(ProfileSettingsScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-theme-mode-row')),
        findsOneWidget,
      );

      // 切换为 深色 -> 立即生效并持久化
      await _tap(tester, find.text('深色'));
      expect(ctrl.state.themeMode, ThemeMode.dark);
      expect(prefs.getString(StorageKeys.themeMode), 'dark');
      final darkApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(darkApp.themeMode, ThemeMode.dark);
      final settingsCtx = tester.element(find.byType(ProfileSettingsScreen));
      expect(Theme.of(settingsCtx).brightness, Brightness.dark);
      expect(settingsCtx.tokens.canvas, BodyTraceTokens.dark.canvas);

      // 返回主壳，在暗夜模式下遍历全部 4 个 Tab 均渲染正常
      await _tap(tester, find.byIcon(Icons.chevron_left_rounded));
      expect(find.byType(AppShell), findsOneWidget);
      for (final tabLabel in const ['饮食', '补剂', '身体', '我的']) {
        await _tap(tester, find.text(tabLabel));
        final shellCtx = tester.element(find.byType(AppShell));
        expect(shellCtx.tokens.isDark, isTrue);
      }

      // 再次进设置切回 浅色 -> 跟随系统
      await _tap(tester, find.text('设置'));
      await _tap(tester, find.text('浅色'));
      expect(ctrl.state.themeMode, ThemeMode.light);
      expect(
        Theme.of(tester.element(find.byType(ProfileSettingsScreen))).brightness,
        Brightness.light,
      );

      await _tap(tester, find.text('跟随系统'));
      expect(ctrl.state.themeMode, ThemeMode.system);
      expect(prefs.getString(StorageKeys.themeMode), 'system');
    });

    testWidgets('设置底部 + 默认打开为「输入台」或「相机」后，点击底栏 + 严格按配置打开', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final prefs = AppPreferences(null);
      final ctrl = _demoController(prefs: prefs);
      final container = ProviderContainer(
        overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 去设置页将「底部 + 默认打开」改为「输入台」
      await _tap(tester, find.text('我的'));
      await _tap(tester, find.text('设置'));
      await _tap(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('settings-capture-default-row')),
          matching: find.text('输入台'),
        ),
      );
      expect(ctrl.state.captureDefaultMode, CaptureDefaultMode.input);
      await _tap(tester, find.byIcon(Icons.chevron_left_rounded));

      // 点底栏 + 直接进入输入台；在页内切到相机退出，再点 + 仍按设置打开输入台
      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.byType(QuickCaptureScreen), findsOneWidget);
      expect(find.text('发送估算'), findsOneWidget);
      await _tap(tester, find.text('相机'));
      expect(find.text('发送估算'), findsNothing);
      await _tap(tester, find.byTooltip('关闭'));

      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.text('发送估算'), findsOneWidget);
      await _tap(tester, find.byTooltip('关闭'));

      // 再去设置页改为「相机」，即使 lastCaptureMode 是 input，点 + 仍开相机
      await ctrl.setLastCaptureMode(CaptureMode.input);
      await _tap(tester, find.text('设置'));
      await _tap(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('settings-capture-default-row')),
          matching: find.text('相机'),
        ),
      );
      await _tap(tester, find.byIcon(Icons.chevron_left_rounded));

      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.text('发送估算'), findsNothing);
      expect(find.textContaining('已拍'), findsOneWidget);
      await _tap(tester, find.byTooltip('关闭'));
    });

    testWidgets('暗夜模式下登录页、饮食趋势、力量训练与我的食物库均正常渲染零溢出', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final ctrl = _demoController();
      await ctrl.setThemeMode(ThemeMode.dark);
      final container = ProviderContainer(
        overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
      );
      addTearDown(container.dispose);

      for (final screen in const <Widget>[
        LoginScreen(),
        DietTrendsScreen(),
        WorkoutsScreen(),
        FoodLibraryScreen(),
      ]) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: ThemeMode.dark,
              home: screen,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ctx = tester.element(find.byWidget(screen));
        expect(Theme.of(ctx).brightness, Brightness.dark);
        expect(ctx.tokens.canvas, BodyTraceTokens.dark.canvas);
      }
    });
  });

  group('Step 11 · 每日目标弹层 TDEE 轻参考估算器与 PUT /api/v1/goals 契约', () {
    testWidgets('自动预填档案性别/身高/最新体重，计算 TDEE 并一键填入，保存仅走 PUT /api/v1/goals 且不改档案', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final api = _RecordingGoalsApi();
      final ctrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: AppPreferences(null),
        autoBootstrap: false,
      )..enterDemoMode();
      // 切到 live 态并注入明确档案与最新体重（与目标体重 52 对比自动推为减脂）
      final today = ctrl.state.today;
      final latestEntry = MeasurementEntry(
        id: 'w-latest',
        kind: MeasurementKind.weight,
        date: today,
        value: '58.00',
        version: 1,
      );
      ctrl.state = ctrl.state.copyWith(
        mode: AppSessionMode.live,
        profile: const UserProfile(
          gender: 'female',
          heightCm: 165,
          weightKg: 60,
          targetWeightKg: 52,
        ),
        measurements: MeasurementDashboard(
          today: today,
          range: '30',
          latestWeight: latestEntry,
          previousWeight: null,
          latestBodyFat: null,
          previousBodyFat: null,
          latestBloodPressure: null,
          previousBloodPressure: null,
          entries: [latestEntry],
        ),
      );

      final container = ProviderContainer(
        overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.2)),
              child: child!,
            ),
            home: const Scaffold(body: ProfileScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 从「我的」页打开每日目标配方弹层
      await _tap(tester, find.text('调配方案'));
      expect(find.text('每日热量与宏量配方'), findsOneWidget);

      // 展开「帮我算参考热量」并验证预填值（取最新体重 58 而非档案旧值 60）
      await _tap(tester, find.byKey(const ValueKey('goals_tdee_toggle')));
      expect(find.byKey(const ValueKey('goals_tdee_panel')), findsOneWidget);
      final heightField = tester.widget<TextField>(
        find.byKey(const ValueKey('tdee_height_input')),
      );
      final weightField = tester.widget<TextField>(
        find.byKey(const ValueKey('tdee_weight_input')),
      );
      final ageField = tester.widget<TextField>(
        find.byKey(const ValueKey('tdee_age_input')),
      );
      expect(heightField.controller!.text, '165');
      expect(weightField.controller!.text, '58');
      expect(ageField.controller!.text, '28');

      // 改年龄为 30、切中度活动强度（1.55），保持自动推断的「减脂」
      await tester.enterText(
        find.byKey(const ValueKey('tdee_age_input')),
        '30',
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('tdee_activity_moderate')));

      final expected = TdeeCalculator.calculate(
        sex: TdeeSex.female,
        heightCm: 165,
        weightKg: 58,
        age: 30,
        activity: TdeeActivityLevel.moderate,
        intent: TdeeGoalIntent.cut,
      )!;
      expect(
        find.text(
          '${ProfileFormatters.formatCommaInt(expected.recommendedCalories)} kcal',
        ),
        findsOneWidget,
      );

      // 一键填入目标 -> 面板自动收起，输入框回填建议热量与宏量
      await _tap(tester, find.byKey(const ValueKey('tdee_apply_button')));
      expect(find.byKey(const ValueKey('goals_tdee_panel')), findsNothing);

      final kcalField = tester.widget<TextField>(
        find.byKey(const ValueKey('goals_calories_input')),
      );
      final carbsField = tester.widget<TextField>(
        find.byKey(const ValueKey('goals_carbs_input')),
      );
      final proteinField = tester.widget<TextField>(
        find.byKey(const ValueKey('goals_protein_input')),
      );
      final fatField = tester.widget<TextField>(
        find.byKey(const ValueKey('goals_fat_input')),
      );
      expect(kcalField.controller!.text, '${expected.recommendedCalories}');
      expect(carbsField.controller!.text, '${expected.carbs}');
      expect(proteinField.controller!.text, '${expected.protein}');
      expect(fatField.controller!.text, '${expected.fat}');

      // 保存每日目标 -> 仅调用 PUT /api/v1/goals 且字段完全对齐后端契约，不改 Profile
      await _tap(tester, find.text('保存每日目标'));
      expect(api.putGoalsPayloads, hasLength(1));
      expect(api.putGoalsPayloads.single, {
        'calories': expected.recommendedCalories,
        'protein': expected.protein,
        'carbs': expected.carbs,
        'fat': expected.fat,
      });
      expect(api.putProfilePayloads, isEmpty);
    });
  });
}
