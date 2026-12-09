import 'dart:async';
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/capture/meal_reuse_panel.dart';
import 'package:bodytrace_flutter/features/foods/food_library_screen.dart';
import 'package:bodytrace_flutter/features/journal/meal_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _today = '2026-12-09';
const _yesterday = '2026-12-08';

// Valid 1x1 transparent PNG bytes for local sticker/photo rendering tests.
final _pngBytes = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _Step05Api extends BodyTraceApiClient {
  _Step05Api() : super(baseUrl: 'https://example.test');

  final postedMeals = <Map<String, dynamic>>[];
  final copiedMeals = <Map<String, dynamic>>[];
  final deletedMealIds = <String>[];
  final entries = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> recentMealsResponse = const [];
  bool failDelete = false;
  int? deleteStatusCode;
  int? failMealPostAt;
  Completer<void>? mealPostGate;

  Map<String, dynamic> summaryJson(String day) {
    final dayEntries = entries.where((e) => e['date'] == day).toList();
    return {
      'date': day,
      'byMeal': [
        for (final slot in MealType.values)
          {
            'mealType': slot.apiValue,
            'label': slot.label,
            'entries': dayEntries
                .where((e) => e['mealType'] == slot.apiValue)
                .toList(),
            'photos': const <Map<String, dynamic>>[],
          },
      ],
      'totals': {
        'calories': dayEntries.fold<double>(
          0,
          (s, e) => s + ((e['calories'] as num?)?.toDouble() ?? 0),
        ),
        'protein': dayEntries.fold<double>(
          0,
          (s, e) => s + ((e['protein'] as num?)?.toDouble() ?? 0),
        ),
        'carbs': dayEntries.fold<double>(
          0,
          (s, e) => s + ((e['carbs'] as num?)?.toDouble() ?? 0),
        ),
        'fat': dayEntries.fold<double>(
          0,
          (s, e) => s + ((e['fat'] as num?)?.toDouble() ?? 0),
        ),
      },
      'goals': {'calories': 2000, 'protein': 120, 'carbs': 220, 'fat': 65},
    };
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final body = Map<String, dynamic>.from(data! as Map);
    if (path == '/api/v1/meals/copy') {
      copiedMeals.add(body);
      final entry = {
        'id': 'copied-${entries.length + 1}',
        'date': body['date'],
        'mealType': body['mealType'],
        'foodId': null,
        'name': '整餐复制',
        'grams': 100.0,
        'calories': 200.0,
        'protein': 10.0,
        'carbs': 20.0,
        'fat': 5.0,
      };
      entries.add(entry);
      return {
        'entries': [entry],
      };
    }
    if (path == '/api/v1/meals') {
      if (failMealPostAt != null && postedMeals.length == failMealPostAt) {
        throw const ApiException(statusCode: 500, message: '写入中断');
      }
      postedMeals.add(body);
      if (mealPostGate != null) {
        final gate = mealPostGate!;
        mealPostGate = null;
        await gate.future;
      }
      final grams = (body['grams'] as num).toDouble();
      final c100 = (body['calories'] as num?)?.toDouble() ?? 0;
      final p100 = (body['protein'] as num?)?.toDouble() ?? 0;
      final cb100 = (body['carbs'] as num?)?.toDouble() ?? 0;
      final f100 = (body['fat'] as num?)?.toDouble() ?? 0;
      double scale(double per100) => ((per100 * (grams / 100.0)) * 10).round() / 10;
      final entry = {
        'id': 'snap-${postedMeals.length}',
        'date': body['date'],
        'mealType': body['mealType'],
        'foodId': body['foodId'],
        'name': body['name'],
        'grams': grams,
        'calories': scale(c100),
        'protein': scale(p100),
        'carbs': scale(cb100),
        'fat': scale(f100),
      };
      entries.add(entry);
      return {'entry': entry};
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    if (deleteStatusCode != null) {
      throw ApiException(statusCode: deleteStatusCode, message: '记录不存在');
    }
    if (failDelete) {
      throw const ApiException(statusCode: 500, message: '删除服务繁忙');
    }
    final id = path.split('/').last;
    deletedMealIds.add(id);
    entries.removeWhere((e) => e['id'] == id);
    return {'ok': true};
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final day = queryParameters?['date'] as String? ?? _today;
    return switch (path) {
      '/api/v1/summary' => summaryJson(day),
      '/api/v1/meals/recent' => {'meals': recentMealsResponse},
      '/api/v1/foods/recents' => {'foods': <Map<String, dynamic>>[]},
      '/api/v1/foods' => {'foods': <Map<String, dynamic>>[]},
      '/api/v1/goals' => {'goals': <String, dynamic>{}},
      '/api/v1/profile' => {'profile': <String, dynamic>{}},
      _ => <String, dynamic>{'date': day, 'today': _today},
    };
  }
}

class _Step05Controller extends BodyTraceController {
  _Step05Controller(_Step05Api api)
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      today: _today,
      selectedDate: _today,
      summary: DailySummary.fromJson(api.summaryJson(_today)),
      recentMealsDate: _today,
    );
  }

  void seed(BodyTraceState Function(BodyTraceState) update) {
    state = update(state);
  }
}

