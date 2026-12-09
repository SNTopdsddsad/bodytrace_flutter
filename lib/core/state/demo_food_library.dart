/// 演示模式（Demo Mode）个人食物库、权威标准参考食物样例、空日摘要构造与近 14 天历史餐次聚合。
part of 'app_state.dart';

/// 离线演示模式预置的只读个人食物库条目（已按收藏优先及名称排序，防止外部原地修改污染全局样例）。
final List<FoodItem> _demoFoods = List<FoodItem>.unmodifiable(
  <FoodItem>[
    for (final (
          id,
          name,
          kcal,
          protein,
          carbs,
          fat,
          serving,
          favorite,
        )
        in const [
          ('bun', '鲜肉生煎包', 267.0, 12.7, 32.0, 9.8, 120.0, true),
          ('salad', '鸡胸肉蔬菜沙拉', 173.0, 15.0, 10.2, 5.1, 280.0, true),
          ('salmon', '炙烤三文鱼配青柠', 280.0, 21.3, 10.9, 12.0, 220.0, false),
          ('milk', '纯牛奶', 65.0, 3.2, 4.8, 3.6, 250.0, true),
          ('rice', '米饭', 116.0, 2.6, 25.9, 0.3, 150.0, false),
          ('apple', '苹果', 53.0, 0.4, 13.7, 0.2, 180.0, false),
          ('egg', '水煮鸡蛋', 144.0, 13.3, 2.8, 8.8, 50.0, false),
          ('oats', '原味燕麦片', 377.0, 15.0, 62.0, 7.0, 40.0, false),
        ])
      FoodItem(
        id: id,
        name: name,
        calories: kcal,
        protein: protein,
        carbs: carbs,
        fat: fat,
        servingGrams: serving,
        isFavorite: favorite,
      ),
  ]..sort(_compareFoods),
);

/// 离线演示模式内置的标准食物成分表搜索候选集。
const _demoReferenceFoods = [
  ReferenceFoodItem(
    id: 810,
    foodCode: '08-1-101',
    name: '鸡蛋（红皮）',
    category: '蛋类及制品',
    calories: 156,
    protein: 12.8,
    carbs: 2.4,
    fat: 11.1,
    dietaryFiber: 0,
    edible: 88,
  ),
  ReferenceFoodItem(
    id: 2,
    foodCode: 'DEMO-02',
    name: '鸡蛋（白皮）',
    category: '蛋类及制品',
    calories: 138,
    protein: 12.7,
    carbs: 1.5,
    fat: 9,
    edible: 87,
  ),
  ReferenceFoodItem(
    id: 3,
    foodCode: 'DEMO-03',
    name: '苹果',
    category: '水果类',
    calories: 53,
    protein: 0.4,
    carbs: 13.7,
    fat: 0.2,
    edible: 86,
  ),
  ReferenceFoodItem(
    id: 4,
    foodCode: 'DEMO-04',
    name: '燕麦片',
    category: '谷类',
    calories: 377,
    protein: 15,
    carbs: 62,
    fat: 7,
    edible: 100,
  ),
  ReferenceFoodItem(id: 5, foodCode: 'DEMO-05', name: '混合菌菇', category: '菌藻类'),
];

/// 构造指定业务日期 [date] 下含四餐空列表与当前每日目标的空白饮食摘要。
DailySummary _emptyMealSummary(String date, DailyGoals goals) => DailySummary(
  date: date,
  totals: MacroTotals.zero,
  goals: MacroTotals.fromJson(goals.toPutJson()),
  byMeal: [
    for (final type in MealType.values)
      MealGroup(
        mealType: type,
        label: type.label,
        entries: const [],
        photos: const [],
        version: _demoMealVersion(const [], const []),
      ),
  ],
);

/// 从演示模式多日饮食映射 [days] 中聚合以 [date] 为终点的近 14 天可复用历史餐次摘要。
List<RecentMealSummary> _demoMealHistory(
  String date,
  Map<String, DailySummary> days,
  List<FoodItem> foods,
) {
  final first = BizDate.shift(date, -13);
  final dates =
      days.keys
          .where((d) => d.compareTo(first) >= 0 && d.compareTo(date) <= 0)
          .toList()
        ..sort((a, b) => b.compareTo(a));
  final foodIds = foods.map((food) => food.id).toSet();
  return [
    for (final d in dates)
      for (final group in days[d]!.byMeal)
        if (group.entries.isNotEmpty)
          RecentMealSummary(
            date: d,
            mealType: group.mealType,
            label: group.label,
            itemCount: group.entries.length,
            totals: MacroTotals(
              calories: group.totalCalories,
              protein: group.entries.fold(0.0, (s, e) => s + e.protein),
              carbs: group.entries.fold(0.0, (s, e) => s + e.carbs),
              fat: group.entries.fold(0.0, (s, e) => s + e.fat),
            ),
            items: [
              for (final e in group.entries)
                RecentMealItem(
                  id: e.id,
                  // 若关联食物已从个人库删除则自动抹除 foodId，与后端外键置空语义一致。
                  foodId: foodIds.contains(e.foodId) ? e.foodId : null,
                  name: e.name,
                  grams: e.grams,
                  calories: e.calories,
                  protein: e.protein,
                  carbs: e.carbs,
                  fat: e.fat,
                ),
            ],
          ),
  ];
}
