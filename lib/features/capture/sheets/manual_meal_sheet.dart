import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 手动快速记餐预设条目模型（包含默认克数与每 100g 宏量营养素）。
class QuickFoodPreset {
  const QuickFoodPreset({
    required this.name,
    required this.grams,
    required this.kcal100,
    required this.protein100,
    required this.carbs100,
    required this.fat100,
  });

  final String name;
  final double grams;
  final double kcal100;
  final double protein100;
  final double carbs100;
  final double fat100;
}

/// 手动记一笔底部弹窗内置的常用餐食快捷预设。
const defaultQuickFoodPresets = <QuickFoodPreset>[
  QuickFoodPreset(
    name: '鲜肉生煎包',
    grams: 120,
    kcal100: 266,
    protein100: 12.6,
    carbs100: 32.0,
    fat100: 9.8,
  ),
  QuickFoodPreset(
    name: '鸡胸肉蔬菜沙拉',
    grams: 280,
    kcal100: 173,
    protein100: 15.0,
    carbs100: 10.2,
    fat100: 5.1,
  ),
  QuickFoodPreset(
    name: '炙烤三文鱼配青柠',
    grams: 220,
    kcal100: 279,
    protein100: 21.3,
    carbs100: 10.9,
    fat100: 12.0,
  ),
  QuickFoodPreset(
    name: '冰美式 / 燕麦拿铁',
    grams: 300,
    kcal100: 42,
    protein100: 1.4,
    carbs100: 6.2,
    fat100: 1.2,
  ),
];

/// 去边框手账风「手动记一笔」营养快照底部弹窗。
///
/// 仅将本次餐食按独立营养快照记入指定餐次，不污染个人食物库；
/// 提供实时折算总热量大字预览、横向全宽预设芯片与零截断三列宏量输入。
class ManualMealSheet extends ConsumerStatefulWidget {
  const ManualMealSheet({
    super.key,
    required this.mealType,
    required this.initialName,
  });

  /// 本次手动记餐的目标餐次。
  final MealType mealType;

  /// 从输入台带入的初始食物名称。
  final String initialName;

  @override
  ConsumerState<ManualMealSheet> createState() => _ManualMealSheetState();
}

