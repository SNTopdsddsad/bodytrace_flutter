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
  ApiException? lostMealResponse;
  final summaryReads = <String>[];
  Completer<dynamic>? pendingSearch;
  Completer<dynamic>? pendingCatalogLoad;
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
        } else if (pendingCatalogLoad != null) {
          return pendingCatalogLoad!.future;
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
        summaryReads.add(queryParameters!['date'] as String);
        return {
          'date': queryParameters['date'],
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
    if (lostMealResponse case final error?) throw error;
    return {'entry': entry};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    expect(path, '/api/v1/records');
    meals.clear();
    return {'ok': true, 'cleared': <String, dynamic>{}};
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

  for (final (label, submit, error) in [
    ('个人食物', logRice, const ApiException(code: 'TIMEOUT', message: '超时')),
    ('官方转存', logEgg, const ApiException(statusCode: 503, message: '服务不可用')),
    (
      '手动快照',
      () => controller.logQuickSnapshotMeal(
        mealType: MealType.lunch,
        name: '米饭',
        grams: 100,
        caloriesPer100g: 116,
        proteinPer100g: 2.6,
        carbsPer100g: 25.9,
        fatPer100g: 0.3,
      ),
      const ApiException(code: 'CONNECTION_ERROR', message: '连接中断'),
    ),
  ]) {
    test('$label 已写入但响应丢失时，只读取目标日记供核对', () async {
      api.lostMealResponse = error;
      await expectLater(
        submit(),
        throwsA(
          isA<MealSaveUnconfirmed>()
              .having((e) => e.message, '目标日期', contains(date))
              .having((e) => e.message, '目标餐次', contains('午餐')),
        ),
      );
      expect(api.meals, hasLength(1));
      expect(api.summaryReads, [date]);
      expect(controller.state.summary!.allEntries.single.id, 'entry-0');
    });
  }

  test('记餐被服务端明确拒绝时保留失败原因', () async {
    api.rejectMeal = true;
    await expectLater(
      logRice(),
      throwsA(isA<ApiException>().having((e) => e.statusCode, '状态码', 400)),
    );
    expect(api.summaryReads, isEmpty);
    expect(api.meals, isEmpty);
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
    expect(api.searchesByName, 2);
    expect(api.creates, 0);
    expect(api.meals.single['foodId'], 'web-id');
    expect(api.meals.single['grams'], 125.5);
  });

  test('Web 修改已缓存副本的营养后，下一餐使用新建的官方副本', () async {
    await logEgg();
    api.catalog.single['calories'] = 99;
    await logEgg();

    expect(api.meals.map((entry) => entry['foodId']), ['id-1', 'id-2']);
    expect(api.catalog.map((food) => food['calories']), [99, 156]);
  });

  test('Web 删除已缓存的副本并重新转存后，下一餐复用服务端的新编号', () async {
    await logEgg();
    final deleted = api.catalog.removeLast();
    api.catalog.add({...deleted, 'id': 'web-replacement'});
    await logEgg();

    expect(api.meals.map((entry) => entry['foodId']), [
      'id-1',
      'web-replacement',
    ]);
    expect(api.creates, 1);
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

  test('refreshAll 完成后低优先级异步预热个人食物库且不阻塞主刷新', () async {
    api.catalog.addAll([
      {'id': 'f1', 'name': '鸡胸肉', 'calories': 133},
      {'id': 'f2', 'name': '燕麦片', 'calories': 377},
    ]);
    api.pendingCatalogLoad = Completer<dynamic>();
    expect(controller.state.foodsLoaded, isFalse);

    // refreshAll completes immediately without waiting for slow /api/v1/foods prewarm
    await controller.refreshAll();
    expect(controller.state.busy, isFalse);
    expect(controller.state.foodsLoaded, isFalse);

    api.pendingCatalogLoad!.complete({'foods': [...api.catalog]});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.foodsLoaded, isTrue);
    expect(controller.state.foods, hasLength(2));
  });
}
