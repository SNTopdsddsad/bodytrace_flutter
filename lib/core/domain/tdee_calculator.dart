/// Pure front-end Mifflin-St Jeor BMR / TDEE reference estimator.
///
/// Strictly advisory: never persists age/activity to `UserProfile` and always
/// clamps outputs inside BodyTrace's `PUT /api/v1/goals` validation bounds.
enum TdeeSex {
  male('男', 5),
  female('女', -161),
  neutral('其他', -78);

  const TdeeSex(this.label, this.mifflinOffset);

  final String label;
  final int mifflinOffset;

  static TdeeSex fromProfileGender(String? gender) => switch (gender) {
    'male' => TdeeSex.male,
    'female' => TdeeSex.female,
    _ => TdeeSex.neutral,
  };
}

enum TdeeActivityLevel {
  sedentary('久坐', 1.2, '日常办公为主，较少系统运动'),
  light('轻度', 1.375, '每周轻度运动或快走 1–3 次'),
  moderate('中度', 1.55, '每周规律中等强度运动 3–5 次'),
  active('高强度', 1.725, '每周高强度训练 6–7 次或体力工作');

  const TdeeActivityLevel(this.label, this.multiplier, this.description);

  final String label;
  final double multiplier;
  final String description;
}

enum TdeeGoalIntent {
  cut(
    '减脂',
    0.85,
    carbsPct: 40,
    proteinPct: 35,
    fatPct: 25,
    description: '约 15% 温和热量缺口 · 高蛋白保肌',
  ),
  maintain(
    '维持',
    1.0,
    carbsPct: 50,
    proteinPct: 25,
    fatPct: 25,
    description: '与日常消耗基本持平 · 均衡饮食',
  ),
  bulk(
    '增肌',
    1.12,
    carbsPct: 50,
    proteinPct: 28,
    fatPct: 22,
    description: '约 12% 温和热量盈余 · 碳水蛋白并重',
  );

  const TdeeGoalIntent(
    this.label,
    this.calorieFactor, {
    required this.carbsPct,
    required this.proteinPct,
    required this.fatPct,
    required this.description,
  });

  final String label;
  final double calorieFactor;
  final int carbsPct;
  final int proteinPct;
  final int fatPct;
  final String description;

  static TdeeGoalIntent inferFromWeights({
    double? currentWeightKg,
    double? targetWeightKg,
  }) {
    if (currentWeightKg == null ||
        targetWeightKg == null ||
        !currentWeightKg.isFinite ||
        !targetWeightKg.isFinite ||
        currentWeightKg <= 0 ||
        targetWeightKg <= 0) {
      return TdeeGoalIntent.maintain;
    }
    if (targetWeightKg < currentWeightKg - 0.5) return TdeeGoalIntent.cut;
    if (targetWeightKg > currentWeightKg + 0.5) return TdeeGoalIntent.bulk;
    return TdeeGoalIntent.maintain;
  }
}

class TdeeEstimate {
  const TdeeEstimate({
    required this.bmr,
    required this.tdee,
    required this.recommendedCalories,
    required this.carbs,
    required this.protein,
    required this.fat,
    required this.carbsPct,
    required this.proteinPct,
    required this.fatPct,
    this.floorApplied = false,
  });

  final int bmr;
  final int tdee;
  final int recommendedCalories;
  final int carbs;
  final int protein;
  final int fat;
  final int carbsPct;
  final int proteinPct;
  final int fatPct;
  final bool floorApplied;
}

class TdeeCalculator {
  const TdeeCalculator._();

  static const double minHeightCm = 100;
  static const double maxHeightCm = 250;
  static const double minWeightKg = 25;
  static const double maxWeightKg = 300;
  static const int minAge = 14;
  static const int maxAge = 95;
  static const int defaultAge = 28;
  static const int minSafeCutCalories = 1200;

  static const int minGoalCalories = 500;
  static const int maxGoalCalories = 8000;
  static const int maxGoalCarbs = 1200;
  static const int maxGoalProtein = 600;
  static const int maxGoalFat = 500;

  static TdeeEstimate? calculate({
    required TdeeSex sex,
    required double heightCm,
    required double weightKg,
    required int age,
    required TdeeActivityLevel activity,
    required TdeeGoalIntent intent,
  }) {
    if (!heightCm.isFinite ||
        !weightKg.isFinite ||
        heightCm < minHeightCm ||
        heightCm > maxHeightCm ||
        weightKg < minWeightKg ||
        weightKg > maxWeightKg ||
        age < minAge ||
        age > maxAge) {
      return null;
    }

    final rawBmr = 10.0 * weightKg + 6.25 * heightCm - 5.0 * age + sex.mifflinOffset;
    if (rawBmr <= 0) return null;
    final rawTdee = rawBmr * activity.multiplier;

    var rawTarget = rawTdee * intent.calorieFactor;
    var floorApplied = false;
    if (intent == TdeeGoalIntent.cut &&
        rawTarget < minSafeCutCalories &&
        rawTdee >= minSafeCutCalories) {
      rawTarget = minSafeCutCalories.toDouble();
      floorApplied = true;
    }

    final recommendedCalories = ((rawTarget / 10).round() * 10).clamp(
      minGoalCalories,
      maxGoalCalories,
    );
    final carbs = ((recommendedCalories * intent.carbsPct / 100) / 4)
        .round()
        .clamp(0, maxGoalCarbs);
    final protein = ((recommendedCalories * intent.proteinPct / 100) / 4)
        .round()
        .clamp(0, maxGoalProtein);
    final fat = ((recommendedCalories * intent.fatPct / 100) / 9)
        .round()
        .clamp(0, maxGoalFat);

    return TdeeEstimate(
      bmr: rawBmr.round(),
      tdee: rawTdee.round(),
      recommendedCalories: recommendedCalories,
      carbs: carbs,
      protein: protein,
      fat: fat,
      carbsPct: intent.carbsPct,
      proteinPct: intent.proteinPct,
      fatPct: intent.fatPct,
      floorApplied: floorApplied,
    );
  }
}
