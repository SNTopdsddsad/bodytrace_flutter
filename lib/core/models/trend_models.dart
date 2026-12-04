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
  DietTrendsSummary(List<TrendPoint> trends) {
    final recorded = trends.where((p) => p.hasMealEntries).toList();
    recordedDays = recorded.length;
    withinGoalDays = recorded
        .where((p) => p.totals.calories <= p.goalCalories)
        .length;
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
