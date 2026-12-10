import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/capture/quick_capture_screen.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/journal/meal_photo_card.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TrackingReferenceApi extends BodyTraceApiClient {
  _TrackingReferenceApi() : super(baseUrl: 'https://example.test');
  final referenceQueries = <String>[];

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': 'u1', 'name': '测试用户'},
      };
    }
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
    if (path == '/api/v1/goals') return {'goals': <String, dynamic>{}};
    if (path == '/api/v1/profile') return {'profile': <String, dynamic>{}};
    return <String, dynamic>{
      'date': queryParameters?['date'] ?? BizDate.today(),
      'today': BizDate.today(),
      'foods': <dynamic>[],
      'meals': <dynamic>[],
    };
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

Future<ProviderContainer> _mount(
  WidgetTester tester,
  BodyTraceController controller,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [bodyTraceControllerProvider.overrideWith((_) => controller)],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Selects [targetYmd] inside an open Material [DatePickerDialog] starting from
/// [initialYmd], navigating back months when the target falls in an earlier month.
Future<void> _pickDateInDialog(
  WidgetTester tester, {
  required String initialYmd,
  required String targetYmd,
}) async {
  final initial = BizDate.parse(initialYmd);
  final target = BizDate.parse(targetYmd);
  final monthsBack =
      (initial.year - target.year) * 12 + (initial.month - target.month);
  for (var i = 0; i < monthsBack; i++) {
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
  }
  final dialog = find.byType(DatePickerDialog);
  await tester.tap(
    find.descendant(of: dialog, matching: find.text('${target.day}')).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('确定'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Step 03 · CaptureMode 持久化与 AI 会话归位状态', () {
    test('默认 camera，切换 input 后持久化并在新会话恢复，非法值安全回退', () async {
      final prefs = AppPreferences(null);
      final first = _demoController(prefs: prefs);
      addTearDown(first.dispose);
      expect(first.lastCaptureMode, CaptureMode.camera);

      await first.setLastCaptureMode(CaptureMode.input);
      expect(first.lastCaptureMode, CaptureMode.input);
      expect(prefs.getString(StorageKeys.lastCaptureMode), 'input');

      // 新建 controller 从同一 prefs 同步恢复上次模式
      final restored = _demoController(prefs: prefs);
      addTearDown(restored.dispose);
      expect(restored.lastCaptureMode, CaptureMode.input);

      // 非法持久化值安全回退到默认 camera
      await prefs.setString(StorageKeys.lastCaptureMode, 'unknown_value');
      final fallback = _demoController(prefs: prefs);
      addTearDown(fallback.dispose);
      expect(fallback.lastCaptureMode, CaptureMode.camera);
    });

    test('bootstrap 恢复持久化 CaptureMode 且不覆盖用户已手动修改的值', () async {
      final prefs = AppPreferences(null);
      await prefs.setString(StorageKeys.lastCaptureMode, 'input');
      final store = MemoryKeyValueStore();
      await store.write(StorageKeys.authToken, 'tok');
      final api = _TrackingReferenceApi();
      final ctrl = BodyTraceController(
        secureStore: store,
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: prefs,
        autoBootstrap: false,
      );
      addTearDown(ctrl.dispose);

      await ctrl.bootstrap();
      expect(ctrl.lastCaptureMode, CaptureMode.input);
    });

    test('isAiSessionSettled 精确判定已入账状态，selectDate 切日时仅自动归位已入账会话', () async {
      final ctrl = _demoController();
      addTearDown(ctrl.dispose);
      expect(ctrl.isAiSessionSettled, isFalse);

      final pendingDraft = NutritionDraft(
        food: const FoodCreatePayload(name: '豆浆', calories: 45),
        grams: 250,
      );
      ctrl.ai.drafts = [pendingDraft];
      ctrl.ai.history.addAll([
        {'role': 'user', 'content': '一杯豆浆'},
        {'role': 'assistant', 'content': '已估算'},
      ]);
      expect(ctrl.isAiSessionSettled, isFalse);

      // 仍有未提交草稿时切日不丢失草稿
      final yesterday = BizDate.shift(ctrl.state.today, -1);
      await ctrl.selectDate(yesterday);
      expect(ctrl.ai.drafts, hasLength(1));

      // 含 mealUnknown / foodUnknown 均不视为 settled
      pendingDraft.status = DraftStatus.mealUnknown;
      expect(ctrl.isAiSessionSettled, isFalse);
      pendingDraft.status = DraftStatus.foodUnknown;
      expect(ctrl.isAiSessionSettled, isFalse);

      // 全部为 logged / stored 时视为 settled，切日自动清空会话
      final storedDraft = NutritionDraft(
        food: const FoodCreatePayload(name: '鸡蛋', calories: 144),
        grams: 50,
      )..status = DraftStatus.stored;
      pendingDraft.status = DraftStatus.logged;
      ctrl.ai.drafts = [pendingDraft, storedDraft];
      expect(ctrl.isAiSessionSettled, isTrue);

      await ctrl.selectDate(ctrl.state.today);
      expect(ctrl.ai.drafts, isEmpty);
      expect(ctrl.ai.history, isEmpty);
      expect(ctrl.isAiSessionSettled, isFalse);
    });
  });

  group('Step 03 · 记餐入口解绑与食光页快捷入口', () {
    testWidgets('底栏 + 记住上次模式；拍餐照直达相机且不覆盖输入偏好；+ 记餐与未记录餐次胶囊直达对应餐次输入台', (
      tester,
    ) async {
      final ctrl = _demoController();
      await _mount(tester, ctrl, const AppShell());

      // 1. 首次点底栏 + 默认打开相机；切到输入并关闭
      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.text('相机'), findsOneWidget);
      expect(find.text('发送估算'), findsNothing);
      await _tap(tester, find.text('输入'));
      expect(find.text('发送估算'), findsOneWidget);
      expect(ctrl.lastCaptureMode, CaptureMode.input);
      await _tap(tester, find.byTooltip('关闭'));

      // 2. 再次点底栏 + 直接进入输入台，不再强启相机
      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.text('发送估算'), findsOneWidget);
      await _tap(tester, find.byTooltip('关闭'));

      // 3. 点击餐次卡「拍餐照」仍直达相机，且不改写用户记忆的输入偏好
      final breakfastPhotoPill = find.byWidgetPredicate(
        (w) =>
            w is MealPhotoCapturePill && w.group.mealType == MealType.breakfast,
      );
      await _tap(tester, breakfastPhotoPill);
      expect(find.text('发送估算'), findsNothing);
      expect(find.textContaining('早餐 · 已拍 0 / 6 张'), findsOneWidget);
      expect(ctrl.lastCaptureMode, CaptureMode.input);
      await _tap(tester, find.byTooltip('关闭'));

      // 再点底栏 + 依然记住的是输入台
      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.text('发送估算'), findsOneWidget);
      await _tap(tester, find.byTooltip('关闭'));

      // 4. 点击餐次卡「+ 记餐」直达对应餐次输入台
      await _tap(tester, find.byKey(const ValueKey('meal-quick-log-lunch')));
      expect(find.text('记一顿午餐'), findsOneWidget);
      expect(find.text('发送估算'), findsOneWidget);
      await _tap(tester, find.byTooltip('关闭'));

      // 5. 餐次流下方仅展示未记录餐次的快捷补充胶囊（Demo 当天有早/午/晚，未记加餐）
      final snackChip = find.byKey(const ValueKey('journal-quick-add-snack'));
      await tester.scrollUntilVisible(
        snackChip,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(snackChip, findsOneWidget);
      expect(
        find.byKey(const ValueKey('journal-quick-add-breakfast')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('journal-quick-add-lunch')), findsNothing);
      expect(find.byKey(const ValueKey('journal-quick-add-dinner')), findsNothing);
      await _tap(tester, snackChip);
      expect(find.text('记一顿加餐'), findsOneWidget);
      expect(find.text('发送估算'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Step 03 · AI 会话自动归位与未提交草稿可折叠摘要条', () {
    testWidgets('AI 批量入账后退出再点 + 重开，自动归位露出顺手复用与最近常吃，且可实时查库', (tester) async {
      final ctrl = _demoController();
      await ctrl.setLastCaptureMode(CaptureMode.input);
      await _mount(tester, ctrl, const AppShell());

      // 点底栏 + 打开输入台 -> AI 估算并全部入账
      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      await tester.enterText(
        find.byKey(const ValueKey('capture_omnibox_input')),
        '牛肉面加卤蛋',
      );
      await _tap(tester, find.text('发送估算'));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(find.text('还有 2 条 AI 草稿未核对'), findsOneWidget);

      await _tap(tester, find.text('批量记入已选（2 项）'));
      expect(ctrl.isAiSessionSettled, isTrue);
      expect(find.text('本轮 2 条 AI 草稿已全部入账'), findsOneWidget);

      // 退出返回首页 -> 已入账会话自动归位
      await _tap(tester, find.byTooltip('关闭'));
      expect(ctrl.ai.drafts, isEmpty);
      expect(ctrl.ai.history, isEmpty);

      // 再次点 + 打开输入台 -> 干净露出「顺手复用」和「最近常吃」，且打字实时搜库
      await _tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(
        find.byKey(const ValueKey('capture_ai_draft_summary_bar')),
        findsNothing,
      );
      expect(find.text('顺手复用'), findsOneWidget);
      expect(find.text('最近常吃'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('capture_omnibox_input')),
        '米饭',
      );
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
      expect(find.text('个人食物库匹配'), findsOneWidget);
      expect(find.text('中国食物成分表'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('有未提交 AI 草稿时从普通入口重开默认折叠为摘要条，打字可直接实时搜库，可展开或清空', (
      tester,
    ) async {
      final api = _TrackingReferenceApi();
      // 模拟在线态保留真实成分表查询跟踪，同时构造 2 条未提交草稿
      final liveCtrl = _LiveCaptureController(api);
      liveCtrl.ai.input = '鸡蛋';
      liveCtrl.ai.drafts = [
        NutritionDraft(
          food: const FoodCreatePayload(name: '牛肉面', calories: 135),
          grams: 300,
        ),
        NutritionDraft(
          food: const FoodCreatePayload(name: '卤蛋', calories: 144),
          grams: 50,
        ),
      ];
      liveCtrl.ai.history.addAll([
        {'role': 'user', 'content': '牛肉面加卤蛋'},
        {'role': 'assistant', 'content': '已生成 2 条草稿'},
      ]);

      await _mount(
        tester,
        liveCtrl,
        const QuickCaptureScreen(
          initialMealType: MealType.lunch,
          initialMode: CaptureMode.input,
        ),
      );

      // 普通入口（openAi: false）重开时默认折叠，不霸屏，且顶栏不重复显示「新对话」
      expect(find.text('还有 2 条 AI 草稿未核对'), findsOneWidget);
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('新对话'), findsNothing);
      expect(find.text('批量记入已选（2 项）'), findsNothing);

      // 折叠态残留输入字首帧即触发实时查库，后续改词同样实时响应
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
      expect(api.referenceQueries, ['鸡蛋']);
      expect(find.text('个人食物库匹配'), findsOneWidget);
      expect(find.textContaining('蛋类 · 每 100g'), findsOneWidget);

      // 点「展开」展示未核对草稿，再点「收起」恢复实时搜索，最后点「清空」彻底重置
      await _tap(tester, find.text('展开'));
      expect(find.text('收起'), findsOneWidget);
      expect(find.text('批量记入已选（2 项）'), findsOneWidget);

      await _tap(tester, find.text('收起'));
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('个人食物库匹配'), findsOneWidget);

      await _tap(tester, find.text('清空'));
      expect(liveCtrl.ai.drafts, isEmpty);
      expect(
        find.byKey(const ValueKey('capture_ai_draft_summary_bar')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Step 03 · 食光页与补剂页任意历史选日及文案一致性', () {
    testWidgets('食光页支持日历选择 10 天前日期、展示历史日柔色提示条并修正全部「今日」文案', (tester) async {
      final ctrl = _demoController();
      final today = ctrl.state.today;
      final tenDaysAgo = BizDate.shift(today, -10);

      await _mount(
        tester,
        ctrl,
        Scaffold(
          body: JournalScreen(
            onOpenCapture: () {},
          ),
        ),
      );

      expect(find.text('今日食光'), findsNothing);
      expect(find.text('${BizDate.displayHeader(today)} ▾'), findsNothing);
      expect(
        find.text(BizDate.displayMonth(today, referenceToday: today)),
        findsOneWidget,
      );
      expect(find.text('今日饮食'), findsOneWidget);
      expect(find.text('今日餐食贴纸'), findsNothing);
      expect(
        find.byKey(const ValueKey('journal-history-date-banner')),
        findsNothing,
      );

      // 点击顶部极简月份触发器打开非未来日期选择器，选 10 天前
      await _tap(tester, find.byKey(const ValueKey('journal-date-picker-trigger')));
      await _pickDateInDialog(
        tester,
        initialYmd: today,
        targetYmd: tenDaysAgo,
      );

      expect(ctrl.state.selectedDate, tenDaysAgo);
      expect(
        find.text('正在查看 ${BizDate.displayFullDate(tenDaysAgo)} · 切换日期'),
        findsOneWidget,
      );
      expect(find.text('当日饮食'), findsOneWidget);
      expect(find.text('今日饮食'), findsNothing);
      expect(find.text('当日已摄入'), findsOneWidget);

      // 打开独立「复用历史」二级页验证目标文案使用历史日期而非「今日」，且无输入台杂项
      await _tap(tester, find.text('复用历史'));
      expect(
        find.text('复用到 ${BizDate.displayMonthDay(tenDaysAgo)}'),
        findsOneWidget,
      );
      expect(find.text('复用到今日'), findsNothing);
      expect(find.text('相机'), findsNothing);
      expect(find.text('返回输入台'), findsNothing);
      await _tap(tester, find.byTooltip('返回'));

      // 从历史日快捷芯片进入输入台，打开「手动记一笔」验证确认按钮文案
      await _tap(tester, find.byKey(const ValueKey('journal-quick-add-breakfast')));
      await _tap(tester, find.text('手动记一笔'));
      expect(
        find.textContaining('确认贴进 ${BizDate.displayMonthDay(tenDaysAgo)} '),
        findsOneWidget,
      );
      expect(find.textContaining('确认贴进今日'), findsNothing);
      await _tap(tester, find.byTooltip('关闭').last);
      await _tap(tester, find.byTooltip('关闭'));

      // 点击「回今天」恢复今日，历史提示条消失
      await _tap(tester, find.text('回今天'));
      expect(ctrl.state.selectedDate, today);
      expect(
        find.byKey(const ValueKey('journal-history-date-banner')),
        findsNothing,
      );
      expect(find.text('今日食光'), findsNothing);
      expect(find.text('${BizDate.displayHeader(today)} ▾'), findsNothing);
      expect(
        find.text(BizDate.displayMonth(today, referenceToday: today)),
        findsOneWidget,
      );
      expect(find.text('今日饮食'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('补剂页支持顶部日期胶囊选 10 天前、7 日点阵直接点选、习惯月历圆点「去补记 ›」联动切回打卡视图', (
      tester,
    ) async {
      final ctrl = _demoController();
      final today = ctrl.state.today;
      final tenDaysAgo = BizDate.shift(today, -10);
      final yesterday = BizDate.shift(today, -1);
      final threeDaysAgo = BizDate.shift(today, -3);

      await _mount(tester, ctrl, const Scaffold(body: SupplementsScreen()));

      // 1. 顶部日期胶囊选择 10 天前日期
      expect(find.text('今日 ▾'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('supplements-date-picker-pill')));
      await _pickDateInDialog(
        tester,
        initialYmd: today,
        targetYmd: tenDaysAgo,
      );
      expect(ctrl.state.selectedDate, tenDaysAgo);
      expect(find.text('${BizDate.displayMonthDay(tenDaysAgo)} ▾'), findsOneWidget);
      expect(
        find.text('${BizDate.displayMonthDay(tenDaysAgo)}补记'),
        findsOneWidget,
      );

      // 在历史日记录临时服用 -> 标题应显示「当日补充记录」而非「今日补充记录」
      await _tap(tester, find.text('临时'));
      await _tap(tester, find.text('维 C 泡腾片'));
      await _tap(tester, find.text('记录本次服用'));
      expect(find.text('当日补充记录'), findsOneWidget);
      expect(find.text('今日补充记录'), findsNothing);

      // 2. 点击 7 日点阵中的昨天圆点 -> 直接切到昨天
      await _tap(
        tester,
        find.byKey(ValueKey('supplement-mini-day-$yesterday')),
      );
      expect(ctrl.state.selectedDate, yesterday);
      expect(
        find.text('${BizDate.displayMonthDay(yesterday)}补记'),
        findsOneWidget,
      );

      // 3. 切到「习惯月历」，点今天圆点显示「去打卡 ›」，点 3 天前圆点显示「去补记 ›」并自动切回打卡视图
      await _tap(tester, find.text('习惯月历'));
      final firstSuppId = ctrl.state.supplements!.supplements.first.id;
      await _tap(
        tester,
        find.byKey(ValueKey('habit-dot-$firstSuppId-$today')),
      );
      expect(find.text('去打卡 ›'), findsOneWidget);
      await _tap(
        tester,
        find.byKey(ValueKey('habit-dot-$firstSuppId-$threeDaysAgo')),
      );
      expect(find.text('去补记 ›'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('habit-matrix-jump-date')));
      expect(ctrl.state.selectedDate, threeDaysAgo);
      expect(
        find.text('${BizDate.displayMonthDay(threeDaysAgo)}补记'),
        findsOneWidget,
      );
      expect(find.text('近 14 天服用规律点阵'), findsNothing);

      // 4. 在「补剂库」子视图点顶部「回今天」应自动切回今日打卡视图
      await _tap(tester, find.text('补剂库'));
      await _tap(tester, find.byKey(const ValueKey('supplements-back-today-pill')));
      expect(ctrl.state.selectedDate, today);
      expect(find.text('今日打卡'), findsOneWidget);
      expect(find.text('轻点条目编辑'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('360×800 窄屏与 1.3x 大字号下食光页方案 B 头部、历史条与补剂页顶栏均零溢出', (
      tester,
    ) async {
      // 校验 BizDate.displayMonth 同年仅展示月份、跨年补全年份
      expect(
        BizDate.displayMonth('2026-11-30', referenceToday: '2026-12-10'),
        '11月',
      );
      expect(
        BizDate.displayMonth('2025-12-20', referenceToday: '2026-12-10'),
        '2025年12月',
      );

      final journalCtrl = _demoController();
      final tenDaysAgo = BizDate.shift(journalCtrl.state.today, -10);
      await journalCtrl.selectDate(tenDaysAgo);

      await _mount(
        tester,
        journalCtrl,
        Scaffold(
          body: JournalScreen(
            onOpenCapture: () {},
          ),
        ),
        size: const Size(360, 800),
        textScale: 1.3,
      );
      expect(
        find.byKey(const ValueKey('journal-history-date-banner')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // 窄屏 1.3x 大字号下打开独立「复用历史」二级页亦保持零溢出
      await _tap(tester, find.text('复用历史'));
      expect(
        find.text('复用到 ${BizDate.displayMonthDay(tenDaysAgo)}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _tap(tester, find.byTooltip('返回'));

      final suppCtrl = _demoController();
      await suppCtrl.selectDate(tenDaysAgo);
      await _mount(
        tester,
        suppCtrl,
        const Scaffold(body: SupplementsScreen()),
        size: const Size(360, 800),
        textScale: 1.3,
      );
      expect(
        find.byKey(const ValueKey('supplements-date-picker-pill')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

class _LiveCaptureController extends BodyTraceController {
  _LiveCaptureController(BodyTraceApiClient api)
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: AppPreferences(null),
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      user: const AuthUser(id: 'u1', name: '测试用户'),
      foodsLoaded: true,
      recentMealsDate: state.selectedDate,
    );
  }
}
