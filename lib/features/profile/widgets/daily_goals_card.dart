import 'package:flutter/material.dart';

import '../../../core/models/profile_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../profile_editor_sheets.dart';

/// 个人档案页每日热量目标与三列 4pt 极细营养素丝线卡片。
class DailyGoalsCard extends StatelessWidget {
  const DailyGoalsCard({
    super.key,
    required this.goals,
    required this.aligning,
    required this.onTapEdit,
    required this.onAlignMacros,
  });

  /// 当前每日基础热量与宏量营养素目标。
  final DailyGoals goals;

  /// 是否正在执行「按热量对齐」请求。
  final bool aligning;

  /// 点击卡片打开每日目标编辑弹层回调。
  final VoidCallback onTapEdit;

  /// 点击一键按当前热量对齐三大营养素克数回调。
  final VoidCallback onAlignMacros;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pct = ProfileFormatters.macroPercents(goals);
    final macroKcal = ProfileFormatters.macroCalories(goals);
    final diff = macroKcal - goals.calories;
    // 当三大营养素折算热量与目标总热量偏差 >= 15 kcal 时展示温和对齐提示条。
    final showMismatch = diff.abs() >= 15;

    return AiryCard(
      padding: const EdgeInsets.all(18),
      onTap: onTapEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '每日热量目标',
                      style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              ProfileFormatters.formatCommaInt(goals.calories),
                              style: TextStyle(
                                fontSize: 30,
                                height: 1.08,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                color: tokens.inkPrimary,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'kcal / 天',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tokens.pill,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '调配方案',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 与「今日食光」视觉同源的三列无框营养素指标 + 4pt 极细圆角丝线。
          Row(
            children: [
              Expanded(
                child: MacroSilkColumn(
                  label: '碳水',
                  percent: pct.carbsPct,
                  grams: goals.carbs,
                  color: tokens.macroCarbs,
                  fillFactor: (pct.carbsPct / 70).clamp(0.12, 1.0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MacroSilkColumn(
                  label: '蛋白质',
                  percent: pct.proteinPct,
                  grams: goals.protein,
                  color: tokens.macroProtein,
                  fillFactor: (pct.proteinPct / 65).clamp(0.12, 1.0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MacroSilkColumn(
                  label: '脂肪',
                  percent: pct.fatPct,
                  grams: goals.fat,
                  color: tokens.macroFat,
                  fillFactor: (pct.fatPct / 65).clamp(0.12, 1.0),
                ),
              ),
            ],
          ),

          if (showMismatch) ...[
            const SizedBox(height: 13),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '营养素折算 ${ProfileFormatters.formatCommaInt(macroKcal)} kcal（${diff > 0 ? '+' : ''}$diff）',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    enabled: !aligning,
                    label: '按热量对齐三大营养素',
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.card,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: tokens.pillShadow,
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        borderRadius: BorderRadius.circular(999),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: aligning ? null : onAlignMacros,
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: Text(
                              aligning ? '对齐中…' : '按热量对齐',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单列空气感宏量营养素百分比、克数与 4pt 极细彩色丝线。
class MacroSilkColumn extends StatelessWidget {
  const MacroSilkColumn({
    super.key,
    required this.label,
    required this.percent,
    required this.grams,
    required this.color,
    required this.fillFactor,
  });

  final String label;
  final int percent;
  final int grams;
  final Color color;
  final double fillFactor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label · $percent%',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: tokens.inkMuted,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${grams}g',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: tokens.inkPrimary,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: 4,
            width: double.infinity,
            color: tokens.hairline,
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              widthFactor: fillFactor,
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
