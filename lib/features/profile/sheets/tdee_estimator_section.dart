import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/domain/tdee_calculator.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import 'profile_formatters.dart';

/// 每日目标弹层内可折叠的 Mifflin-St Jeor TDEE 轻量参考热量估算器面板。
///
/// 仅在本地实时计算基础代谢 BMR、每日总消耗 TDEE 与推荐宏量配比，不会自动覆盖用户个人档案。
class TdeeReferenceEstimatorSection extends StatelessWidget {
  const TdeeReferenceEstimatorSection({
    super.key,
    required this.expanded,
    required this.enabled,
    required this.sex,
    required this.activity,
    required this.intent,
    required this.heightController,
    required this.weightController,
    required this.ageController,
    required this.estimate,
    required this.appliedSummary,
    required this.onToggleExpanded,
    required this.onSexChanged,
    required this.onActivityChanged,
    required this.onIntentChanged,
    required this.onInputChanged,
    required this.onApply,
  });

  /// 面板当前是否展开。
  final bool expanded;

  /// 是否允许交互（保存提交中禁用）。
  final bool enabled;

  /// 基础代谢公式使用的性别选项。
  final TdeeSex sex;

  /// 日常活动强度等级。
  final TdeeActivityLevel activity;

  /// 目标倾向（减脂 / 维持 / 增肌）。
  final TdeeGoalIntent intent;

  /// 身高输入控制器（cm）。
  final TextEditingController heightController;

  /// 体重输入控制器（kg）。
  final TextEditingController weightController;

  /// 年龄输入控制器（岁）。
  final TextEditingController ageController;

  /// 当前实时计算出的 TDEE 估算结果（输入不完整或越界时为 `null`）。
  final TdeeEstimate? estimate;

  /// 已一键填入后的摘要提示文案。
  final String? appliedSummary;

  /// 展开/折叠面板回调。
  final VoidCallback onToggleExpanded;

  /// 切换公式性别回调。
  final ValueChanged<TdeeSex> onSexChanged;

  /// 切换活动强度回调。
  final ValueChanged<TdeeActivityLevel> onActivityChanged;

  /// 切换目标倾向回调。
  final ValueChanged<TdeeGoalIntent> onIntentChanged;

  /// 身高/体重/年龄文本变更回调。
  final VoidCallback onInputChanged;

