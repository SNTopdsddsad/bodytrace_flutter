import 'dart:async';

import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

const date = '2026-12-03';
const reference = ReferenceFoodItem(
  id: 1,
  foodCode: '08-1',
  name: '鸡蛋',
  category: '蛋类',
  calories: 156,
);

class _Api extends BodyTraceApiClient {
  _Api() : super(baseUrl: 'https://example.test');
  final catalog = <Map<String, dynamic>>[];
  final meals = <Map<String, dynamic>>[];
  int creates = 0;
  int searchesByName = 0;
  bool rejectMeal = false;
  Completer<dynamic>? pendingSearch;
  Completer<dynamic>? pendingHistory;
  Completer<void>? pendingMeal;
  final historyReads = <String>[];
  List<Map<String, dynamic>> historyAfterWrite = [];

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    switch (path) {
      case '/api/v1/foods':
        if (queryParameters?['q'] != null) {
          searchesByName++;
          if (pendingSearch != null) return pendingSearch!.future;
        }
        return {
          'foods': [...catalog],
        };
      case '/api/v1/foods/recents':
        return {'foods': meals.isEmpty ? [] : catalog};
      case '/api/v1/meals/recent':
        expect(queryParameters?['days'], 14);
        historyReads.add(queryParameters!['date'] as String);
        if (queryParameters['date'] == date && pendingHistory != null) {
          return pendingHistory!.future;
        }
        return {'meals': meals.isEmpty ? [] : historyAfterWrite};
      case '/api/v1/summary':
        return {
          'date': queryParameters!['date'],
          'byMeal': [
            {
              'mealType': 'lunch',
              'entries': meals
                  .where((e) => e['date'] == queryParameters['date'])
                  .toList(),
            },
          ],
        };
      case '/api/v1/goals':
        return {'goals': <String, dynamic>{}};
      case '/api/v1/profile':
        return {'profile': <String, dynamic>{}};
      default:
        return {'date': queryParameters?['date'], 'today': date};
    }
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/sign-out') return {};
    final json = data! as Map<String, dynamic>;
    if (path == '/api/v1/foods') {
      creates++;
      final item = {'id': 'id-$creates', ...json};
      catalog.add(item);
      return {'food': item};
    }
    expect(path, '/api/v1/meals');
    if (pendingMeal != null) await pendingMeal!.future;
    if (rejectMeal) throw const ApiException(statusCode: 400, message: '记餐被拒绝');
    final entry = {'id': 'entry-${meals.length}', 'name': '鸡蛋', ...json};
    meals.add(entry);
    return {'entry': entry};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    expect(path, '/api/v1/records');
    meals.clear();
    return {'cleared': <String, dynamic>{}};
  }
}

class _Controller extends BodyTraceController {
  _Controller(_Api api)
    : super(
        secureStore: MemoryKeyValueStore(),
        prefs: AppPreferences(null),
        apiClient: api,
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      today: date,
      selectedDate: date,
    );
  }
  void setFuture() => state = state.copyWith(selectedDate: '2026-12-04');
}

