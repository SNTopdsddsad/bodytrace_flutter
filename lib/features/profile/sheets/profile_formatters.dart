import 'package:flutter/material.dart';

import '../../../core/models/profile_models.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 个人档案与每日目标模块共享的数值格式化、宏量配比换算及 BMI 语义映射工具。
class ProfileFormatters {
  const ProfileFormatters._();

  /// 将整数格式化为带千分位逗号的字符串（如 `1900` -> `'1,900'`）。
  static String formatCommaInt(int value) {
    final neg = value < 0;
    final digits = value.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final remaining = digits.length - i;
      buf.write(digits[i]);
      if (remaining > 1 && remaining % 3 == 1) {
        buf.write(',');
      }
    }
    return '${neg ? '-' : ''}$buf';
  }

  /// 每日热量目标下限（kcal）。
  static const int minCalories = 500;

  /// 每日热量目标上限（kcal）。
  static const int maxCalories = 8000;

  /// 每日碳水目标上限（g）。
  static const int maxCarbs = 1200;

  /// 每日蛋白质目标上限（g）。
  static const int maxProtein = 600;

  /// 每日脂肪目标上限（g）。
  static const int maxFat = 500;

  /// 按 4/4/9 系数折算当前三大营养素对应的总热量（kcal）。
  static int macroCalories(DailyGoals goals) =>
      goals.carbs * 4 + goals.protein * 4 + goals.fat * 9;

  /// 按指定总热量与三大营养素百分比计算各宏量克数，并严格钳制在后端接口允许范围内。
  static ({int carbs, int protein, int fat}) allocateMacrosForCalories({
    required int calories,
    required int carbsPct,
    required int proteinPct,
    required int fatPct,
  }) {
    final safeKcal = calories.clamp(minCalories, maxCalories);
    final carbs = ((safeKcal * carbsPct / 100) / 4).round().clamp(0, maxCarbs);
    final protein = ((safeKcal * proteinPct / 100) / 4).round().clamp(
      0,
      maxProtein,
    );
    final fat = ((safeKcal * fatPct / 100) / 9).round().clamp(0, maxFat);
    return (carbs: carbs, protein: protein, fat: fat);
  }

  /// 计算当前三大营养素各自占折算热量的整数百分比（总和恒为 100%）。
  static ({int carbsPct, int proteinPct, int fatPct}) macroPercents(
    DailyGoals goals,
  ) {
    final cK = goals.carbs * 4;
    final pK = goals.protein * 4;
    final fK = goals.fat * 9;
    final total = cK + pK + fK;
    if (total <= 0) return (carbsPct: 50, proteinPct: 25, fatPct: 25);
    final c = (cK * 100 / total).round();
    final p = (pK * 100 / total).round();
    final f = (100 - c - p).clamp(0, 100);
    return (carbsPct: c, proteinPct: p, fatPct: f);
  }

  /// 根据中国成人 BMI 区间映射温和中性的标签与 `BodyTraceTokens` 语义色值。
  static ({String label, Color fg, Color bg}) bmiSemantics(
    double? bmi,
    BodyTraceTokens tokens,
  ) {
    if (bmi == null) {
      return (label: '待完善', fg: tokens.inkMuted, bg: tokens.pill);
    }
    if (bmi < 18.5) {
      return (label: '偏轻', fg: tokens.blue, bg: tokens.blueSoft);
    }
    if (bmi < 24.0) {
      return (label: '均衡', fg: tokens.sage, bg: tokens.sageSoft);
    }
    if (bmi < 28.0) {
      return (label: '微高', fg: tokens.proGoldAccent, bg: tokens.honeySoft);
    }
    return (label: '偏重', fg: tokens.peach, bg: tokens.peachSoft);
  }
}

/// 在个人档案与设置流程中弹出避开底部悬浮 `FloatingDock` 的轻盈胶囊提示条。
void showProfileFloatingFeedback(
  BuildContext context,
  String message, {
  bool isError = false,
  bool aboveDock = true,
}) {
  showBodyTraceToast(
    context,
    message,
    isError: isError,
    aboveDock: aboveDock,
  );
}
