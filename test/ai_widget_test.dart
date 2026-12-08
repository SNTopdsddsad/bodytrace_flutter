import 'dart:async';
import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/ai/deepseek_client.dart';
import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/foods/food_editor_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Delayed extends DeepSeekClient {
  final pending = <Completer<NutritionEstimate>>[];
  final receivedImages = <Uint8List?>[];
  final stageCallbacks = <void Function(AiStage)? >[];
  Completer<void>? probe;

  @override
  Future<void> testConnection(DeepSeekConfig c, CancelToken token) async {
    if (probe != null) await probe!.future;
  }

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
    Uint8List? imageBytes,
    void Function(AiStage stage)? onStage,
  }) {
    receivedImages.add(imageBytes);
    stageCallbacks.add(onStage);
    final next = Completer<NutritionEstimate>();
    pending.add(next);
    return next.future;
  }

  void finish(
    int index,
    String source,
    double calories, {
    bool visionUsed = false,
    String? searchWarning,
  }) {
    pending[index].complete(
      NutritionEstimate(
        [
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
        ],
        reply: '已生成估算草稿',
        visionUsed: visionUsed,
        searchWarning: searchWarning,
      ),
    );
  }
}

class _TrackingApi extends BodyTraceApiClient {
  _TrackingApi() : super(baseUrl: 'https://example.test');
  final referenceQueries = <String>[];

  @override
  Future<dynamic> getCancellable(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) => get(path, queryParameters: queryParameters);

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/foods/reference') {
      referenceQueries.add(queryParameters?['q'] as String? ?? '');
      return {
        'foods': [
          {
            'id': 1,
            'foodCode': '1001',
            'name': '鸡蛋',
            'category': '蛋类',
            'calories': 144,
          },
        ],
      };
    }
    return {'foods': []};
  }
}

