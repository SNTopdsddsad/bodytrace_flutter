import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/tdee_calculator.dart';
import '../../../core/models/profile_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import 'daily_goals_form_widgets.dart';
import 'profile_formatters.dart';
import 'tdee_estimator_section.dart';

/// 打开每日热量与三大宏量营养素配方编辑底部弹层（保存成功后返回最新的 [DailyGoals]）。
Future<DailyGoals?> showDailyGoalsEditorSheet(
  BuildContext context, {
  required DailyGoals initialGoals,
}) {
  return showModalBottomSheet<DailyGoals>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DailyGoalsEditorSheet(initialGoals: initialGoals),
  );
}

class _DailyGoalsEditorSheet extends ConsumerStatefulWidget {
  const _DailyGoalsEditorSheet({required this.initialGoals});

  final DailyGoals initialGoals;

  @override
  ConsumerState<_DailyGoalsEditorSheet> createState() =>
      _DailyGoalsEditorSheetState();
}

class _DailyGoalsEditorSheetState
    extends ConsumerState<_DailyGoalsEditorSheet> {
  late final TextEditingController _kcalCtrl;
  late final TextEditingController _carbsCtrl;
  late final TextEditingController _proteinCtrl;
  late final TextEditingController _fatCtrl;

  late final TextEditingController _tdeeHeightCtrl;
  late final TextEditingController _tdeeWeightCtrl;
  late final TextEditingController _tdeeAgeCtrl;
  late TdeeSex _tdeeSex;
  TdeeActivityLevel _tdeeActivity = TdeeActivityLevel.light;
  late TdeeGoalIntent _tdeeIntent;
  bool _tdeeExpanded = false;
  String? _tdeeAppliedSummary;

  bool _saving = false;
  String? _errorText;
  String? _activePresetId;

  static const _presets = [
    (id: 'balanced', label: '均衡 50/25/25', c: 50, p: 25, f: 25),
    (id: 'high_protein', label: '高蛋白减脂 40/35/25', c: 40, p: 35, f: 25),
    (id: 'low_carb', label: '低碳 25/35/40', c: 25, p: 35, f: 40),
  ];

  /// 将个人档案已有身高/体重预填为简洁数值字符串（过滤空值与非正数）。
  static String _formatPrefillNumber(double? value) {
    if (value == null || !value.isFinite || value <= 0) return '';
    final rounded = (value * 10).round() / 10;
    return rounded == rounded.roundToDouble()
        ? rounded.round().toString()
        : rounded.toStringAsFixed(1);
  }

  @override
  void initState() {
    super.initState();
    _kcalCtrl = TextEditingController(text: '${widget.initialGoals.calories}');
    _carbsCtrl = TextEditingController(text: '${widget.initialGoals.carbs}');
    _proteinCtrl = TextEditingController(
      text: '${widget.initialGoals.protein}',
    );
    _fatCtrl = TextEditingController(text: '${widget.initialGoals.fat}');

    // 预读取当前档案与最新体重作为 TDEE 参考估算器的初始参数。
    final state = ref.read(bodyTraceControllerProvider);
    final profile = state.profile;
    final latestWeight =
        state.measurements?.latestWeight?.numericValue ?? profile.weightKg;
    _tdeeSex = TdeeSex.fromProfileGender(profile.gender);
    _tdeeHeightCtrl = TextEditingController(
      text: _formatPrefillNumber(profile.heightCm),
    );
    _tdeeWeightCtrl = TextEditingController(
      text: _formatPrefillNumber(latestWeight),
    );
    _tdeeAgeCtrl = TextEditingController(text: '${TdeeCalculator.defaultAge}');
    _tdeeIntent = TdeeGoalIntent.inferFromWeights(
      currentWeightKg: latestWeight,
      targetWeightKg: profile.targetWeightKg,
    );
  }

  @override
  void dispose() {
    _kcalCtrl.dispose();
    _carbsCtrl.dispose();
    _proteinCtrl.dispose();
    _fatCtrl.dispose();
    _tdeeHeightCtrl.dispose();
    _tdeeWeightCtrl.dispose();
    _tdeeAgeCtrl.dispose();
    super.dispose();
  }

  /// 根据当前 TDEE 面板输入实时计算估算结果。
  TdeeEstimate? get _tdeeEstimate {
    final height = double.tryParse(_tdeeHeightCtrl.text.trim());
    final weight = double.tryParse(_tdeeWeightCtrl.text.trim());
    final age = int.tryParse(_tdeeAgeCtrl.text.trim());
    if (height == null || weight == null || age == null) return null;
    return TdeeCalculator.calculate(
      sex: _tdeeSex,
      heightCm: height,
      weightKg: weight,
      age: age,
      activity: _tdeeActivity,
      intent: _tdeeIntent,
    );
  }

  /// 将 TDEE 推荐热量与三大宏量克数填入表单，并自动收起估算面板方便继续微调。
  void _applyTdeeEstimate(TdeeEstimate estimate) {
    HapticFeedback.lightImpact();
    setState(() {
      _setControllerText(_kcalCtrl, '${estimate.recommendedCalories}');
      _setControllerText(_carbsCtrl, '${estimate.carbs}');
      _setControllerText(_proteinCtrl, '${estimate.protein}');
      _setControllerText(_fatCtrl, '${estimate.fat}');
      _activePresetId = null;
      _errorText = null;
      _tdeeExpanded = false;
      _tdeeAppliedSummary =
          '已按${_tdeeIntent.label}参考填入（TDEE ${ProfileFormatters.formatCommaInt(estimate.tdee)} kcal）· 可继续微调';
    });
  }

  int? get _parsedKcal => int.tryParse(_kcalCtrl.text.trim());
  int? get _parsedCarbs => int.tryParse(_carbsCtrl.text.trim());
  int? get _parsedProtein => int.tryParse(_proteinCtrl.text.trim());
  int? get _parsedFat => int.tryParse(_fatCtrl.text.trim());

  int? get _macroKcal {
    final c = _parsedCarbs;
    final p = _parsedProtein;
    final f = _parsedFat;
    if (c == null || p == null || f == null || c < 0 || p < 0 || f < 0) {
      return null;
    }
    return c * 4 + p * 4 + f * 9;
  }

  void _setControllerText(TextEditingController ctrl, String value) {
    ctrl.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  /// 按指定步长（±50 kcal）微调每日热量目标。
  void _nudgeCalories(int delta) {
    HapticFeedback.selectionClick();
    final base = _parsedKcal ?? widget.initialGoals.calories;
    final next = (base + delta).clamp(
      ProfileFormatters.minCalories,
      ProfileFormatters.maxCalories,
    );
    setState(() {
      _setControllerText(_kcalCtrl, '$next');
      _activePresetId = null;
      _tdeeAppliedSummary = null;
      _errorText = null;
    });
  }

  /// 按当前热量应用预设宏量营养素配比方案。
  void _applyPreset(String id, int cPct, int pPct, int fPct) {
    final kcal = (_parsedKcal ?? widget.initialGoals.calories).clamp(
      ProfileFormatters.minCalories,
      ProfileFormatters.maxCalories,
    );
    final allocated = ProfileFormatters.allocateMacrosForCalories(
      calories: kcal,
      carbsPct: cPct,
      proteinPct: pPct,
      fatPct: fPct,
    );
    setState(() {
      _setControllerText(_kcalCtrl, '$kcal');
      _setControllerText(_carbsCtrl, '${allocated.carbs}');
      _setControllerText(_proteinCtrl, '${allocated.protein}');
      _setControllerText(_fatCtrl, '${allocated.fat}');
      _activePresetId = id;
      _tdeeAppliedSummary = null;
      _errorText = null;
    });
  }

  /// 将每日总热量同步为当前三大营养素折算出的千卡值。
  void _syncCaloriesFromMacros(int macroCalories) {
    HapticFeedback.selectionClick();
    if (macroCalories < ProfileFormatters.minCalories ||
        macroCalories > ProfileFormatters.maxCalories) {
      setState(() => _errorText = '营养素折算热量超出 500–8,000 kcal，请先调低营养素克数。');
      return;
    }
    setState(() {
      _setControllerText(_kcalCtrl, '$macroCalories');
      _activePresetId = null;
      _tdeeAppliedSummary = null;
      _errorText = null;
    });
  }

  void _clearDerivedSelection() {
    setState(() {
      _activePresetId = null;
      _tdeeAppliedSummary = null;
      _errorText = null;
    });
  }

  /// 校验范围并调用 `PUT /api/v1/goals` 保存基础目标。
  Future<void> _submit() async {
    if (_saving) return;
    final kcal = _parsedKcal;
    final carbs = _parsedCarbs;
    final protein = _parsedProtein;
    final fat = _parsedFat;

    if (kcal == null ||
        kcal < ProfileFormatters.minCalories ||
        kcal > ProfileFormatters.maxCalories) {
      setState(() => _errorText = '每日热量需填写 500–8,000 之间的整数。');
      return;
    }
    if (carbs == null || carbs < 0 || carbs > ProfileFormatters.maxCarbs) {
      setState(() => _errorText = '碳水目标需填写 0–1,200g 之间的整数。');
      return;
    }
    if (protein == null ||
        protein < 0 ||
        protein > ProfileFormatters.maxProtein) {
      setState(() => _errorText = '蛋白质目标需填写 0–600g 之间的整数。');
      return;
    }
    if (fat == null || fat < 0 || fat > ProfileFormatters.maxFat) {
      setState(() => _errorText = '脂肪目标需填写 0–500g 之间的整数。');
      return;
    }

    final next = widget.initialGoals.copyWith(
      calories: kcal,
      carbs: carbs,
      protein: protein,
      fat: fat,
    );
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await ref.read(bodyTraceControllerProvider.notifier).saveGoals(next);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      if (ModalRoute.of(context)?.isCurrent == true) {
        final saved = ref.read(bodyTraceControllerProvider).goals;
        Navigator.of(context).pop(saved);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = formatUserError(error, fallback: '保存目标失败，请稍后重试。');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final computedKcal = _macroKcal;
    final targetKcal = _parsedKcal;
    final diff = (computedKcal != null && targetKcal != null)
        ? computedKcal - targetKcal
        : null;

    return PopScope(
      canPop: !_saving,
      child: BodyTraceSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                        '每日热量与宏量配方',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '基础目标将同步至「今日食光」进度计算',
                        style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: _saving ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 可折叠 Mifflin-St Jeor TDEE 参考估算器。
            TdeeReferenceEstimatorSection(
              expanded: _tdeeExpanded,
              enabled: !_saving,
              sex: _tdeeSex,
              activity: _tdeeActivity,
              intent: _tdeeIntent,
              heightController: _tdeeHeightCtrl,
              weightController: _tdeeWeightCtrl,
              ageController: _tdeeAgeCtrl,
              estimate: _tdeeEstimate,
              appliedSummary: _tdeeAppliedSummary,
              onToggleExpanded: () {
                HapticFeedback.selectionClick();
                setState(() => _tdeeExpanded = !_tdeeExpanded);
              },
              onSexChanged: (value) => setState(() => _tdeeSex = value),
              onActivityChanged: (value) =>
                  setState(() => _tdeeActivity = value),
              onIntentChanged: (value) => setState(() => _tdeeIntent = value),
              onInputChanged: () => setState(() {}),
              onApply: _applyTdeeEstimate,
            ),
            const SizedBox(height: 16),

            // 热量 ±50 步进器与直接输入框。
            GoalsCalorieStepperRow(
              controller: _kcalCtrl,
              enabled: !_saving,
              onNudgeMinus: _saving ? null : () => _nudgeCalories(-50),
              onNudgePlus: _saving ? null : () => _nudgeCalories(50),
              onChanged: _clearDerivedSelection,
            ),
            const SizedBox(height: 16),

            // 一键营养素比例预设胶囊。
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 7),
              child: Text(
                '按当前热量一键推荐配比',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkMuted,
                ),
              ),
            ),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final preset in _presets)
                  BodyTraceSoftChip(
                    label: preset.label,
                    selected: _activePresetId == preset.id,
                    backgroundColor: preset.id == 'high_protein'
                        ? tokens.sageSoft
                        : tokens.pill,
                    foregroundColor: preset.id == 'high_protein'
                        ? tokens.sage
                        : tokens.inkPrimary,
                    fontSize: 11.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6.5,
                    ),
                    onTap: _saving
                        ? null
                        : () => _applyPreset(
                            preset.id,
                            preset.c,
                            preset.p,
                            preset.f,
                          ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // 三列宏量克数输入框（碳水 / 蛋白质 / 脂肪）。
            GoalsMacroInputRow(
              carbsController: _carbsCtrl,
              proteinController: _proteinCtrl,
              fatController: _fatCtrl,
              enabled: !_saving,
              onChanged: _clearDerivedSelection,
            ),
            const SizedBox(height: 12),

            // 营养素折算热量实时核对条。
            GoalsCalorieReconcileStrip(
              computedKcal: computedKcal,
              diff: diff,
              saving: _saving,
              onSyncCalories: _syncCaloriesFromMacros,
            ),

            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: TextStyle(fontSize: 12, color: tokens.coral),
              ),
            ],
            const SizedBox(height: 16),

            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.inkOnDark,
                      ),
                    )
                  : const Text('保存每日目标'),
            ),
          ],
        ),
      ),
    );
  }
}
