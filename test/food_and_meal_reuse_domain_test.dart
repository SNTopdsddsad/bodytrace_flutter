import 'package:bodytrace_flutter/core/domain/meal_reuse_helper.dart';
import 'package:bodytrace_flutter/core/domain/reference_food_helper.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/repositories/bodytrace_repository.dart';
import 'package:flutter_test/flutter_test.dart';

RecentMealSummary _meal(String date, MealType type) => RecentMealSummary(
  date: date,
  mealType: type,
  label: type.label,
  itemCount: 1,
  totals: MacroTotals.zero,
  items: const [],
);

const _foodJson = <String, dynamic>{
  'id': 'food',
  'name': '鸡蛋',
  'brand': '中国食物成分表 · 08',
  'calories': 156,
  'protein': 12.8,
  'carbs': 0,
  'fat': 11.1,
  'servingGrams': 50,
  'isFavorite': true,
};

void main() {
  test('官方条目保留未知营养、英文、膳食纤维和可食部，转存时才补零', () {
    final ref = ReferenceFoodItem.fromJson({
      'id': 8,
      'foodCode': '08',
      'name': '鸡蛋',
      'category': '蛋类',
      'calories': 156,
      'protein': 12.8,
      'carbs': null,
      'fat': 11.1,
      'englishName': 'Egg',
      'dietaryFiber': 0,
      'edible': 88,
    });
    expect(ref.englishName, 'Egg');
    expect(ref.dietaryFiber, 0);
    expect(ref.edible, 88);
    expect(ref.carbs, isNull);
    expect(referenceFoodValues(ref).toJson(), {
      'name': '鸡蛋',
      'brand': '中国食物成分表 · 08',
      'calories': 156,
      'protein': 12.8,
      'carbs': 0,
      'fat': 11.1,
      'servingGrams': 100,
    });
    final missing = ReferenceFoodItem.fromJson({
      'id': 1,
      'name': '样例',
      'foodCode': '0',
    });
    expect([
      missing.edible,
      missing.dietaryFiber,
      missing.englishName,
      missing.calories,
    ], everyElement(isNull));
    expect(referenceFoodValues(missing).calories, 0);
  });

  test('官方副本判重核对名称、品牌及全部四项营养，保留用户份量与收藏', () {
    const ref = ReferenceFoodItem(
      id: 8,
      foodCode: '08',
      name: '鸡蛋',
      category: '蛋类',
      calories: 156,
      protein: 12.8,
      fat: 11.1,
    );
    for (final change in [
      {'name': '蛋'},
      {'brand': '其他来源'},
      {'calories': 156.01},
      {'protein': 12.801},
      {'carbs': 0.00001},
      {'fat': 11.1001},
    ]) {
      final different = FoodItem.fromJson({..._foodJson, ...change});
      expect(findReferenceCopy([different], ref), isNull, reason: '$change');
    }
    final matching = FoodItem.fromJson({..._foodJson, 'fat': 11.1000005});
    expect(findReferenceCopy([matching], ref), same(matching));
  });

  test('新建载荷清理文本、补全营养，验证有限数字和边界', () {
    expect(
      const FoodCreatePayload(name: ' 牛奶 ', brand: '  ', calories: 0).toJson(),
      {
        'name': '牛奶',
        'brand': null,
        'calories': 0,
        'protein': 0,
        'carbs': 0,
        'fat': 0,
        'servingGrams': null,
      },
    );
    expect(
      const FoodCreatePayload(
        name: '边界',
        calories: 2000,
        protein: 200,
        carbs: 200,
        fat: 200,
        servingGrams: 5000,
      ).toJson()['servingGrams'],
      5000,
    );
    for (final invalid in [
      const FoodCreatePayload(name: ' ', calories: 50),
      FoodCreatePayload(name: '蛋' * 101, calories: 50),
      FoodCreatePayload(name: '蛋', brand: '牌' * 51, calories: 50),
      const FoodCreatePayload(name: '蛋', calories: -1),
      const FoodCreatePayload(name: '蛋', calories: 2000.1),
      const FoodCreatePayload(name: '蛋', calories: double.nan),
      const FoodCreatePayload(name: '蛋', calories: 1, protein: 201),
      const FoodCreatePayload(name: '蛋', calories: 1, carbs: double.infinity),
      const FoodCreatePayload(name: '蛋', calories: 1, fat: -0.01),
      const FoodCreatePayload(name: '蛋', calories: 1, servingGrams: 0.9),
      const FoodCreatePayload(name: '蛋', calories: 1, servingGrams: 5001),
    ]) {
      expect(invalid.toJson, throwsFormatException);
    }
  });

  test('局部 PATCH 区分未修改、零、false 和主动清空', () {
    expect(const FoodPatchPayload(isFavorite: false).toJson(), {
      'isFavorite': false,
    });
    expect(const FoodPatchPayload(protein: 0).toJson(), {'protein': 0});
    expect(const FoodPatchPayload().toJson(), isEmpty);
    final original = FoodItem.fromJson(_foodJson);
    const edit = FoodCreatePayload(
      name: ' 鸡蛋 ',
      calories: 156,
      protein: 12.8,
      fat: 11.1,
      carbs: 0,
      brand: ' ',
    );
    expect(FoodPatchPayload.changes(original, edit).toJson(), {
      'brand': null,
      'servingGrams': null,
    });
  });

  test('近 14 天按日期倒序和餐序排序，全部允许同日其他餐并排除目标', () {
    final target = _meal('2027-01-02', MealType.lunch);
    final earliest = _meal('2026-12-20', MealType.lunch);
    final yesterday = _meal('2027-01-01', MealType.lunch);
    final breakfast = _meal('2027-01-02', MealType.breakfast);
    final dinner = _meal('2027-01-02', MealType.dinner);
    final snack = _meal('2027-01-02', MealType.snack);
    final meals = [
      earliest,
      snack,
      target,
      yesterday,
      dinner,
      breakfast,
      _meal('2026-12-19', MealType.lunch),
      _meal('2027-01-03', MealType.breakfast),
    ];
    expect(
      filterReusableMeals(
        meals,
        target.date,
        target.mealType,
        MealReuseFilter.same,
      ),
      [yesterday, earliest],
    );
    expect(
      filterReusableMeals(
        meals,
        target.date,
        target.mealType,
        MealReuseFilter.all,
      ),
      [breakfast, dinner, snack, yesterday, earliest],
    );
    expect(
      findLatestSameMeal(meals, target.date, target.mealType),
      same(yesterday),
    );
    expect(findLatestSameMeal([], target.date, target.mealType), isNull);
  });

  test('相对日期以业务今天为基准，可跨月、跨年、闰日', () {
    const today = '2027-01-01';
    expect(formatRelativeMealDate(today, today), '今天');
    expect(formatRelativeMealDate('2026-12-31', today), '昨天');
    expect(formatRelativeMealDate('2026-12-30', today), '前天');
    expect(formatRelativeMealDate('2026-12-29', today), '12月29日 · 周二');
    expect(
      formatQuickReuseTitle(_meal('2026-12-31', MealType.lunch), today),
      '复用昨天午餐',
    );
    expect(
      formatQuickReuseTitle(_meal('2026-12-29', MealType.snack), today),
      '复用 12月29日 加餐',
    );
    expect(formatRelativeMealDate('2024-02-29', '2024-03-01'), '昨天');
  });

  test('解析完整快照并保留 foodId 为空的已删除食物，摘要展示前三项及完整克数', () {
    final result = RecentMealSummary.fromJson({
      'date': '2026-12-01',
      'mealType': 'lunch',
      'items': [
        {
          'id': 'm1',
          'foodId': null,
          'name': '鱼',
          'grams': 80.25,
          'calories': 90,
          'protein': 12,
          'carbs': 1.4,
          'fat': 3.5,
        },
        {'id': 'm2', 'foodId': 's2', 'name': '米饭', 'grams': 100},
        {'id': 'm3', 'name': '苹果', 'grams': 60.5},
        {'id': 'm4', 'name': '奶', 'grams': 120},
      ],
    });
    final item = result.items.first;
    expect(result.itemCount, 4);
    expect(result.itemNames, ['鱼', '米饭', '苹果', '奶']);
    expect(
      [
        item.id,
        item.foodId,
        item.grams,
        item.calories,
        item.protein,
        item.carbs,
        item.fat,
      ],
      ['m1', null, 80.25, 90, 12, 1.4, 3.5],
    );
    expect(result.items[1].foodId, 's2');
    expect(
      summarizeMealItems(result.items),
      '鱼 80.25g · 米饭 100g · 苹果 60.5g 等 4 项',
    );
    expect(summarizeMealItems([]), '');
  });

  test('CRUD 使用后端 food 包装，收藏请求只发一个字段', () async {
    final client = _FoodClient();
    final repo = BodyTraceRepository(client);
    final created = await repo.createFood(
      const FoodCreatePayload(name: '鸡蛋', calories: 156),
    );
    final updated = await repo.updateFood(
      created.id,
      const FoodPatchPayload(isFavorite: false),
    );
    await repo.deleteFood(updated.id);
    expect(client.calls, [
      'POST /api/v1/foods',
      'PATCH /api/v1/foods/food',
      'DELETE /api/v1/foods/food',
    ]);
    expect(created.calories, 156);
    expect(updated.isFavorite, isFalse);
    expect(client.patchData, {'isFavorite': false});
  });
}

class _FoodClient extends Fake implements BodyTraceApiClient {
  final calls = <String>[];
  Object? patchData;

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add('POST $path');
    return {'food': _foodJson};
  }

  @override
  Future<dynamic> patch(String path, {Object? data}) async {
    calls.add('PATCH $path');
    patchData = data;
    return {
      'food': {..._foodJson, 'isFavorite': false},
    };
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    calls.add('DELETE $path');
    return {'ok': true};
  }
}
