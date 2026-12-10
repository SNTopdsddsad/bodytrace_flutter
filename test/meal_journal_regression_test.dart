import 'dart:async';

import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _date = '2026-12-03';

class _MealApi extends BodyTraceApiClient {
  _MealApi() : super(baseUrl: 'https://example.test');

  final entries = <Map<String, dynamic>>[];
  bool failSummary = false;
  bool hasPhoto = false;
  int summaryReads = 0;
  Completer<Map<String, dynamic>>? nextSummary;

  Map<String, dynamic> get summary => {
    'date': _date,
    'byMeal': [
      {
        'mealType': 'lunch',
        'label': '午餐',
        'entries': [...entries],
        'photos': [
          if (hasPhoto)
            {
              'id': 'photo',
              'date': _date,
              'mealType': 'lunch',
              'thumbUrl': 'https://example.test/thumb.webp',
              'url': 'https://example.test/full.webp',
            },
        ],
      },
    ],
    'totals': {'calories': entries.length * 130},
    'goals': {'calories': 2000},
  };

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    expect(path, '/api/v1/meals');
    final entry = {
      ...data as Map<String, dynamic>,
      'id': 'meal-${entries.length}',
    };
    entries.add(entry);
    return {'entry': entry};
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/summary') {
      summaryReads++;
      final pending = nextSummary;
      nextSummary = null;
      if (pending != null) return pending.future;
      if (failSummary) throw const ApiException(message: '日记暂时无法加载');
      return summary;
    }
    if (path == '/api/v1/goals') return {'goals': <String, dynamic>{}};
    if (path == '/api/v1/profile') return {'profile': <String, dynamic>{}};
    return <String, dynamic>{'date': _date, 'today': _date};
  }
}

class _JournalController extends BodyTraceController {
  _JournalController(_MealApi api, {bool cached = false})
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      today: _date,
      selectedDate: _date,
      summary: cached ? DailySummary.fromJson(api.summary) : null,
    );
  }

  BodyTraceState get current => state;

  void startLoading() => state = state.copyWith(busy: true);

  void seed(BodyTraceState Function(BodyTraceState) update) =>
      state = update(state);
}