void main() {
  late _Api api;
  late _Controller controller;
  setUp(() {
    api = _Api();
    controller = _Controller(api);
    addTearDown(controller.dispose);
  });
  Future<void> logEgg() => controller.logReferenceFood(
    reference: reference,
    mealType: MealType.lunch,
    grams: 125.5,
  );
  Future<void> logRice() => controller.logMealFromFood(
    food: const FoodItem(
      id: 'rice',
      name: '米饭',
      calories: 116,
      protein: 2.6,
      carbs: 25.9,
      fat: 0.3,
    ),
    mealType: MealType.lunch,
    grams: 100,
  );

  test('查库记餐返回时已切走又回到原日，保留已写入的一餐', () async {
    api.pendingMeal = Completer<void>();
    final writing = logRice();
    await controller.selectDate('2026-12-02');
    await controller.selectDate(date);
    expect(controller.state.summary!.allEntries, isEmpty);
    api.pendingMeal!.complete();
    await writing;
    expect(controller.state.selectedDate, date);
    expect(controller.state.summary!.allEntries.single.foodId, 'rice');
    expect(api.meals, hasLength(1));
  });

  for (final (sourceDay, insideWindow) in [
    ('2026-11-20', true),
    ('2026-11-19', false),
  ]) {
    test('切到 12 月 3 日后收到 $sourceDay 的记餐结果，按 14 天窗口刷新历史', () async {
      await controller.selectDate(sourceDay);
      api.pendingMeal = Completer<void>();
      final writing = logRice();
      await controller.selectDate(date);
      final before = api.historyReads.length;
      api.historyAfterWrite = [
        {
          'date': sourceDay,
          'mealType': 'lunch',
          'itemCount': 1,
          'items': [
            {'id': 'row', 'foodId': 'rice', 'name': '米饭', 'grams': 100},
          ],
        },
      ];
      api.pendingMeal!.complete();
      await writing;
      expect(controller.state.summary!.date, date);
      expect(controller.state.summary!.allEntries, isEmpty);
      expect(controller.state.recentFoods.single.id, 'rice');
      expect(api.historyReads.skip(before), insideWindow ? [date] : isEmpty);
      if (insideWindow) {
        expect(controller.state.recentMeals.single.date, sourceDay);
      } else {
        expect(controller.state.recentMeals, isEmpty);
      }
    });
  }

  test('服务端已有副本时只记餐，局部失败后保留本地副本与原食物编号', () async {
    await controller.loadFoods();
    api.catalog.add({
      'id': 'web-id',
      'name': '鸡蛋',
      'brand': '中国食物成分表 · 08-1',
      'calories': 156,
    });
    api.rejectMeal = true;
    await expectLater(
      logEgg(),
      throwsA(
        isA<ApiException>().having((e) => e.message, '说明', contains('已转存')),
      ),
    );
    expect(controller.state.foods.single.id, 'web-id');
    api.rejectMeal = false;
    await logEgg();
    expect(api.searchesByName, 1);
    expect(api.creates, 0);
    expect(api.meals.single['foodId'], 'web-id');
    expect(api.meals.single['grams'], 125.5);
  });

  test('首次转存后记餐失败，重试不会再建食物；清空历史保留库', () async {
    api.rejectMeal = true;
    await expectLater(logEgg(), throwsA(isA<ApiException>()));
    expect(controller.state.foods.single.servingGrams, 100);
    expect(api.creates, 1);
    api.rejectMeal = false;
    await logEgg();
    expect(api.creates, 1);
    expect(controller.state.recentFoods, hasLength(1));
    await controller.clearAllRecords();
    expect(controller.state.foods.single.id, 'id-1');
    expect(controller.state.recentFoods, isEmpty);
    expect(controller.state.recentMeals, isEmpty);
    expect(controller.state.uncertainMealCopy, isNull);
  });

  test('并发转存不重复，切账号后旧搜索不能继续写', () async {
    api.pendingSearch = Completer();
    final first = logEgg();
    await expectLater(logEgg(), throwsA(isA<ApiException>()));
    await controller.signOut();
    api.pendingSearch!.complete({'foods': []});
    await expectLater(first, throwsA(isA<ApiException>()));
    expect(api.creates, 0);
    expect(api.meals, isEmpty);
    expect(controller.state.foodsLoaded, isFalse);
    expect(controller.state.foodWriteBusy, isFalse);
  });

  test('旧日期的历史返回不会覆盖新日期', () async {
    api.pendingHistory = Completer();
    final first = controller.loadRecentMeals();
    await controller.selectDate('2026-12-02');
    api.pendingHistory!.complete({
      'meals': [
        {'date': date, 'mealType': 'lunch'},
      ],
    });
    await first;
    expect(controller.state.recentMealsDate, '2026-12-02');
    expect(controller.state.recentMeals, isEmpty);
  });

  test('未来日期可管理食物，不能以参考库或个人库记餐', () async {
    controller.setFuture();
    final food = await controller.createFood(
      const FoodCreatePayload(name: '米饭', calories: 116),
    );
    await expectLater(
      controller.logMealFromFood(
        food: food,
        mealType: MealType.lunch,
        grams: 100,
      ),
      throwsA(isA<ApiException>()),
    );
    await expectLater(logEgg(), throwsA(isA<ApiException>()));
    expect(api.creates, 1);
    expect(api.meals, isEmpty);
  });
}