void main() {
  group('MealReusePanel 局部挑拣与整餐原子复制', () {
    const multiMeal = RecentMealSummary(
      date: _yesterday,
      mealType: MealType.lunch,
      label: '午餐',
      itemCount: 2,
      totals: MacroTotals(calories: 406, protein: 35.2, carbs: 59.0, fat: 8.6),
      items: [
        RecentMealItem(
          id: 'r1',
          name: '黑椒鸡胸肉',
          grams: 150,
          calories: 232,
          protein: 31.3,
          carbs: 7.2,
          fat: 8.0,
        ),
        RecentMealItem(
          id: 'r2',
          name: '糙米饭',
          grams: 150,
          calories: 174,
          protein: 3.9,
          carbs: 51.8,
          fat: 0.6,
        ),
      ],
    );

    testWidgets('展开取消勾选部分条目时按快照逐条写入目标餐次，全选走原子 copy', (tester) async {
      final api = _Step05Api()
        ..recentMealsResponse = [
          {
            'date': _yesterday,
            'mealType': 'lunch',
            'label': '午餐',
            'itemCount': 2,
            'totals': {
              'calories': 406,
              'protein': 35.2,
              'carbs': 59.0,
              'fat': 8.6,
            },
            'items': [
              {
                'id': 'r1',
                'name': '黑椒鸡胸肉',
                'grams': 150,
                'calories': 232,
                'protein': 31.3,
                'carbs': 7.2,
                'fat': 8.0,
              },
              {
                'id': 'r2',
                'name': '糙米饭',
                'grams': 150,
                'calories': 174,
                'protein': 3.9,
                'carbs': 51.8,
                'fat': 0.6,
              },
            ],
          },
        ];
      final ctrl = _Step05Controller(api)
        ..seed((s) => s.copyWith(recentMeals: const [multiMeal]));

      var loggedCount = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  MealReusePanel(
                    target: MealType.lunch,
                    onLogged: () => loggedCount++,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand historical meal card and uncheck the 2nd item (糙米饭)
      await tester.tap(find.text('昨天 · 午餐'));
      await tester.pumpAndSettle();
      expect(find.text('勾选需要复用的条目'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reuse_pick_2026-12-08_lunch_1')));
      await tester.pumpAndSettle();
      expect(find.text('复用 1 项'), findsOneWidget);
      expect(find.text('恢复全选'), findsOneWidget);

      // Submit partial selection -> calls POST /api/v1/meals (snapshot), not /meals/copy
      await tester.tap(find.text('复用 1 项'));
      await tester.pumpAndSettle();
      expect(loggedCount, 1);
      expect(api.copiedMeals, isEmpty);
      expect(api.postedMeals, hasLength(1));
      expect(api.postedMeals.single['name'], '黑椒鸡胸肉');
      expect(api.postedMeals.single['grams'], 150);
      expect(api.postedMeals.single['foodId'], isNull);

      // Restore all -> calls atomic POST /api/v1/meals/copy
      await tester.tap(find.text('恢复全选'));
      await tester.pumpAndSettle();
      expect(find.text('复用'), findsOneWidget);
      await tester.tap(find.text('复用'));
      await tester.pumpAndSettle();
      expect(api.copiedMeals, hasLength(1));
    });

    test('部分复用中途失败时保留已写入条数并明确提示避免重复写', () async {
      final api = _Step05Api()..failMealPostAt = 1;
      final ctrl = _Step05Controller(api);
      addTearDown(ctrl.dispose);

      await expectLater(
        ctrl.copyMealItems(
          source: multiMeal,
          targetMealType: MealType.dinner,
          items: multiMeal.items,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, '已写数量', contains('已复用 1/2 项'))
              .having((e) => e.message, '失败条目', contains('糙米饭')),
        ),
      );
      expect(api.postedMeals, hasLength(1));
      expect(ctrl.state.summary!.allEntries, hasLength(1));
    });

    testWidgets('切换同餐次与全部餐次时各卡片展开态按稳定 Key 隔离不串位', (tester) async {
      const breakfastMeal = RecentMealSummary(
        date: _yesterday,
        mealType: MealType.breakfast,
        label: '早餐',
        itemCount: 1,
        totals: MacroTotals(calories: 260, protein: 12, carbs: 30, fat: 9),
        items: [
          RecentMealItem(
            id: 'b1',
            name: '鲜肉生煎包',
            grams: 100,
            calories: 260,
            protein: 12,
            carbs: 30,
            fat: 9,
          ),
        ],
      );
      final api = _Step05Api();
      final ctrl = _Step05Controller(api)
        ..seed((s) => s.copyWith(recentMeals: const [breakfastMeal, multiMeal]));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  MealReusePanel(target: MealType.lunch, onLogged: () {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand 昨天 · 午餐 under 同餐次
      await tester.tap(find.text('昨天 · 午餐'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reuse_pick_2026-12-08_lunch_0')),
        findsOneWidget,
      );

      // Switch to 全部餐次 where 昨天 · 早餐 appears first: breakfast must stay collapsed
      await tester.tap(find.text('全部餐次'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reuse_pick_2026-12-08_breakfast_0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('reuse_pick_2026-12-08_lunch_0')),
        findsOneWidget,
      );
    });

    test('部分复用逐条写入中途切换业务日期时中止剩余写入', () async {
      final gate = Completer<void>();
      final api = _Step05Api()..mealPostGate = gate;
      final ctrl = _Step05Controller(api);
      addTearDown(ctrl.dispose);

      final copying = ctrl.copyMealItems(
        source: multiMeal,
        targetMealType: MealType.dinner,
        items: multiMeal.items,
      );
      await Future<void>.delayed(Duration.zero);
      expect(api.postedMeals, hasLength(1));

      // User switches date while 1st item is still in flight
      final switching = ctrl.selectDate(_yesterday);
      gate.complete();
      await Future.wait([copying, switching]);

      // 2nd item must NOT be posted after switching away from original date
      expect(api.postedMeals, hasLength(1));
      expect(ctrl.state.mealCopyBusy, isFalse);
    });
  });

  group('MealDetailScreen 真实贴纸、移至其他餐次与温和营养提示', () {
    const lunchEntry = MealEntry(
      id: 'entry-lunch-1',
      date: _today,
      mealType: MealType.lunch,
      foodId: 'f-salad',
      name: '鸡胸肉蔬菜沙拉',
      grams: 280,
      calories: 484.4,
      protein: 42.0,
      carbs: 28.6,
      fat: 14.3,
    );

    test('buildMealNutritionTip 温和中性且不含工程术语', () {
      final tips = [
        buildMealNutritionTip(lunchEntry, goalCalories: 2000, isToday: true),
        buildMealNutritionTip(
          const MealEntry(
            id: 'w',
            date: _yesterday,
            mealType: MealType.snack,
            name: '白水',
            grams: 250,
            calories: 0,
            protein: 0,
            carbs: 0,
            fat: 0,
          ),
          goalCalories: 2000,
          isToday: false,
        ),
        buildMealNutritionTip(
          const MealEntry(
            id: 'r',
            date: _today,
            mealType: MealType.lunch,
            name: '米饭',
            grams: 200,
            calories: 232,
            protein: 5.2,
            carbs: 51.8,
            fat: 0.6,
          ),
          goalCalories: 2000,
          isToday: true,
        ),
      ];
      for (final tip in tips) {
        expect(tip, isNotEmpty);
        expect(tip, isNot(contains('快照')));
        expect(tip, isNot(contains('折算')));
        expect(tip, isNot(contains('原条目')));
        expect(tip, isNot(contains('基准')));
      }
      expect(tips.first, contains('蛋白质供能占比'));
      expect(tips.first, contains('今日热量目标'));
    });

    testWidgets('该餐有实拍餐照时优先展示真实贴纸，重塑 6 宫格并可将午餐移至晚餐', (tester) async {
      final api = _Step05Api();
      api.entries.add({
        'id': lunchEntry.id,
        'date': lunchEntry.date,
        'mealType': 'lunch',
        'foodId': lunchEntry.foodId,
        'name': lunchEntry.name,
        'grams': lunchEntry.grams,
        'calories': lunchEntry.calories,
        'protein': lunchEntry.protein,
        'carbs': lunchEntry.carbs,
        'fat': lunchEntry.fat,
      });
      const mealPhoto = MealPhoto(
        id: 'photo-1',
        date: _today,
        mealType: MealType.lunch,
        url: '',
        thumbUrl: '',
        width: 512,
        height: 512,
        position: 0,
      );
      final ctrl = _Step05Controller(api)
        ..seed(
          (s) => s.copyWith(
            demoPhotoBytes: {'photo-1': _pngBytes},
            summary: DailySummary(
              date: _today,
              totals: const MacroTotals(
                calories: 484.4,
                protein: 42.0,
                carbs: 28.6,
                fat: 14.3,
              ),
              goals: const MacroTotals(
                calories: 2000,
                protein: 120,
                carbs: 220,
                fat: 65,
              ),
              byMeal: const [
                MealGroup(
                  mealType: MealType.breakfast,
                  label: '早餐',
                  entries: [],
                  photos: [],
                ),
                MealGroup(
                  mealType: MealType.lunch,
                  label: '午餐',
                  entries: [lunchEntry],
                  photos: [mealPhoto],
                ),
                MealGroup(
                  mealType: MealType.dinner,
                  label: '晚餐',
                  entries: [],
                  photos: [],
                ),
                MealGroup(
                  mealType: MealType.snack,
                  label: '加餐',
                  entries: [],
                  photos: [],
                ),
              ],
            ),
          ),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MealDetailScreen(initialEntry: lunchEntry),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Shows real meal photo sticker hero instead of static meal sticker
      expect(find.byKey(const ValueKey('meal_detail_photo_hero')), findsOneWidget);
      expect(find.text('实拍餐照贴纸 · 轻点看大图'), findsOneWidget);

      // Redesigned 6-cell open-air grid & gentle tips
      expect(find.text('占今日热量目标'), findsOneWidget);
      expect(find.text('24.2%'), findsOneWidget);
      expect(find.text('蛋白供能比'), findsOneWidget);
      expect(find.text('34.7%'), findsOneWidget);
      expect(find.text('每 100g 热量'), findsOneWidget);
      expect(find.text('173 kcal'), findsOneWidget);
      expect(find.text('餐次归属'), findsNothing);
      expect(find.text('记录方式'), findsNothing);
      expect(find.textContaining('快照'), findsNothing);

      // Tap photo hero -> opens viewer, then close viewer
      await tester.tap(find.byKey(const ValueKey('meal_detail_photo_hero')));
      await tester.pumpAndSettle();
      expect(find.text('午餐餐照'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      // Open More sheet -> move to 晚餐
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('移至其他餐次'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('move_meal_dinner')));
      await tester.pumpAndSettle();

      expect(api.postedMeals, hasLength(1));
      expect(api.postedMeals.single['mealType'], 'dinner');
      expect(api.deletedMealIds, [lunchEntry.id]);
      expect(find.text('已移至晚餐'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('meal_detail_meal_pill')),
          matching: find.text('晚餐'),
        ),
        findsOneWidget,
      );
      expect(ctrl.state.summary!.allEntries.single.mealType, MealType.dinner);
    });

    testWidgets('换餐次写入成功但删除原条目失败时给出明确防双写提示', (tester) async {
      final api = _Step05Api()..failDelete = true;
      api.entries.add({
        'id': lunchEntry.id,
        'date': lunchEntry.date,
        'mealType': 'lunch',
        'foodId': lunchEntry.foodId,
        'name': lunchEntry.name,
        'grams': lunchEntry.grams,
        'calories': lunchEntry.calories,
        'protein': lunchEntry.protein,
        'carbs': lunchEntry.carbs,
        'fat': lunchEntry.fat,
      });
      final ctrl = _Step05Controller(api)
        ..seed(
          (s) => s.copyWith(summary: DailySummary.fromJson(api.summaryJson(_today))),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MealDetailScreen(initialEntry: lunchEntry),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('move_meal_dinner')));
      await tester.pumpAndSettle();

      expect(api.postedMeals, hasLength(1));
      expect(api.deletedMealIds, isEmpty);
      expect(find.textContaining('避免重复'), findsOneWidget);
    });

    test('换餐次删除原条目遇到 404 时视作已移除，不误报防双写异常', () async {
      final api = _Step05Api()..deleteStatusCode = 404;
      api.entries.add({
        'id': lunchEntry.id,
        'date': lunchEntry.date,
        'mealType': 'lunch',
        'foodId': lunchEntry.foodId,
        'name': lunchEntry.name,
        'grams': lunchEntry.grams,
        'calories': lunchEntry.calories,
        'protein': lunchEntry.protein,
        'carbs': lunchEntry.carbs,
        'fat': lunchEntry.fat,
      });
      final ctrl = _Step05Controller(api)
        ..seed(
          (s) => s.copyWith(summary: DailySummary.fromJson(api.summaryJson(_today))),
        );
      addTearDown(ctrl.dispose);

      final moved = await ctrl.moveMealEntry(
        entry: lunchEntry,
        targetMealType: MealType.dinner,
      );
      expect(moved.mealType, MealType.dinner);
      expect(api.postedMeals, hasLength(1));
    });

    testWidgets('360×800 窄屏与 1.3x 大字号下食物库管理页与餐食详情页均零溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ctrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const FoodLibraryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('我的食物库'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final detailCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => detailCtrl),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const MealDetailScreen(initialEntry: lunchEntry),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('鸡胸肉蔬菜沙拉'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
