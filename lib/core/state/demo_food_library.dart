part of 'app_state.dart';

final _demoFoods = <FoodItem>[
  for (final (id, name, kcal, protein, carbs, fat, serving, favorite) in const [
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
]..sort(_compareFoods);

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