void main() {
  test('写入前的同日刷新晚返回也不会覆盖新记录', () async {
    final api = _MealApi();
    final controller = _JournalController(api);
    addTearDown(controller.dispose);
    final older = Completer<Map<String, dynamic>>();
    final oldSummary = api.summary;
    api.nextSummary = older;
    final loading = controller.refreshAll();

    await controller.logQuickSnapshotMeal(
      mealType: MealType.lunch,
      name: '米饭',
      grams: 100,
      caloriesPer100g: 130,
      proteinPer100g: 3,
      carbsPer100g: 28,
      fatPer100g: 1,
    );
    older.complete(oldSummary);
    await loading;
    expect(controller.current.summary!.allEntries.single.name, '米饭');
  });

  for (final cached in [true, false]) {
    test('记餐写入成功、刷新失败后只重试读取，已有缓存 $cached', () async {
      final api = _MealApi()..failSummary = true;
      final controller = _JournalController(api, cached: cached);
      addTearDown(controller.dispose);

      await controller.logQuickSnapshotMeal(
        mealType: MealType.lunch,
        name: '米饭',
        grams: 100,
        caloriesPer100g: 130,
        proteinPer100g: 3,
        carbsPer100g: 28,
        fatPer100g: 1,
      );
      expect(api.entries.length, 1);
      expect(controller.current.errorMessage, contains('餐食已保存'));
      if (cached) {
        expect(controller.current.summary!.allEntries.single.name, '米饭');
        expect(controller.current.summary!.totals.calories, 130);
      } else {
        expect(controller.current.summary, isNull);
      }
      api.failSummary = false;
      await controller.refreshAll();
      expect(api.entries.length, 1);
      expect(api.summaryReads, 2);
      expect(controller.current.errorMessage, isNull);
      expect(controller.current.summary!.allEntries.single.name, '米饭');
    });
  }

  testWidgets('加载或出错时不展示空餐，重试后能看到仅含餐照的午餐', (tester) async {
    final api = _MealApi()
      ..failSummary = true
      ..hasPhoto = true;
    final controller = _JournalController(api)..startLoading();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: JournalScreen(
              onOpenCapture: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('口袋还是空的'), findsNothing);
    expect(find.text('已记录 0'), findsNothing);

    await controller.refreshAll();
    await tester.pump();
    expect(find.text('重试刷新'), findsOneWidget);
    expect(find.text('口袋还是空的'), findsNothing);
    api.failSummary = false;
    await tester.tap(find.text('重试刷新'));
    await tester.pumpAndSettle();
    expect(api.summaryReads, 2);
    expect(find.text('口袋还是空的'), findsNothing);
    expect(find.text('午餐'), findsOneWidget);
    expect(find.text('1 张餐照贴纸'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is NetworkImage),
      findsOneWidget,
    );
  });

  testWidgets('方案 A：同餐次多条食物收进一餐一袋，今日隐藏回今天按钮', (tester) async {
    final api = _MealApi();
    api.entries.addAll([
      {
        'id': 'm1',
        'date': _date,
        'mealType': 'lunch',
        'name': '米饭（熟）',
        'grams': 200,
        'calories': 232,
        'protein': 5.2,
        'carbs': 51.8,
        'fat': 0.6,
      },
      {
        'id': 'm2',
        'date': _date,
        'mealType': 'lunch',
        'name': '香煎滑蛋时蔬',
        'grams': 150,
        'calories': 189,
        'protein': 10.8,
        'carbs': 7.2,
        'fat': 13.5,
      },
    ]);
    final controller = _JournalController(api, cached: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: JournalScreen(
              onOpenCapture: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('趋势'), findsOneWidget);
    expect(find.text('今天'), findsNothing);
    expect(find.text('回今天'), findsNothing);
    expect(find.text('午餐餐照'), findsNothing);
    expect(find.text('午餐'), findsOneWidget);
    expect(find.text('2 项'), findsOneWidget);
    expect(find.text('拍餐照'), findsOneWidget);
    expect(find.text('米饭（熟）'), findsOneWidget);
    expect(find.text('香煎滑蛋时蔬'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏与 1.3x 大字号下演示模式、历史日、满额餐照与多餐快捷复用不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _MealApi();
    final controller = _JournalController(api);
    const pastDate = '2026-12-02';
    const earlierDate = '2026-12-01';
    controller.seed(
      (s) => s.copyWith(
        mode: AppSessionMode.demo,
        today: _date,
        selectedDate: pastDate,
        recentMealsDate: pastDate,
        recentMeals: const [
          RecentMealSummary(
            date: earlierDate,
            mealType: MealType.breakfast,
            label: '早餐',
            itemCount: 2,
            totals: MacroTotals(calories: 428, protein: 18, carbs: 45, fat: 17),
            items: [
              RecentMealItem(
                id: 'r1',
                name: '双层原味板烧鸡腿麦满分',
                grams: 100,
                calories: 290,
                protein: 15,
                carbs: 28,
                fat: 11,
              ),
              RecentMealItem(
                id: 'r2',
                name: '脆薯饼',
                grams: 50,
                calories: 138,
                protein: 3,
                carbs: 17,
                fat: 6,
              ),
            ],
          ),
          RecentMealSummary(
            date: earlierDate,
            mealType: MealType.dinner,
            label: '晚餐',
            itemCount: 1,
            totals: MacroTotals(calories: 380, protein: 32, carbs: 14, fat: 18),
            items: [
              RecentMealItem(
                id: 'r3',
                name: '炙烤三文鱼配青柠',
                grams: 160,
                calories: 380,
                protein: 32,
                carbs: 14,
                fat: 18,
              ),
            ],
          ),
        ],
        summary: DailySummary(
          date: pastDate,
          totals: const MacroTotals(
            calories: 421,
            protein: 16,
            carbs: 59,
            fat: 14.1,
          ),
          goals: const MacroTotals(
            calories: 2000,
            protein: 120,
            carbs: 220,
            fat: 65,
          ),
          byMeal: [
            const MealGroup(
              mealType: MealType.breakfast,
              label: '早餐',
              entries: [],
              photos: [],
            ),
            MealGroup(
              mealType: MealType.lunch,
              label: '午餐',
              entries: const [
                MealEntry(
                  id: 'm1',
                  date: pastDate,
                  mealType: MealType.lunch,
                  name: '米饭（熟）',
                  grams: 200,
                  calories: 232,
                  protein: 5.2,
                  carbs: 51.8,
                  fat: 0.6,
                ),
                MealEntry(
                  id: 'm2',
                  date: pastDate,
                  mealType: MealType.lunch,
                  name: '香煎滑蛋时蔬',
                  grams: 150,
                  calories: 189,
                  protein: 10.8,
                  carbs: 7.2,
                  fat: 13.5,
                ),
              ],
              photos: [
                for (var i = 0; i < 6; i++)
                  MealPhoto(
                    id: 'p$i',
                    date: pastDate,
                    mealType: MealType.lunch,
                    url: 'https://example.test/p$i.webp',
                    thumbUrl: 'https://example.test/p$i.webp',
                    width: 512,
                    height: 512,
                    position: i,
                  ),
              ],
            ),
            const MealGroup(
              mealType: MealType.dinner,
              label: '晚餐',
              entries: [],
              photos: [],
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: JournalScreen(
              onOpenCapture: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('演示模式'), findsOneWidget);
    expect(find.text('趋势'), findsOneWidget);
    expect(find.text('回今天'), findsOneWidget);
    expect(find.text('当日饮食'), findsOneWidget);
    expect(find.text('6张'), findsOneWidget);
    expect(find.text('已满 6/6 张'), findsOneWidget);
    expect(find.text('复用前天早餐'), findsNothing);
    expect(find.text('复用前天晚餐'), findsNothing);
    expect(find.text('21%'), findsOneWidget);
    expect(find.text('27%'), findsOneWidget);
    expect(find.text('13%'), findsOneWidget);
    expect(find.text('22%'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 窄屏与 1.3x 大字号下进入独立「复用历史」二级页同样保持零溢出
    await tester.ensureVisible(find.text('复用历史'));
    await tester.tap(find.text('复用历史'));
    await tester.pumpAndSettle();
    expect(find.text('全部餐次'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('方案 2 摄入进度卡覆盖正常、刚好达标与超标三种状态', (tester) async {
    final api = _MealApi();
    final controller = _JournalController(api);
    DailySummary buildSummary(double calories, double carbs, double fat) =>
        DailySummary(
          date: _date,
          byMeal: const [],
          totals: MacroTotals(
            calories: calories,
            protein: 100,
            carbs: carbs,
            fat: fat,
          ),
          goals: const MacroTotals(
            calories: 2000,
            protein: 120,
            carbs: 220,
            fat: 65,
          ),
        );

    controller.seed((s) => s.copyWith(summary: buildSummary(421, 59, 14.1)));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: JournalScreen(
              onOpenCapture: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今日已摄入'), findsOneWidget);
    expect(find.text('421'), findsOneWidget);
    expect(find.text('21%'), findsOneWidget);
    expect(find.text('进度'), findsOneWidget);
    expect(find.textContaining('还可摄入 1579'), findsOneWidget);

    controller.seed((s) => s.copyWith(summary: buildSummary(2000, 220, 65)));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsWidgets);
    expect(find.text('达标'), findsOneWidget);
    expect(find.textContaining('刚好达标'), findsOneWidget);

    controller.seed((s) => s.copyWith(summary: buildSummary(2280, 260, 78)));
    await tester.pumpAndSettle();
    expect(find.text('114%'), findsOneWidget);
    expect(find.text('超出'), findsOneWidget);
    expect(find.textContaining('超出 280'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
