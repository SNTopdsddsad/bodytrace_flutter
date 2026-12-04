import 'dart:async';
import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/ai/deepseek_client.dart';
import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/foods/food_editor_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Delayed extends DeepSeekClient {
  final pending = <Completer<NutritionEstimate>>[];
  @override
  Future<NutritionEstimate> estimate(
    DeepSeekConfig c,
    String text,
    CancelToken token, {
    List<NutritionDraft> previous = const [],
    List<FoodItem> personal = const [],
    List<ReferenceFoodItem> references = const [],
    List<Map<String, String>> history = const [],
    String? brand,
  }) {
    final next = Completer<NutritionEstimate>();
    pending.add(next);
    return next.future;
  }

  void finish(int index, String source, double calories) {
    pending[index].complete(
      NutritionEstimate([
        NutritionDraft(
          food: FoodCreatePayload(
            name: source,
            calories: calories,
            protein: 3,
            carbs: 5,
            fat: 1,
            servingGrams: 250,
          ),
          grams: 250,
          assumption: source,
        ),
      ]),
    );
  }
}

class _Session extends BodyTraceController {
  _Session({DeepSeekClient? client, bool demo = false})
    : super(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
        aiClient: client,
      ) {
    if (demo) {
      enterDemoMode();
    } else {
      state = state.copyWith(
        mode: AppSessionMode.live,
        user: const AuthUser(id: 'owner', name: '演示用户'),
      );
    }
  }
}

Future<void> open(
  WidgetTester t,
  BodyTraceController ctrl,
  Widget child,
) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 844);
  addTearDown(t.view.reset);
  final scope = ProviderContainer(
    overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
  );
  addTearDown(scope.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(theme: AppTheme.light(), home: child),
    ),
  );
  await t.pumpAndSettle();
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('配置引导、地址校验、软键盘下保存与清除', (t) async {
    final ctrl = _Session();
    await open(t, ctrl, const QuickCaptureScreen(openAi: true));
    await tap(t, find.text('配置 DeepSeek Key'));
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pump();
    await t.enterText(field('官方 Base URL'), 'http://localhost');
    await t.enterText(field('API Key'), 'widget-only-value');
    await tap(t, find.text('仅保存'));
    expect(find.textContaining('请输入 DeepSeek 官方'), findsOneWidget);
    await t.enterText(field('官方 Base URL'), officialDeepSeek);
    await tap(t, find.text('仅保存'));
    expect(ctrl.aiConfig?.userId, 'owner');
    expect(t.takeException(), isNull);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tap(t, find.text('设置'));
    expect(t.widget<TextField>(field('API Key')).controller!.text, isEmpty);
    await tap(t, find.text('清除本地密钥'));
    expect(find.text('配置 DeepSeek Key'), findsOneWidget);
  });
  testWidgets('离线估算、跨分段保留、修订份量和批量记餐', (t) async {
    final ctrl = _Session(demo: true);
    await open(
      t,
      ctrl,
      const QuickCaptureScreen(openAi: true, initialMealType: MealType.lunch),
    );
    await t.enterText(field('说说吃了什么'), '牛肉面加卤蛋');
    await tap(t, find.text('发送估算'));
    await t.pump(const Duration(milliseconds: 210));
    await t.pumpAndSettle();
    expect(ctrl.ai.drafts.map((d) => d.food.name), ['牛肉面', '卤蛋']);
    await tap(t, find.text('查库'));
    await tap(t, find.text('AI 估算'));
    expect(find.text('来源 · 本机模拟数据'), findsOneWidget);
    await tap(t, find.text('只吃了半份'));
    await t.pump(const Duration(milliseconds: 210));
    await t.pumpAndSettle();
    expect(ctrl.ai.drafts.first.grams, 90);
    final before = ctrl.state.summary!.allEntries.length;
    await tap(t, find.text('批量记入已选（2 项）'));
    expect(ctrl.state.summary!.allEntries.length, before + 2);
    expect(ctrl.ai.drafts.every((d) => d.status == DraftStatus.logged), isTrue);
    expect(t.takeException(), isNull);
  });
  testWidgets('重开草稿保留无效输入和错误提示，逐项修正后恢复记餐', (t) async {
    final ctrl = _Session(demo: true);
    final draft = NutritionDraft(
      food: const FoodCreatePayload(name: '豆浆', calories: 45),
      grams: 250,
    );
    ctrl.ai.drafts = [draft];
    await open(
      t,
      ctrl,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const QuickCaptureScreen(
                  openAi: true,
                  initialMealType: MealType.lunch,
                ),
              ),
            ),
            child: const Text('打开录入'),
          ),
        ),
      ),
    );
    await tap(t, find.text('打开录入'));
    await t.enterText(field('食用克数'), '');
    await tap(t, find.text('调整每 100g 基准'));
    await t.enterText(field('热量 kcal'), '2001');
    Navigator.of(t.element(find.byType(QuickCaptureScreen))).pop();
    await t.pumpAndSettle();
    await tap(t, find.text('打开录入'));

    FilledButton submit() =>
        t.widget(find.widgetWithText(FilledButton, '记入午餐'));
    TextField input(String label) => t.widget(field(label));
    expect(input('食用克数').controller!.text, '');
    expect(input('食用克数').decoration!.errorText, isNotNull);
    expect(input('热量 kcal').controller!.text, '2001');
    expect(input('热量 kcal').decoration!.errorText, isNotNull);
    expect(submit().onPressed, isNull);
    await t.enterText(field('食用克数'), '125');
    await t.pumpAndSettle();
    expect(submit().onPressed, isNull);
    await t.enterText(field('热量 kcal'), '60');
    await t.pumpAndSettle();
    expect(submit().onPressed, isNotNull);
    await tap(t, find.text('记入午餐'));
    expect(draft.status, DraftStatus.logged);
    expect(draft.message, contains('75 kcal'));
  });
  testWidgets('帮填乱序响应、换名与手改营养字段', (t) async {
    final adapter = _Delayed();
    final ctrl = _Session(client: adapter);
    await ctrl.setAiConfig(
      DeepSeekConfig(userId: 'owner', apiKey: 'widget-only-value'),
    );
    await open(
      t,
      ctrl,
      Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showFoodEditor(ctx),
            child: const Text('新建'),
          ),
        ),
      ),
    );
    await tap(t, find.text('新建'));
    await t.enterText(field('名称'), '牛奶');
    await tap(t, find.text('AI 帮填'));
    await t.enterText(field('名称'), '燕麦奶');
    await t.pump();
    await tap(t, find.text('AI 帮填'));
    await t.enterText(field('热量（kcal）'), '77');
    adapter.finish(1, '燕麦奶标签', 52);
    await t.pumpAndSettle();
    adapter.finish(0, '过期牛奶标签', 65);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field('热量（kcal）')).controller!.text, '77');
    expect(t.widget<TextField>(field('蛋白质（g）')).controller!.text, '3');
    expect(find.textContaining('燕麦奶标签'), findsOneWidget);
    expect(find.textContaining('过期牛奶标签'), findsNothing);
    await tap(t, find.text('AI 帮填'));
    await t.enterText(field('品牌（选填）'), '新品牌');
    adapter.finish(2, '旧品牌标签', 100);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field('热量（kcal）')).controller!.text, '77');
    expect(find.textContaining('旧品牌标签'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