class _ManualMealSheetState extends ConsumerState<ManualMealSheet> {
  late final TextEditingController _nameCtrl;
  final _gramsCtrl = TextEditingController(text: '200');
  final _kcalCtrl = TextEditingController(text: '165');
  final _proteinCtrl = TextEditingController(text: '14');
  final _carbsCtrl = TextEditingController(text: '18');
  final _fatCtrl = TextEditingController(text: '5');
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _gramsCtrl.dispose();
    _kcalCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  /// 一键套用顶部快捷预设至各输入控制器。
  void _applyPreset(QuickFoodPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      _nameCtrl.text = preset.name;
      _gramsCtrl.text = preset.grams.round().toString();
      _kcalCtrl.text = preset.kcal100.round().toString();
      _proteinCtrl.text = NutritionMath.formatNumber(preset.protein100);
      _carbsCtrl.text = NutritionMath.formatNumber(preset.carbs100);
      _fatCtrl.text = NutritionMath.formatNumber(preset.fat100);
    });
  }

  /// 根据当前食用克数实时折算每 100g 指标值。
  String _scaled(TextEditingController per100Ctrl) {
    final g = double.tryParse(_gramsCtrl.text.trim());
    final v = double.tryParse(per100Ctrl.text.trim());
    if (g == null || !g.isFinite || g <= 0 || v == null || !v.isFinite || v < 0) {
      return '-';
    }
    return NutritionMath.formatNumber(NutritionMath.scaleFromPer100g(v, g));
  }

  /// 解析选填的宏量营养素（留空按 0 处理，合法区间 0–200g/100g）。
  static double? _parseOptionalMacro(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 200) {
      return null;
    }
    return parsed;
  }

  /// 校验输入并提交单次营养快照记餐。
  Future<void> _saveMeal() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    final grams = double.tryParse(_gramsCtrl.text.trim());
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    final protein = _parseOptionalMacro(_proteinCtrl.text);
    final carbs = _parseOptionalMacro(_carbsCtrl.text);
    final fat = _parseOptionalMacro(_fatCtrl.text);

    if (name.isEmpty ||
        grams == null ||
        !grams.isFinite ||
        grams < 1 ||
        grams > 5000 ||
        kcal == null ||
        !kcal.isFinite ||
        kcal < 0 ||
        kcal > 2000) {
      setState(() => _error = '请填写食物名称、份量（1–5000g）与每 100g 热量（0–2000）。');
      return;
    }
    if (protein == null || carbs == null || fat == null) {
      setState(() => _error = '每 100g 蛋白、碳水、脂肪请填写 0–200 之间的数值。');
      return;
    }

    // 记录提交前会话指纹，防止请求期间账号切换造成错位提示
    final session = ref.read(bodyTraceControllerProvider);
    final route = ModalRoute.of(context);
    String? unconfirmed;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .logQuickSnapshotMeal(
            mealType: widget.mealType,
            name: name,
            grams: grams,
            caloriesPer100g: kcal,
            proteinPer100g: protein,
            carbsPer100g: carbs,
            fatPer100g: fat,
          );
    } on MealSaveUnconfirmed catch (error) {
      unconfirmed = error.message;
    } catch (error) {
      if (!mounted || route?.isCurrent != true) return;
      setState(() {
        _saving = false;
        _error = formatUserError(error, fallback: '保存失败，请稍后重试。');
      });
      return;
    }
    if (!mounted || route?.isCurrent != true) return;
    final current = ref.read(bodyTraceControllerProvider);
    if (session.mode != current.mode ||
        session.user?.id != current.user?.id ||
        session.baseUrl != current.baseUrl) {
      return;
    }
    if (unconfirmed == null) HapticFeedback.lightImpact();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop(true);
    messenger.showSnackBar(SnackBar(content: Text(unconfirmed ?? '餐食已保存')));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 精细化 select 仅监听日期与食物写入忙碌态
    final (selectedDate, today, foodWriteBusy) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (s.selectedDate, s.today, s.foodWriteBusy),
      ),
    );
    final future = BizDate.isFuture(selectedDate, referenceToday: today);
    final isToday = selectedDate == today;
    final busy = _saving || foodWriteBusy;

    return PopScope(
      canPop: !busy,
      child: BodyTraceSheetFrame(
        backgroundColor: tokens.canvas,
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '手动记一笔',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '仅记入本次${widget.mealType.label} · 不存入个人食物库',
                        style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  backgroundColor: tokens.card,
                  onTap: busy ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 全出血横向快捷预设条（clipBehavior: Clip.none 避免右侧硬裁切）
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: defaultQuickFoodPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final item = defaultQuickFoodPresets[index];
                  return BodyTraceSoftChip(
                    label: '${item.name} · ${item.grams.round()}g',
                    backgroundColor: tokens.card,
                    foregroundColor: tokens.inkPrimary,
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    onTap: busy ? null : () => _applyPreset(item),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            AiryCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 顶部空气感大字实时预计摄入热量与三宏量预览
                  Column(
                    children: [
                      Text(
                        '本份预计摄入',
                        style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _scaled(_kcalCtrl),
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'kcal',
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '蛋白 ${_scaled(_proteinCtrl)}g · 碳水 ${_scaled(_carbsCtrl)}g · 脂肪 ${_scaled(_fatCtrl)}g',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 14),

                  BodyTraceLabeledField(
                    fieldKey: const ValueKey('manual_name_input'),
                    label: '食物名称',
                    controller: _nameCtrl,
                    enabled: !busy,
                    hintText: '例如：鲜肉生煎包 / 鸡胸肉沙拉',
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: BodyTraceLabeledField(
                          fieldKey: const ValueKey('manual_grams_input'),
                          label: '本次食用份量',
                          controller: _gramsCtrl,
                          enabled: !busy,
                          compact: true,
                          tabularNumbers: true,
                          suffixText: 'g',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() => _error = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: BodyTraceLabeledField(
                          fieldKey: const ValueKey('manual_kcal_input'),
                          label: '每 100g 热量',
                          controller: _kcalCtrl,
                          enabled: !busy,
                          compact: true,
                          tabularNumbers: true,
                          suffixText: 'kcal',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() => _error = null),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Row(
                      children: [
                        Text(
                          '每 100g 营养素（选填）',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkMuted,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '单位 g',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _CompactMacroInput(
                          label: '蛋白质',
                          controller: _proteinCtrl,
                          enabled: !busy,
                          onChanged: () => setState(() => _error = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _CompactMacroInput(
                          label: '碳水',
                          controller: _carbsCtrl,
                          enabled: !busy,
                          onChanged: () => setState(() => _error = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _CompactMacroInput(
                          label: '脂肪',
                          controller: _fatCtrl,
                          enabled: !busy,
                          onChanged: () => setState(() => _error = null),
                        ),
                      ),
                    ],
                  ),

                  if (future) ...[
                    const SizedBox(height: 10),
                    Text(
                      '不能记录未来日期的饮食。',
                      style: TextStyle(fontSize: 12, color: tokens.coral),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(fontSize: 12, color: tokens.coral),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy || future ? null : _saveMeal,
                    child: Text(
                      _saving
                          ? '正在贴进口袋...'
                          : isToday
                          ? '确认贴进今日${widget.mealType.label}'
                          : '确认贴进 ${BizDate.displayMonthDay(selectedDate)} ${widget.mealType.label}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 三列并排的无边框柔底营养素输入单元。
class _CompactMacroInput extends StatelessWidget {
  const _CompactMacroInput({
    required this.label,
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: tokens.pill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: tokens.inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          TextField(
            controller: controller,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => onChanged(),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
              fontFeatures: AppTheme.tabularNums,
            ),
            decoration: const InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}