class _Session extends BodyTraceController {
  _Session({DeepSeekClient? client, BodyTraceApiClient? api, bool demo = false})
    : super(
        secureStore: MemoryKeyValueStore(),
        snapshotCache: LocalSnapshotCache.memory(),
        stickerCache: StickerCacheStore.memory(),
        autoBootstrap: false,
        aiClient: client,
        apiClient: api,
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

Finder field(String label) {
  final labeled = find.byWidgetPredicate(
    (w) => w is BodyTraceLabeledField && w.label == label,
  );
  if (labeled.evaluate().isNotEmpty) {
    return find.descendant(of: labeled, matching: find.byType(TextField));
  }
  return find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
}
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('配置引导、地址校验、软键盘下保存与清除', (t) async {
    final ctrl = _Session();
    await open(t, ctrl, const QuickCaptureScreen(openAi: true));
    await tap(t, find.text('配置 AI 模型与 Key 开启估算'));
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pump();
    await t.enterText(field('官方 Base URL'), 'http://localhost');
    await t.enterText(field('API Key'), 'widget-only-value');
    await tap(t, find.text('仅保存'));
    expect(find.textContaining('请输入 DeepSeek 官方'), findsOneWidget);
    await t.enterText(field('官方 Base URL'), officialDeepSeek);
    await t.enterText(field('模型名称'), 'deepseek-chat');
    await tap(t, find.text('仅保存'));
    expect(ctrl.aiConfig?.userId, 'owner');
    expect(ctrl.aiConfig?.model, 'deepseek-chat');
    expect(t.takeException(), isNull);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tap(t, find.text('设置'));
    expect(t.widget<TextField>(field('API Key')).controller!.text, isEmpty);
    await tap(t, find.text('清除本地密钥'));
    expect(find.text('配置 AI 模型与 Key 开启估算'), findsOneWidget);
  });
  testWidgets('离线估算、跨分段保留、修订份量和批量记餐', (t) async {
    final ctrl = _Session(demo: true);
    await open(
      t,
      ctrl,
      const QuickCaptureScreen(openAi: true, initialMealType: MealType.lunch),
    );
    await t.enterText(find.byKey(const ValueKey('capture_omnibox_input')), '牛肉面加卤蛋');
    await tap(t, find.text('发送估算'));
    await t.pump(const Duration(milliseconds: 210));
    await t.pumpAndSettle();
    expect(ctrl.ai.drafts.map((d) => d.food.name), ['牛肉面', '卤蛋']);
    await tap(t, find.text('相机'));
    await tap(t, find.text('输入'));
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
    final ctrl = _Session(client: adapter, api: _TrackingApi());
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

  testWidgets('一页融通输入台：贴纸氛围头切餐次、实时搜库与手动弹窗实时合计', (t) async {
    final ctrl = _Session(demo: true);
    await open(
      t,
      ctrl,
      const QuickCaptureScreen(openAi: true, initialMealType: MealType.breakfast),
    );
    expect(find.text('记一顿早餐'), findsOneWidget);

    // 切换餐次 -> 贴纸氛围头与文案同步更新
    await tap(t, find.byTooltip('晚餐'));
    expect(find.text('记一顿晚餐'), findsOneWidget);

    // 万能框直接搜库 -> 个人库与成分表即时响应
    await t.enterText(
      find.byKey(const ValueKey('capture_omnibox_input')),
      '米饭',
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(find.text('个人食物库匹配'), findsOneWidget);
    expect(find.text('中国食物成分表'), findsOneWidget);
    await tap(t, find.byTooltip('清空搜索'));

    // 打开手动记一笔弹窗 -> 预设填充 + 实时计算总热量 + 写入晚餐
    await tap(t, find.text('手动记一笔'));
    expect(find.text('本份预计摄入'), findsOneWidget);
    expect(find.text('330'), findsOneWidget);
    await tap(t, find.text('鲜肉生煎包 · 120g'));
    expect(find.text('319.2'), findsOneWidget);
    final before = ctrl.state.summary!.allEntries.length;
    await tap(t, find.text('确认贴进今日晚餐'));
    expect(ctrl.state.summary!.allEntries.length, before + 1);
    expect(ctrl.state.summary!.allEntries.last.mealType, MealType.dinner);
    expect(t.takeException(), isNull);
  });

  testWidgets('AI 报错不锁死实时查库；AI 对话态追问不误发成分表请求', (t) async {
    final adapter = _Delayed();
    final api = _TrackingApi();
    final ctrl = _Session(client: adapter, api: api);
    await ctrl.setAiConfig(
      DeepSeekConfig(userId: 'owner', apiKey: 'widget-only-value'),
    );
    await open(
      t,
      ctrl,
      const QuickCaptureScreen(openAi: true, initialMealType: MealType.lunch),
    );

    // 模拟首次 AI 估算报错（无历史对话与草稿）
    ctrl.ai.input = '牛肉面';
    ctrl.ai.error = 'DeepSeek 暂时不可用';
    ctrl.notifyAi();
    await t.pumpAndSettle();
    expect(find.text('DeepSeek 暂时不可用'), findsOneWidget);

    // 用户放弃 AI 改在万能框搜「鸡蛋」 -> 旧错误自动清除且正常展开实时查库并展示分类
    await t.enterText(
      find.byKey(const ValueKey('capture_omnibox_input')),
      '鸡蛋',
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(find.text('DeepSeek 暂时不可用'), findsNothing);
    expect(find.text('个人食物库匹配'), findsOneWidget);
    expect(find.textContaining('蛋类 · 每 100g'), findsOneWidget);
    expect(api.referenceQueries, ['鸡蛋']);

    // 进入已有草稿的 AI 会话态后，输入追问不应再触发 /api/v1/foods/reference
    api.referenceQueries.clear();
    ctrl.ai.drafts = [
      NutritionDraft(
        food: const FoodCreatePayload(name: '牛肉面', calories: 135),
        grams: 300,
      ),
    ];
    ctrl.notifyAi();
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('capture_omnibox_input')),
      '只吃了一半',
    );
    await t.pump(const Duration(milliseconds: 350));
    expect(api.referenceQueries, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('手动记一笔校验三大营养素范围，DeepSeek 探测中阻止误关', (t) async {
    final adapter = _Delayed()..probe = Completer<void>();
    final ctrl = _Session(client: adapter);
    await open(
      t,
      ctrl,
      const QuickCaptureScreen(openAi: true, initialMealType: MealType.breakfast),
    );

    // 1. DeepSeek 探测忙态阻止返回关闭
    await tap(t, find.text('配置 AI 模型与 Key 开启估算'));
    await t.enterText(field('API Key'), 'sk-test-key');
    await t.tap(find.text('测试连接'));
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.text('AI 模型与本机 Key'), findsOneWidget);
    adapter.probe!.complete();
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('关闭').last);

    // 2. 手动记一笔校验非法/负数/超上限营养素，留空按 0 正常入账
    final demo = _Session(demo: true);
    await open(
      t,
      demo,
      const QuickCaptureScreen(openAi: true, initialMealType: MealType.breakfast),
    );
    await tap(t, find.text('手动记一笔'));
    await t.enterText(
      find.byKey(const ValueKey('manual_name_input')),
      '自制杂粮饼',
    );

    // 蛋白质框（第一个紧凑营养输入框）填超上限 205 -> 阻断提交
    final macroFields = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextField),
    );
    await t.enterText(macroFields.at(3), '205');
    await tap(t, find.text('确认贴进今日早餐'));
    expect(
      find.text('每 100g 蛋白、碳水、脂肪请填写 0–200 之间的数值。'),
      findsOneWidget,
    );

    // 填非法格式 12..3 -> 阻断提交
    await t.enterText(macroFields.at(3), '12..3');
    await tap(t, find.text('确认贴进今日早餐'));
    expect(
      find.text('每 100g 蛋白、碳水、脂肪请填写 0–200 之间的数值。'),
      findsOneWidget,
    );

    // 留空选填 -> 按 0 正常保存关闭
    await t.enterText(macroFields.at(3), '');
    final beforeBreakfast = demo.state.summary!.byMeal
        .firstWhere((g) => g.mealType == MealType.breakfast)
        .entries
        .length;
    await tap(t, find.text('确认贴进今日早餐'));
    final afterBreakfast = demo.state.summary!.byMeal
        .firstWhere((g) => g.mealType == MealType.breakfast)
        .entries;
    expect(afterBreakfast.length, beforeBreakfast + 1);
    expect(afterBreakfast.last.name, '自制杂粮饼');
    expect(afterBreakfast.last.protein, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('OpenAI 兼容视觉预设一键填充、跨平台不复用旧密钥、支持保存看图配置', (t) async {
    final ctrl = _Session();
    await ctrl.setAiConfig(
      DeepSeekConfig(
        userId: 'owner',
        apiKey: 'sk-deepseek-secret',
        model: 'deepseek-chat',
      ),
    );
    await open(t, ctrl, const QuickCaptureScreen(openAi: true));
    expect(find.text('deepseek-chat'), findsOneWidget);

    await tap(t, find.text('设置'));
    // Unmasking stored DeepSeek key and switching provider must clear the input box.
    await tap(t, find.byTooltip('显示密钥'));
    expect(
      t.widget<TextField>(field('API Key')).controller!.text,
      'sk-deepseek-secret',
    );
    await tap(t, find.text('OpenAI 兼容'));
    expect(t.widget<TextField>(field('API Key')).controller!.text, isEmpty);
    await tap(t, find.text('通义千问'));
    await t.enterText(field('API Key'), 'sk-qwen-temp');
    // Switching to another template with a different host must clear the typed key too.
    await tap(t, find.text('OpenRouter'));
    expect(t.widget<TextField>(field('API Key')).controller!.text, isEmpty);
    await tap(t, find.text('通义千问'));
    expect(
      t.widget<TextField>(field('HTTPS Base URL')).controller!.text,
      'https://dashscope.aliyuncs.com/compatible-mode/v1',
    );
    expect(
      t.widget<TextField>(field('模型名称')).controller!.text,
      'qwen-vl-plus',
    );
    // Switching from DeepSeek to OpenAI compatible must NOT reuse DeepSeek key.
    await tap(t, find.text('仅保存'));
    expect(find.text('请填写有效的 API Key。'), findsOneWidget);

    await t.enterText(field('API Key'), 'sk-qwen-vision');
    await tap(t, find.text('仅保存'));
    expect(ctrl.aiConfig?.provider, AiProviderPreset.openaiCompatible);
    expect(ctrl.aiConfig?.model, 'qwen-vl-plus');
    expect(ctrl.aiConfig?.supportsVision, isTrue);
    expect(find.text('qwen-vl-plus · 视觉'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('拍照预览点「贴入并 AI 估卡」无缝切入输入台并自动看图估卡（演示模式）', (t) async {
    final ctrl = _Session(demo: true);
    await open(
      t,
      ctrl,
      const QuickCaptureScreen(
        initialMode: CaptureMode.camera,
        initialMealType: MealType.lunch,
      ),
    );
    await tap(t, find.byTooltip('拍照'));
    expect(find.text('重拍'), findsOneWidget);
    expect(find.text('贴进午餐'), findsOneWidget);
    expect(find.text('贴入并 AI 估卡'), findsOneWidget);

    await tap(t, find.text('贴入并 AI 估卡'));
    await t.pump(const Duration(milliseconds: 220));
    await t.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('capture_reference_photo_strip')),
      findsOneWidget,
    );
    expect(find.text('已贴进午餐'), findsOneWidget);
    expect(find.text('冰拿铁咖啡'), findsOneWidget);
    expect(find.text('来源 · 本机演示（看图估卡）'), findsOneWidget);
    expect(ctrl.ai.visionUsed, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('纯文本 DeepSeek 带餐照仅作参照并引导切视觉模型；视觉模型自动估卡并实时更新 AiStage', (
    t,
  ) async {
    final photo = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee.jpg'),
    );
    final sticker = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee_sticker.png'),
    );
    final adapter = _Delayed();
    final ctrl = _Session(client: adapter, api: _TrackingApi());
    await ctrl.setAiConfig(
      DeepSeekConfig(
        userId: 'owner',
        apiKey: 'sk-ds',
        model: 'deepseek-chat',
      ),
    );
    await open(
      t,
      ctrl,
      QuickCaptureScreen(
        initialMealType: MealType.lunch,
        openAi: true,
        referencePhotoBytes: photo,
        referenceStickerBytes: sticker,
        autoEstimatePhoto: true,
        photoSavedBanner: '已贴进午餐',
      ),
    );
    expect(adapter.pending, isEmpty);
    expect(find.textContaining('DeepSeek 官方暂不支持识图'), findsOneWidget);
    expect(find.text('切换视觉模型'), findsOneWidget);

    // Tapping 「切换视觉模型」 opens config sheet directly on OpenAI 兼容 tab.
    await tap(t, find.text('切换视觉模型'));
    expect(find.text('通义千问'), findsOneWidget);
    await tap(t, find.text('Gemini'));
    await t.enterText(field('API Key'), 'sk-gemini');
    await tap(t, find.text('仅保存'));

    // Now the strip unlocks one-tap 「看图估卡」 and shows live AiStage progress.
    expect(find.text('看图估卡'), findsOneWidget);
    await t.tap(find.text('看图估卡'));
    await t.pump();
    expect(adapter.pending, hasLength(1));
    expect(adapter.receivedImages.single, photo);
    adapter.stageCallbacks.single?.call(AiStage.estimating);
    await t.pump();
    expect(find.text('正在看图估算营养…'), findsOneWidget);

    adapter.finish(
      0,
      '冰拿铁',
      48,
      visionUsed: true,
      searchWarning: searchFallbackWarning,
    );
    await t.pumpAndSettle();
    expect(ctrl.ai.drafts.single.food.name, '冰拿铁');
    expect(find.text('冰拿铁'), findsAtLeastNWidgets(1));
    expect(find.text(searchFallbackWarning), findsOneWidget);
    expect(find.text('重新看图估卡'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('360×800 窄屏 1.3x 字体下相机预览、看图输入台与 AI 配置页无溢出', (t) async {
    final ctrl = _Session(demo: true);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.reset);
    final scope = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    addTearDown(scope.dispose);

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const QuickCaptureScreen(
            initialMode: CaptureMode.camera,
            initialMealType: MealType.lunch,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('拍照'));
    expect(t.takeException(), isNull);

    await tap(t, find.text('贴入并 AI 估卡'));
    await t.pump(const Duration(milliseconds: 220));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await tap(t, find.text('设置'));
    await tap(t, find.text('OpenAI 兼容'));
    expect(t.takeException(), isNull);
  });
}