  /// 点击「一键填入目标」回调。
  final ValueChanged<TdeeEstimate> onApply;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final currentEstimate = estimate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: tokens.sageSoft,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('goals_tdee_toggle'),
            onTap: enabled ? onToggleExpanded : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: tokens.card.withValues(alpha: 0.72),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.calculate_outlined,
                      size: 16,
                      color: tokens.sage,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '帮我算参考热量',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 1.5),
                        Text(
                          appliedSummary ?? '按 Mifflin-St Jeor 估算 TDEE 与宏量，仅作参考',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: appliedSummary != null
                                ? tokens.sage
                                : tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !expanded
              ? const SizedBox.shrink()
              : Container(
                  key: const ValueKey('goals_tdee_panel'),
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 性别选择（用于 Mifflin-St Jeor 基础代谢常数偏移）。
                      const _TdeeSectionLabel('性别（用于基础代谢公式）'),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final option in TdeeSex.values)
                            BodyTraceSoftChip(
                              key: ValueKey('tdee_sex_${option.name}'),
                              label: option.label,
                              selected: sex == option,
                              backgroundColor: tokens.card,
                              fontSize: 12,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 6.5,
                              ),
                              onTap: enabled
                                  ? () => onSexChanged(option)
                                  : null,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // 身高 / 体重 / 年龄三列无框输入。
                      Row(
                        children: [
                          Expanded(
                            child: _TdeeNumberField(
                              fieldKey: const ValueKey('tdee_height_input'),
                              label: '身高 (cm)',
                              hint: '如 170',
                              controller: heightController,
                              enabled: enabled,
                              allowDecimal: true,
                              onChanged: onInputChanged,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _TdeeNumberField(
                              fieldKey: const ValueKey('tdee_weight_input'),
                              label: '体重 (kg)',
                              hint: '如 65',
                              controller: weightController,
                              enabled: enabled,
                              allowDecimal: true,
                              onChanged: onInputChanged,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _TdeeNumberField(
                              fieldKey: const ValueKey('tdee_age_input'),
                              label: '年龄 (岁)',
                              hint: '28',
                              controller: ageController,
                              enabled: enabled,
                              allowDecimal: false,
                              onChanged: onInputChanged,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // 活动强度选择。
                      const _TdeeSectionLabel('活动强度'),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final level in TdeeActivityLevel.values)
                            BodyTraceSoftChip(
                              key: ValueKey('tdee_activity_${level.name}'),
                              label: level.label,
                              selected: activity == level,
                              backgroundColor: tokens.card,
                              fontSize: 12,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6.5,
                              ),
                              onTap: enabled
                                  ? () => onActivityChanged(level)
                                  : null,
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Text(
                          '${activity.description} · 系数 ×${activity.multiplier}',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.inkMuted,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 目标倾向选择。
                      const _TdeeSectionLabel('目标倾向'),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final option in TdeeGoalIntent.values)
                            BodyTraceSoftChip(
                              key: ValueKey('tdee_intent_${option.name}'),
                              label: option.label,
                              selected: intent == option,
                              backgroundColor: tokens.card,
                              fontSize: 12,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6.5,
                              ),
                              onTap: enabled
                                  ? () => onIntentChanged(option)
                                  : null,
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Text(
                          intent.description,
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 实时估算结果预览卡与一键填入按钮。
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: tokens.card,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: currentEstimate == null
                            ? Text(
                                '请填写有效身高（100–250 cm）、体重（25–300 kg）与年龄（14–95 岁），即可即时计算参考热量。',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                  color: tokens.inkSecondary,
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _TdeeMetricCell(
                                          label: '基础代谢 BMR',
                                          value:
                                              '${ProfileFormatters.formatCommaInt(currentEstimate.bmr)} kcal',
                                        ),
                                      ),
                                      Expanded(
                                        child: _TdeeMetricCell(
                                          label: '每日消耗 TDEE',
                                          value:
                                              '${ProfileFormatters.formatCommaInt(currentEstimate.tdee)} kcal',
                                        ),
                                      ),
                                      Expanded(
                                        child: _TdeeMetricCell(
                                          label: '建议${intent.label}目标',
                                          value:
                                              '${ProfileFormatters.formatCommaInt(currentEstimate.recommendedCalories)} kcal',
                                          highlight: true,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Divider(height: 1, color: tokens.hairline),
                                  const SizedBox(height: 9),
                                  Text(
                                    '建议配比（${currentEstimate.carbsPct}/${currentEstimate.proteinPct}/${currentEstimate.fatPct}）：'
                                    '碳水 ${currentEstimate.carbs}g · 蛋白 ${currentEstimate.protein}g · 脂肪 ${currentEstimate.fat}g',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.45,
                                      color: tokens.inkSecondary,
                                      fontFeatures: AppTheme.tabularNums,
                                    ),
                                  ),
                                  if (currentEstimate.floorApplied) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      '已按日常安全下限保护在 1,200 kcal 以上，避免过度节食。',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 11),
                                  Material(
                                    color: enabled
                                        ? tokens.charcoal
                                        : tokens.pillMuted,
                                    shape: const StadiumBorder(),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      key: const ValueKey('tdee_apply_button'),
                                      onTap: enabled
                                          ? () => onApply(currentEstimate)
                                          : null,
                                      child: SizedBox(
                                        height: 38,
                                        child: Center(
                                          child: Text(
                                            '一键填入目标（可继续微调）',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: enabled
                                                  ? tokens.inkOnDark
                                                  : tokens.inkMuted,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    '年龄与活动强度仅作本次估算，不会修改个人档案。',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _TdeeSectionLabel extends StatelessWidget {
  const _TdeeSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: tokens.inkMuted,
        ),
      ),
    );
  }
}

class _TdeeNumberField extends StatelessWidget {
  const _TdeeNumberField({
    required this.fieldKey,
    required this.label,
    required this.hint,
    required this.controller,
    required this.enabled,
    required this.allowDecimal,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;
  final String hint;
  final TextEditingController controller;
  final bool enabled;
  final bool allowDecimal;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 5),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: tokens.inkMuted,
            ),
          ),
        ),
        TextField(
          key: fieldKey,
          controller: controller,
          enabled: enabled,
          keyboardType: TextInputType.numberWithOptions(decimal: allowDecimal),
          inputFormatters: [
            if (allowDecimal)
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))
            else
              FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(allowDecimal ? 5 : 2),
          ],
          onChanged: (_) => onChanged(),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: enabled ? tokens.inkPrimary : tokens.inkMuted,
            fontFeatures: AppTheme.tabularNums,
          ),
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: tokens.card,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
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

class _TdeeMetricCell extends StatelessWidget {
  const _TdeeMetricCell({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10.5, color: tokens.inkMuted),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
              color: highlight ? tokens.sage : tokens.inkPrimary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ),
      ],
    );
  }
}
