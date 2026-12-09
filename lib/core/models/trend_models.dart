import 'meal_models.dart';

class TrendPoint {
  const TrendPoint(
    this.date,
    this.totals,
    this.hasMealEntries,
    this.goalCalories,
  );
  final String date;
  final MacroTotals totals;
  final bool hasMealEntries;
  final double goalCalories;

  /// Whether this day has meal entries and exceeds [goalCalories] (`> 100%`).
  bool get isOverGoal =>
      hasMealEntries && goalCalories > 0 && totals.calories > goalCalories;

  /// Whether this day has meal entries below the minimum completion threshold
  /// (`< 70%` of [goalCalories], e.g., a single 50 kcal black coffee).
  bool get isUnderGoalBand =>
      hasMealEntries &&
      goalCalories > 0 &&
      totals.calories < goalCalories * DietTrendsSummary.minGoalRatio;

  /// Whether this day has meal entries and its calorie intake sits within the
  /// reasonable goal completion band (`70%–100%` of [goalCalories]), aligning
  /// strictly with the 100% target dashed line on the trend chart.
  bool get isWithinGoalRange =>
      hasMealEntries && goalCalories > 0 && !isOverGoal && !isUnderGoalBand;

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
    json['date'] as String,
    MacroTotals.fromJson(json),
    json['hasMealEntries'] as bool,
    (json['goalCalories'] as num).toDouble(),
  );
}

class DietTrendsResponse {
  const DietTrendsResponse(this.days, this.trends);
  final int days;
  final List<TrendPoint> trends;
  factory DietTrendsResponse.fromJson(Map<String, dynamic> json) =>
      DietTrendsResponse(
        json['days'] as int,
        (json['trends'] as List)
            .cast<Map<String, dynamic>>()
            .map(TrendPoint.fromJson)
            .toList(),
      );
}

class DietTrendsSummary {
  static const double minGoalRatio = 0.70;
  static const double maxGoalRatio = 1.00;

  DietTrendsSummary(List<TrendPoint> trends) {
    final recorded = trends.where((p) => p.hasMealEntries).toList();
    recordedDays = recorded.length;
    withinGoalDays = recorded.where((p) => p.isWithinGoalRange).length;
    double mean(double Function(MacroTotals) pick) =>
        recorded.fold<double>(0, (v, p) => v + pick(p.totals)) /
        recorded.length;
    averages = recorded.isEmpty
        ? null
        : MacroTotals(
            calories: mean((m) => m.calories),
            protein: mean((m) => m.protein),
            carbs: mean((m) => m.carbs),
            fat: mean((m) => m.fat),
          );
  }
  late final int recordedDays, withinGoalDays;
  late final MacroTotals? averages;
}
