import '../config/app_config.dart';
import '../models/meal_models.dart';

enum MealReuseFilter { same, all }

List<RecentMealSummary> filterReusableMeals(
  Iterable<RecentMealSummary> recentMeals,
  String targetDate,
  MealType targetMealType,
  MealReuseFilter filter,
) {
  final firstDate = BizDate.shift(targetDate, -13);
  final matches = recentMeals.where((meal) {
    if (meal.date.compareTo(firstDate) < 0 ||
        meal.date.compareTo(targetDate) > 0) {
      return false;
    }
    final sameType = meal.mealType == targetMealType;
    if (sameType && meal.date == targetDate) return false;
    return filter == MealReuseFilter.all || sameType;
  }).toList();
  return matches..sort((a, b) {
    final order = b.date.compareTo(a.date);
    return order == 0 ? a.mealType.index.compareTo(b.mealType.index) : order;
  });
}

RecentMealSummary? findLatestSameMeal(
  Iterable<RecentMealSummary> recentMeals,
  String targetDate,
  MealType mealType,
) => filterReusableMeals(
  recentMeals,
  targetDate,
  mealType,
  MealReuseFilter.same,
).firstOrNull;

String formatRelativeMealDate(String date, String today) {
  if (date == today) return '今天';
  if (date == BizDate.shift(today, -1)) return '昨天';
  if (date == BizDate.shift(today, -2)) return '前天';
  return BizDate.displayHeader(date);
}

String formatQuickReuseTitle(RecentMealSummary source, String today) {
  final date = source.date;
  if (date.compareTo(BizDate.shift(today, -2)) >= 0 &&
      date.compareTo(today) <= 0) {
    return '复用${formatRelativeMealDate(date, today)}${source.mealType.label}';
  }
  return '复用 ${BizDate.displayMonthDay(date)} ${source.mealType.label}';
}

String summarizeMealItems(List<RecentMealItem> items, [int maxNames = 3]) {
  final names = items
      .take(maxNames)
      .map((item) {
        final grams = item.grams;
        final text = grams == grams.truncateToDouble()
            ? grams.toStringAsFixed(0)
            : grams.toString();
        return '${item.name} ${text}g';
      })
      .join(' · ');
  return items.length > maxNames ? '$names 等 ${items.length} 项' : names;
}
