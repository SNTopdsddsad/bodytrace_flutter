import '../models/meal_models.dart';

FoodCreatePayload referenceFoodValues(ReferenceFoodItem ref) =>
    FoodCreatePayload(
      name: ref.name,
      brand: '中国食物成分表 · ${ref.foodCode}',
      calories: ref.calories ?? 0,
      protein: ref.protein ?? 0,
      carbs: ref.carbs ?? 0,
      fat: ref.fat ?? 0,
      servingGrams: 100,
    );

FoodItem? findReferenceCopy(Iterable<FoodItem> foods, ReferenceFoodItem ref) {
  final values = referenceFoodValues(ref);
  bool matches(double a, double b) => (a - b).abs() <= 1e-6;
  for (final food in foods) {
    if (food.name == values.name &&
        food.brand == values.brand &&
        matches(food.calories, values.calories) &&
        matches(food.protein, values.protein) &&
        matches(food.carbs, values.carbs) &&
        matches(food.fat, values.fat)) {
      return food;
    }
  }
  return null;
}
