import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import 'profile_formatters.dart';

/// 每日热量目标居中步进器（左右 ±50 kcal 圆钮 + 中央直输数字框）。
class GoalsCalorieStepperRow extends StatelessWidget {
  const GoalsCalorieStepperRow({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onNudgeMinus,
    required this.onNudgePlus,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback? onNudgeMinus;
  final VoidCallback? onNudgePlus;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _CircleNudgeButton(
          icon: Icons.remove_rounded,
          tooltip: '减少 50 千卡',
          onTap: onNudgeMinus,
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: 152,
          child: Column(
            children: [
              TextField(
                key: const ValueKey('goals_calories_input'),
                controller: controller,
                enabled: enabled,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                onChanged: (_) => onChanged(),
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                  fontFeatures: AppTheme.tabularNums,
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: tokens.pill,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: tokens.charcoal.withValues(alpha: 0.22),
                      width: 1.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'kcal / 天',
                style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        _CircleNudgeButton(
          icon: Icons.add_rounded,
          tooltip: '增加 50 千卡',
          onTap: onNudgePlus,
        ),
      ],
    );
  }
}

/// 碳水 / 蛋白质 / 脂肪三列并排克数输入框。
class GoalsMacroInputRow extends StatelessWidget {
  const GoalsMacroInputRow({
    super.key,
    required this.carbsController,
    required this.proteinController,
    required this.fatController,
    required this.enabled,
    required this.onChanged,
  });

  final TextEditingController carbsController;
  final TextEditingController proteinController;
  final TextEditingController fatController;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        Expanded(
          child: _MacroInputColumn(
            fieldKey: const ValueKey('goals_carbs_input'),
            dotColor: tokens.macroCarbs,
            label: '碳水',
            controller: carbsController,
            enabled: enabled,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MacroInputColumn(
            fieldKey: const ValueKey('goals_protein_input'),
            dotColor: tokens.macroProtein,
            label: '蛋白质',
            controller: proteinController,
            enabled: enabled,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MacroInputColumn(
            fieldKey: const ValueKey('goals_fat_input'),
            dotColor: tokens.macroFat,
            label: '脂肪',
            controller: fatController,
            enabled: enabled,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// 三大营养素实时折算热量与目标热量偏差对齐提示条。
class GoalsCalorieReconcileStrip extends StatelessWidget {
  const GoalsCalorieReconcileStrip({
    super.key,
    required this.computedKcal,
    required this.diff,
    required this.saving,
    required this.onSyncCalories,
  });

  /// 按 4/4/9 折算出的营养素热量（输入未齐时为 `null`）。
  final int? computedKcal;

  /// 折算热量与目标热量的差值。
  final int? diff;

  /// 是否正在保存中。
  final bool saving;

  /// 点击「同步热量」将目标热量对齐至营养素折算热量的回调。
  final ValueChanged<int> onSyncCalories;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final kcal = computedKcal;
    final currentDiff = diff;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              kcal == null
                  ? '填写三大营养素后实时折算热量'
                  : currentDiff != null && currentDiff.abs() >= 15
                  ? '营养素折算 ${ProfileFormatters.formatCommaInt(kcal)} kcal（${currentDiff > 0 ? '+' : ''}$currentDiff）'
                  : '营养素折算 ${ProfileFormatters.formatCommaInt(kcal)} kcal · 已对齐',
              style: TextStyle(
                fontSize: 12,
                color: tokens.inkSecondary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
          if (kcal != null &&
              currentDiff != null &&
              currentDiff.abs() >= 15 &&
              !saving)
            if (kcal >= ProfileFormatters.minCalories &&
                kcal <= ProfileFormatters.maxCalories)
              GestureDetector(
                onTap: () => onSyncCalories(kcal),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    '同步热量',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.sage,
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '超出范围',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.coral,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _MacroInputColumn extends StatelessWidget {
  const _MacroInputColumn({
    required this.fieldKey,
    required this.dotColor,
    required this.label,
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final Key fieldKey;
  final Color dotColor;
  final String label;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '$label (g)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
        TextField(
          key: fieldKey,
          controller: controller,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          onChanged: (_) => onChanged(),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: enabled ? tokens.inkPrimary : tokens.inkMuted,
            fontFeatures: AppTheme.tabularNums,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: tokens.pill,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: tokens.charcoal.withValues(alpha: 0.22),
                width: 1.2,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CircleNudgeButton extends StatelessWidget {
  const _CircleNudgeButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: onTap == null ? tokens.pillMuted : tokens.pill,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null ? tokens.inkMuted : tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
