import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:uuid/uuid.dart';
import '../test/ai_state_test.dart' as state_scenarios;

const live = bool.fromEnvironment('BODYTRACE_E2E_LIVE');
const writes = bool.fromEnvironment('BODYTRACE_E2E_WRITE');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  state_scenarios.main();
  testWidgets('切片 C · 真机输入、修订、停止与批量记餐', (tester) async {
    final ctrl = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      autoBootstrap: false,
    )..enterDemoMode();
    final scope = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const QuickCaptureScreen(
            openAi: true,
            initialMealType: MealType.lunch,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> waitFor(bool Function() ready, String step) async {
      final watch = Stopwatch()..start();
      while (!ready()) {
        if (watch.elapsed > const Duration(seconds: 12)) fail('等待超时：$step');
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(String label) async {
      final f = find.text(label);
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.45);
      await tester.pumpAndSettle();
      await waitFor(() => f.hitTestable().evaluate().isNotEmpty, label);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    final description = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == '说说吃了什么',
    );
    await tester.ensureVisible(description);
    await tester.tap(description);
    await waitFor(() => tester.view.viewInsets.bottom > 0, '系统键盘弹出');
    await tap('牛肉面加卤蛋');
    expect(ctrl.ai.input, '牛肉面加卤蛋');
    await tap('发送估算');
    await waitFor(() => ctrl.ai.drafts.isNotEmpty, '首轮演示草稿生成');
    expect(ctrl.ai.drafts.length, 2);
    await tap('查库');
    await tap('AI 估算');
    await tap('只吃了半份');
    await waitFor(() => ctrl.ai.drafts.first.grams == 90, '演示份量更新');
    expect(ctrl.ai.drafts.first.grams, 90);
    final canceled = ctrl.sendAi('不要卤蛋了');
    ctrl.stopAi();
    await canceled;
    expect(ctrl.ai.drafts.length, 2);
    final before = scope
        .read(bodyTraceControllerProvider)
        .summary!
        .allEntries
        .length;
    await tap('批量记入已选（2 项）');
    expect(
      scope.read(bodyTraceControllerProvider).summary!.allEntries.length,
      before + 2,
    );
    expect(tester.takeException(), isNull);
    binding.reportData = {'deviceDemo': 'passed'};
  });
  if (!live) return;
  testWidgets('切片 C · 正式服务端与本机 DeepSeek 配置', (tester) async {
    final previousPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message?.startsWith('[BodyTrace-API]') != true) {
        previousPrint(message, wrapWidth: wrapWidth);
      }
    };
    addTearDown(() => debugPrint = previousPrint);
    final ctrl = BodyTraceController(
      secureStore: FlutterSecureKeyValueStore(),
      autoBootstrap: false,
    );
    addTearDown(ctrl.dispose);
    await ctrl.bootstrap();
    final owner = ctrl.state.user?.id;
    if (ctrl.state.mode != AppSessionMode.live ||
        Uri.parse(ctrl.state.baseUrl).origin != 'https://www.aigcwe.com' ||
        owner == null) {
      fail('请先在日常版本登录正式服务端的测试账号。');
    }
    final config = ctrl.aiConfig;
    if (config == null) fail('请在手机配置页保存当前账号的 DeepSeek Key 后再运行。');
    await ctrl.probeAi(config, CancelToken());
    await ctrl.sendAi('100克熟米饭，单独一项');
    expect(ctrl.ai.error, isEmpty);
    expect(ctrl.ai.drafts, isNotEmpty);
    await ctrl.sendAi('只吃了半份');
    expect(ctrl.ai.error, isEmpty);
    expect(ctrl.ai.drafts, isNotEmpty);
    final fill = await ctrl.prefillAi('无糖豆浆', '', CancelToken());
    expect(fill.items.single.food.calories, greaterThanOrEqualTo(0));
    binding.reportData = {
      ...?binding.reportData,
      'officialProbe': true,
      'estimateAndRevision': true,
      'foodPrefill': true,
    };
    if (!writes) return;

    // Only remove records created by this run, identified by a unique food name on this date.
    final mark = '切片C验收-${const Uuid().v4()}';
    final day = ctrl.state.selectedDate;
    NutritionDraft fixture(String name) => NutritionDraft(
      food: FoodCreatePayload(name: name, calories: 45, protein: 3),
      grams: 100,
    );
    final create = fixture('$mark-库')..saveToLibrary = true;
    final once = fixture('$mark-快照');
    try {
      ctrl.ai.drafts = [create, once];
      await ctrl.commitAi([create, once], MealType.snack, sameMeal: () => true);
      expect(ctrl.ai.error, isEmpty);
      expect(create.savedFood, isNotNull);
      final same = fixture('$mark-库')..personal = create.savedFood;
      final changed = fixture('$mark-改')..personal = create.savedFood;
      ctrl.ai.drafts = [same, changed];
      await ctrl.commitAi(
        [same, changed],
        MealType.snack,
        sameMeal: () => true,
      );
      expect(ctrl.ai.error, isEmpty);
      final entries = await ctrl.aiReviewMeals(create);
      final ours = entries.where((e) => e.name.startsWith(mark)).toList();
      expect(ours.length, 4);
      expect(ours.where((e) => e.foodId == create.savedFood!.id).length, 2);
      expect(ours.where((e) => e.foodId == null).length, 2);
      binding.reportData = {...?binding.reportData, 'fourMealPaths': true};
    } finally {
      if (ctrl.state.user?.id == owner && ctrl.state.selectedDate == day) {
        create.targetDate = day;
        create.targetMeal = MealType.snack;
        for (final entry in await ctrl.aiReviewMeals(create)) {
          if (entry.name.startsWith(mark)) await ctrl.deleteMealEntry(entry.id);
        }
        for (final food in await ctrl.aiReviewFoods()) {
          if (food.name == '$mark-库') await ctrl.deleteFood(food.id);
        }
        expect(
          (await ctrl.aiReviewMeals(
            create,
          )).where((e) => e.name.startsWith(mark)),
          isEmpty,
        );
        expect(
          (await ctrl.aiReviewFoods()).where((f) => f.name == '$mark-库'),
          isEmpty,
        );
        binding.reportData = {...?binding.reportData, 'cleanupVerified': true};
      }
    }
  });
}
