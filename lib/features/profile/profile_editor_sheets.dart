import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/tdee_calculator.dart';
import '../../core/models/profile_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/sticker_hero.dart';

/// Shared formatting & semantic helpers for the Profile experience.
class ProfileFormatters {
  const ProfileFormatters._();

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

  static const int minCalories = 500;
  static const int maxCalories = 8000;
  static const int maxCarbs = 1200;
  static const int maxProtein = 600;
  static const int maxFat = 500;

  static int macroCalories(DailyGoals goals) =>
      goals.carbs * 4 + goals.protein * 4 + goals.fat * 9;

  /// Computes bounded macro grams from [calories] and percentage weights so
  /// extreme calorie targets (e.g. 8,000 kcal) never exceed schema limits.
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

/// Floating pill toast that cleanly clears [FloatingDock] on root tabs.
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

/// Unified daily calories & macro formula sheet (`BodyTraceSheetFrame`).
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

            // Collapsible TDEE light reference estimator (Mifflin-St Jeor)
            _TdeeReferenceEstimatorSection(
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

            // Calorie stepper + direct numeric entry
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _CircleNudgeButton(
                  icon: Icons.remove_rounded,
                  tooltip: '减少 50 千卡',
                  onTap: _saving ? null : () => _nudgeCalories(-50),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 152,
                  child: Column(
                    children: [
                      TextField(
                        key: const ValueKey('goals_calories_input'),
                        controller: _kcalCtrl,
                        enabled: !_saving,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        onChanged: (_) => setState(() {
                          _activePresetId = null;
                          _tdeeAppliedSummary = null;
                          _errorText = null;
                        }),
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
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                _CircleNudgeButton(
                  icon: Icons.add_rounded,
                  tooltip: '增加 50 千卡',
                  onTap: _saving ? null : () => _nudgeCalories(50),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // One-tap macro formula presets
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

            // Unified 3-column macro inputs: Carbs / Protein / Fat
            Row(
              children: [
                Expanded(
                  child: _MacroInputColumn(
                    fieldKey: const ValueKey('goals_carbs_input'),
                    dotColor: tokens.macroCarbs,
                    label: '碳水',
                    controller: _carbsCtrl,
                    enabled: !_saving,
                    onChanged: () => setState(() {
                      _activePresetId = null;
                      _tdeeAppliedSummary = null;
                      _errorText = null;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MacroInputColumn(
                    fieldKey: const ValueKey('goals_protein_input'),
                    dotColor: tokens.macroProtein,
                    label: '蛋白质',
                    controller: _proteinCtrl,
                    enabled: !_saving,
                    onChanged: () => setState(() {
                      _activePresetId = null;
                      _tdeeAppliedSummary = null;
                      _errorText = null;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MacroInputColumn(
                    fieldKey: const ValueKey('goals_fat_input'),
                    dotColor: tokens.macroFat,
                    label: '脂肪',
                    controller: _fatCtrl,
                    enabled: !_saving,
                    onChanged: () => setState(() {
                      _activePresetId = null;
                      _tdeeAppliedSummary = null;
                      _errorText = null;
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Real-time macro calorie reconciliation strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      computedKcal == null
                          ? '填写三大营养素后实时折算热量'
                          : diff != null && diff.abs() >= 15
                          ? '营养素折算 ${ProfileFormatters.formatCommaInt(computedKcal)} kcal（${diff > 0 ? '+' : ''}$diff）'
                          : '营养素折算 ${ProfileFormatters.formatCommaInt(computedKcal)} kcal · 已对齐',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                  if (computedKcal != null &&
                      diff != null &&
                      diff.abs() >= 15 &&
                      !_saving)
                    if (computedKcal >= ProfileFormatters.minCalories &&
                        computedKcal <= ProfileFormatters.maxCalories)
                      GestureDetector(
                        onTap: () => _syncCaloriesFromMacros(computedKcal),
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

class _TdeeReferenceEstimatorSection extends StatelessWidget {
  const _TdeeReferenceEstimatorSection({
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

  final bool expanded;
  final bool enabled;
  final TdeeSex sex;
  final TdeeActivityLevel activity;
  final TdeeGoalIntent intent;
  final TextEditingController heightController;
  final TextEditingController weightController;
  final TextEditingController ageController;
  final TdeeEstimate? estimate;
  final String? appliedSummary;
  final VoidCallback onToggleExpanded;
  final ValueChanged<TdeeSex> onSexChanged;
  final ValueChanged<TdeeActivityLevel> onActivityChanged;
  final ValueChanged<TdeeGoalIntent> onIntentChanged;
  final VoidCallback onInputChanged;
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
                      // Sex selector
                      _TdeeSectionLabel('性别（用于基础代谢公式）'),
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

                      // Height / Weight / Age inputs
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

                      // Activity level
                      _TdeeSectionLabel('活动强度'),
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

                      // Goal intent
                      _TdeeSectionLabel('目标倾向'),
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

                      // Result preview card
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
                                  Divider(
                                    height: 1,
                                    color: tokens.hairline,
                                  ),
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

/// Unified body profile editor sheet (`BodyTraceSheetFrame` + `BodyTraceSoftChip`).
Future<bool?> showBodyProfileEditorSheet(
  BuildContext context, {
  required UserProfile current,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BodyProfileEditorSheet(current: current),
  );
}

class _BodyProfileEditorSheet extends ConsumerStatefulWidget {
  const _BodyProfileEditorSheet({required this.current});

  final UserProfile current;

  @override
  ConsumerState<_BodyProfileEditorSheet> createState() =>
      _BodyProfileEditorSheetState();
}

class _BodyProfileEditorSheetState
    extends ConsumerState<_BodyProfileEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late String? _gender;
  double? _height;
  double? _targetWeight;
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _gender = widget.current.gender;
    _height = widget.current.heightCm;
    _targetWeight = widget.current.targetWeightKg;
  }

  String? _validateNumber(String? raw, int min, int max) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite || value < min || value > max) {
      return '请输入 $min–$max 的数值';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();
    final next = widget.current.copyWith(
      gender: _gender,
      heightCm: _height,
      targetWeightKg: _targetWeight,
    );
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await ref.read(bodyTraceControllerProvider.notifier).saveProfile(next);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = formatUserError(error, fallback: '资料保存失败，请重试。');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final initialHeightText = widget.current.heightCm == null
        ? ''
        : NutritionMath.formatNumber(widget.current.heightCm!);
    final initialTargetText = widget.current.targetWeightKg == null
        ? ''
        : widget.current.targetWeightKg!.toStringAsFixed(1);

    return PopScope(
      canPop: !_saving,
      child: BodyTraceSheetFrame(
        child: Form(
          key: _formKey,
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
                          '编辑身体资料',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '字段均可留空；当前体重自动同步自「身体变化」',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  BodyTraceSheetCloseButton(
                    onTap: _saving ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 7),
                child: Text(
                  '性别',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (code, label) in const [
                    ('female', '女'),
                    ('male', '男'),
                    ('other', '其他'),
                    (null, '留空'),
                  ])
                    BodyTraceSoftChip(
                      label: label,
                      selected: _gender == code,
                      onTap: _saving
                          ? null
                          : () => setState(() => _gender = code),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '身高',
                      initialValue: initialHeightText,
                      hintText: '例如 176',
                      suffixText: 'cm',
                      enabled: !_saving,
                      tabularNumbers: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (raw) => _validateNumber(raw, 50, 280),
                      onSaved: (raw) =>
                          _height = double.tryParse(raw?.trim() ?? ''),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '目标体重',
                      initialValue: initialTargetText,
                      hintText: '例如 75.0',
                      suffixText: 'kg',
                      enabled: !_saving,
                      tabularNumbers: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (raw) => _validateNumber(raw, 20, 500),
                      onSaved: (raw) =>
                          _targetWeight = double.tryParse(raw?.trim() ?? ''),
                    ),
                  ),
                ],
              ),

              if (_saveError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _saveError!,
                  style: TextStyle(fontSize: 12, color: tokens.coral),
                ),
              ],
              const SizedBox(height: 18),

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
                    : const Text('保存资料'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Editorial preview sheet for the upcoming BodyTrace Pro membership (Phase 3C).
Future<void> showProPreviewSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final tokens = ctx.tokens;
      return BodyTraceSheetFrame(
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          gradient: tokens.proBookmarkGradient,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '✦ BODYTRACE PRO · 筹备中',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.proGoldInk,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '把每日轻盈感延伸到每一处',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Feature roadmap cards
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  _ProFeatureItem(
                    icon: Icons.favorite_outline_rounded,
                    iconBg: tokens.peachSoft,
                    iconColor: tokens.peach,
                    title: '健康数据自动同步',
                    subtitle: '体脂秤与血压计记录自动幂等写入，免手输',
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _ProFeatureItem(
                    icon: Icons.widgets_outlined,
                    iconBg: tokens.sageSoft,
                    iconColor: tokens.sage,
                    title: '桌面与锁屏手账小组件',
                    subtitle: '桌面直看剩余热量与补剂进度，轻点直达拍记',
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _ProFeatureItem(
                    icon: Icons.palette_outlined,
                    iconBg: tokens.lavenderSoft,
                    iconColor: tokens.lavender,
                    title: '90 天健康周报与手账皮肤',
                    subtitle: '奶油胶、牛皮纸质感皮肤与 Markdown / CSV 导出',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: tokens.sageSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const StickerHero(
                    assetPath: StickerAssets.profile,
                    size: 32,
                    showSparkles: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '核心饮食、补剂、力量训练与本机 DeepSeek AI 永久免费，绝不套收费墙。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    },
  );
}

class _ProFeatureItem extends StatelessWidget {
  const _ProFeatureItem({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 17, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Editorial confirmation bottom sheet replacing harsh stock Material alerts.
Future<bool> showProfileConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  String? note,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool destructive = false,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final tokens = ctx.tokens;
      return BodyTraceSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: destructive ? tokens.coral : tokens.inkPrimary,
                    ),
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(ctx).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: tokens.inkSecondary,
              ),
            ),
            if (note != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: tokens.canvas,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  note,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: TextButton.styleFrom(
                      backgroundColor: tokens.pill,
                      foregroundColor: tokens.inkPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 13.5),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      cancelLabel,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    style: TextButton.styleFrom(
                      backgroundColor: destructive
                          ? tokens.coralSoft
                          : tokens.charcoal,
                      foregroundColor: destructive
                          ? tokens.coral
                          : tokens.inkOnDark,
                      padding: const EdgeInsets.symmetric(vertical: 13.5),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      confirmLabel,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result == true;
}

/// Editorial 2-step checkbox confirmation bottom sheet for 7-day grace-period
/// account deletion (`DELETE /api/v1/account`).
Future<bool> showAccountDeletionConfirmSheet(
  BuildContext context, {
  String? accountLabel,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AccountDeletionConfirmSheet(accountLabel: accountLabel),
  );
  return result == true;
}

class _AccountDeletionConfirmSheet extends StatefulWidget {
  const _AccountDeletionConfirmSheet({this.accountLabel});

  final String? accountLabel;

  @override
  State<_AccountDeletionConfirmSheet> createState() =>
      _AccountDeletionConfirmSheetState();
}

class _AccountDeletionConfirmSheetState
    extends State<_AccountDeletionConfirmSheet> {
  bool _acknowledged = false;

  String? get _safeAccountLabel {
    final raw = widget.accountLabel?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.toLowerCase().endsWith('.invalid')) return null;
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final label = _safeAccountLabel;

    return BodyTraceSheetFrame(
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
                      '申请注销账号',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.coral,
                      ),
                    ),
                    if (label != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '当前账号：$label',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Borderless 3-rule explanation card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                _AccountDeletionRuleRow(
                  icon: Icons.devices_outlined,
                  iconBg: tokens.pill,
                  iconColor: tokens.inkSecondary,
                  title: '立即退出并清理本机数据',
                  description:
                      '立即退出当前设备，并同步清除本机保存的 AI 密钥、离线快照、贴纸缓存与本地提醒。',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(),
                ),
                _AccountDeletionRuleRow(
                  icon: Icons.schedule_rounded,
                  iconBg: tokens.sageSoft,
                  iconColor: tokens.sage,
                  title: '进入 7 天注销冷静期',
                  description: '7 天内使用原手机号或邮箱重新登录，自动撤销注销并恢复全部记录。',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(),
                ),
                _AccountDeletionRuleRow(
                  icon: Icons.person_off_outlined,
                  iconBg: tokens.coralSoft,
                  iconColor: tokens.coral,
                  title: '期满正式封存并释放账号',
                  description:
                      '满 7 天未登录正式封存账号、释放手机号/邮箱并解除关联绑定；此后同号登录为全新账号。',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Tap-friendly acknowledgment checkbox row
          Semantics(
            checked: _acknowledged,
            button: true,
            label: '我已知晓上述规则，确认申请注销当前账号',
            child: Material(
              color: _acknowledged ? tokens.coralSoft : tokens.pill,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('account-delete-ack-checkbox'),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _acknowledged = !_acknowledged);
                },
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _acknowledged
                              ? tokens.coral
                              : tokens.pillMuted,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: _acknowledged
                            ? Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: tokens.inkOnDark,
                              )
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '我已知晓上述规则，确认申请注销当前账号',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            color: _acknowledged
                                ? tokens.coral
                                : tokens.inkPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),

          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.pill,
                    foregroundColor: tokens.inkPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 13.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '我再想想',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextButton(
                  key: const ValueKey('account-delete-confirm-btn'),
                  onPressed: _acknowledged
                      ? () {
                          HapticFeedback.mediumImpact();
                          Navigator.of(context).pop(true);
                        }
                      : null,
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.coralSoft,
                    foregroundColor: tokens.coral,
                    disabledBackgroundColor: tokens.pillMuted,
                    disabledForegroundColor: tokens.inkMuted,
                    padding: const EdgeInsets.symmetric(vertical: 13.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '申请注销账号',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AccountDeletionRuleRow extends StatelessWidget {
  const _AccountDeletionRuleRow({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Unified sheet for editing the debug server base URL.
Future<String?> showServerUrlEditorSheet(
  BuildContext context, {
  required String currentUrl,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ServerUrlEditorSheet(currentUrl: currentUrl),
  );
}

class _ServerUrlEditorSheet extends StatefulWidget {
  const _ServerUrlEditorSheet({required this.currentUrl});

  final String currentUrl;

  @override
  State<_ServerUrlEditorSheet> createState() => _ServerUrlEditorSheetState();
}

class _ServerUrlEditorSheetState extends State<_ServerUrlEditorSheet> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.currentUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = '请输入完整的 HTTP 或 HTTPS 服务端地址。');
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return BodyTraceSheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'BodyTrace 服务端地址',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          BodyTraceLabeledField(
            label: 'Base URL',
            controller: _ctrl,
            hintText: 'https://your-domain.com',
            errorText: _errorText,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.pill,
                    foregroundColor: tokens.inkPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 13.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '取消',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _submit,
                  child: const Text('保存'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
