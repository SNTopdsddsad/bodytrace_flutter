import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/models/profile_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';

/// 「今日食光」空气感热量与三大宏量营养素进度主卡。
///
/// 遵循 `docs/design.md` 视觉规范：
/// - 纯白圆角浮卡 + 极细呼吸感热量圆环；
/// - `#F1EFEA` 1pt 发丝分隔线；
/// - 碳水 / 蛋白质 / 脂肪三列无框空气感数字排版 + 3pt 极细丝线进度条。
class IntakeProgressCard extends StatelessWidget {
  const IntakeProgressCard({
    super.key,
    required this.summary,
    required this.fallbackGoals,
    required this.isToday,
  });

  /// 当前选中业务日期的饮食汇总快照。
  final DailySummary summary;

  /// 当日快照未携带有效目标时的兜底基础每日目标。
  final DailyGoals fallbackGoals;

  /// 当前查看日期是否为今日（影响「今日已摄入 / 当日已摄入」微标文案）。
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final totalCal = summary.totals.calories;
    // 优先使用当日汇总中的目标快照，若未设置则回退至用户基础目标。
    final goalCal = summary.goals.calories > 0
        ? summary.goals.calories
        : fallbackGoals.calories.toDouble();
    final goalCarbs = summary.goals.carbs > 0
        ? summary.goals.carbs
        : fallbackGoals.carbs.toDouble();
    final goalProtein = summary.goals.protein > 0
        ? summary.goals.protein
        : fallbackGoals.protein.toDouble();
    final goalFat = summary.goals.fat > 0
        ? summary.goals.fat
        : fallbackGoals.fat.toDouble();

    final hasCalGoal = goalCal > 0;
    final ratio = hasCalGoal ? totalCal / goalCal : 0.0;
    final progress = ratio.clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    final remainingCal = goalCal - totalCal;
    final remainingText = NutritionMath.formatNumber(remainingCal.abs());
    // 排除四舍五入后显示为 0 的极小浮点负数，避免出现「超出 0」。
    final isOver = hasCalGoal && remainingCal < 0 && remainingText != '0';
    final isHit = hasCalGoal && remainingText == '0';
    final accent = isOver ? tokens.calorieOver : tokens.calorieInRange;

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isToday ? '今日已摄入' : '当日已摄入',
                      style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            NutritionMath.formatNumber(totalCal),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 31,
                              height: 1.08,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'kcal',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    if (hasCalGoal) ...[
                      const SizedBox(height: 8),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '目标 ${NutritionMath.formatNumber(goalCal)} · ',
                            ),
                            TextSpan(
                              text: isOver
                                  ? '超出 $remainingText'
                                  : isHit
                                  ? '刚好达标'
                                  : '还可摄入 $remainingText',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkSecondary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasCalGoal) ...[
                const SizedBox(width: 14),
                CalorieProgressRing(
                  progress: progress,
                  percent: percent,
                  statusLabel: isOver
                      ? '超出'
                      : (percent >= 100 || isHit)
                      ? '达标'
                      : '进度',
                  accentColor: accent,
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: tokens.hairline),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: MacroProgressCell(
                  label: '碳水',
                  value: summary.totals.carbs,
                  goal: goalCarbs,
                  color: summary.totals.carbs > goalCarbs && goalCarbs > 0
                      ? tokens.calorieOver
                      : tokens.macroCarbs,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MacroProgressCell(
                  label: '蛋白质',
                  value: summary.totals.protein,
                  goal: goalProtein,
                  color: tokens.macroProtein,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MacroProgressCell(
                  label: '脂肪',
                  value: summary.totals.fat,
                  goal: goalFat,
                  color: summary.totals.fat > goalFat && goalFat > 0
                      ? tokens.calorieOver
                      : tokens.macroFat,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 呼吸感细丝热量目标圆环组件（支持平滑补间动画与无障碍语义播报）。
class CalorieProgressRing extends StatelessWidget {
  const CalorieProgressRing({
    super.key,
    required this.progress,
    required this.percent,
    required this.statusLabel,
    required this.accentColor,
  });

  final double progress;
  final int percent;
  final String statusLabel;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      label: '热量目标$statusLabel $percent%',
      child: SizedBox.square(
        dimension: 72,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: progress),
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          builder: (context, animatedProgress, child) {
            return CustomPaint(
              painter: _RingPainter(
                progress: animatedProgress,
                trackColor: tokens.hairline,
                progressColor: accentColor,
                strokeWidth: 5,
              ),
              child: child,
            );
          },
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$percent%',
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 1.0,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 绘制极简圆角细线环形进度轨道与弧段。
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;
    final arcPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final sweep = (progress.clamp(0.0, 1.0)) * math.pi * 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// 三大营养素（碳水 / 蛋白质 / 脂肪）无框空气感指标列 + 3pt 细丝进度条。
class MacroProgressCell extends StatelessWidget {
  const MacroProgressCell({
    super.key,
    required this.label,
    required this.value,
    required this.goal,
    required this.color,
  });

  final String label;
  final double value;
  final double goal;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasGoal = goal > 0;
    final ratio = hasGoal ? value / goal : 0.0;
    final percent = (ratio * 100).round();
    final progress = ratio.clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: tokens.inkMuted),
              ),
            ),
            if (hasGoal) ...[
              const SizedBox(width: 4),
              Text(
                '$percent%',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 10,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 3),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: NutritionMath.formatNumber(value),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              TextSpan(
                text: hasGoal ? '/${NutritionMath.formatNumber(goal)}g' : 'g',
                style: TextStyle(fontSize: 11, color: tokens.inkMuted),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFeatures: AppTheme.tabularNums),
        ),
        if (hasGoal) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 3,
              child: Stack(
                children: [
                  Container(color: tokens.hairline),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: progress),
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    builder: (context, animated, _) => FractionallySizedBox(
                      widthFactor: animated,
                      child: Container(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
