import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/deepseek_config.dart';
import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../ai/deepseek_config_sheet.dart';
import 'food_widgets.dart';

typedef FoodEditorResult = ({FoodItem food, bool logNow, double? logGrams});

Future<FoodEditorResult?> showFoodEditor(
  BuildContext context, {
  FoodItem? food,
  String initialName = '',
  MealType? mealType,
}) => showModalBottomSheet<FoodEditorResult>(
  context: context,
  enableDrag: food != null,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) =>
      _FoodEditor(food: food, initialName: initialName, mealType: mealType),
);

class _FoodEditor extends ConsumerStatefulWidget {
  const _FoodEditor({this.food, required this.initialName, this.mealType});
  final FoodItem? food;
  final String initialName;
  final MealType? mealType;
  @override
  ConsumerState<_FoodEditor> createState() => _FoodEditorState();
}

enum _Field {
  name('名称'),
  brand('品牌（选填）'),
  calories('热量（kcal）'),
  protein('蛋白质（g）'),
  carbs('碳水（g）'),
  fat('脂肪（g）'),
  serving('一份的克数（选填）');

  const _Field(this.label);
  final String label;
  bool get numeric => index >= calories.index;
}

class _FoodEditorState extends ConsumerState<_FoodEditor> {
  final _form = GlobalKey<FormState>();
  late final Map<_Field, TextEditingController> _inputs;
  late final TextEditingController _logGramsInput;
  bool _logAfterSave = false;
  bool _logGramsManual = false;
  bool _saving = false;
  String? _error;
  CancelToken? _prefill;
  String? _basis;
  final _edited = <_Field>{};

  @override
  void initState() {
    super.initState();
    final food = widget.food;
    final values = {
      _Field.name: food?.name ?? widget.initialName,
      _Field.brand: food?.brand,
      _Field.calories: food?.calories,
      _Field.protein: food?.protein,
      _Field.carbs: food?.carbs,
      _Field.fat: food?.fat,
      _Field.serving: food?.servingGrams,
    };
    _inputs = values.map(
      (key, value) =>
          MapEntry(key, TextEditingController(text: value?.toString() ?? '')),
    );
    _logGramsInput = TextEditingController(
      text: _defaultLogGramsText(),
    );
  }

  @override
  void dispose() {
    _prefill?.cancel();
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    _logGramsInput.dispose();
    super.dispose();
  }

  String _defaultLogGramsText() {
    final serving = double.tryParse(_inputs[_Field.serving]!.text.trim());
    if (serving != null && serving.isFinite && serving >= 1 && serving <= 5000) {
      return foodNumber(serving);
    }
    return '100';
  }

  void _syncDefaultLogGrams() {
    if (_logGramsManual) return;
    final next = _defaultLogGramsText();
    if (_logGramsInput.text != next) {
      _logGramsInput.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  void _cancelFill() {
    _prefill?.cancel();
    _prefill = null;
  }

  Future<void> _fill() async {
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final conversation = ctrl.ai;
    final name = _inputs[_Field.name]!.text.trim();
    final brand = _inputs[_Field.brand]!.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请先填写食物名称');
      return;
    }
    if (!ref.read(bodyTraceControllerProvider).isDemo &&
        ctrl.aiConfig == null) {
      await showDeepSeekConfig(context);
      return;
    }
    _cancelFill();
    final token = CancelToken();
    final initial = _inputs.map((key, input) => MapEntry(key, input.text));
    _edited.clear();
    setState(() {
      _prefill = token;
      _error = null;
      _basis = null;
    });
    try {
      final estimate = await ctrl.prefillAi(name, brand, token);
      if (!mounted || _prefill != token || token.isCancelled) return;
      final draft = estimate.items.single;
      final f = draft.food;
      final values = {
        _Field.calories: f.calories,
        _Field.protein: f.protein,
        _Field.carbs: f.carbs,
        _Field.fat: f.fat,
        _Field.serving: f.servingGrams ?? draft.grams,
      };
      for (final entry in values.entries) {
        if (!_edited.contains(entry.key) &&
            _inputs[entry.key]!.text == initial[entry.key]) {
          _inputs[entry.key]!.text = NutritionMath.formatNumber(entry.value);
        }
      }
      _syncDefaultLogGrams();
      _basis = [
        draft.assumption,
        if (estimate.searchWarning != null &&
            estimate.searchWarning!.isNotEmpty)
          estimate.searchWarning!
        else if (!ref.read(bodyTraceControllerProvider).isDemo &&
            estimate.webSearchUsed &&
            estimate.sources.isEmpty)
          '网页搜索无结果',
      ].where((s) => s.trim().isNotEmpty).join(' ');
    } catch (e) {
      if (mounted && _prefill == token && ctrl.ai == conversation) {
        _error = e is AiError ? e.message : '帮填失败，请重试。';
      }
    } finally {
      if (mounted && _prefill == token) setState(() => _prefill = null);
    }
  }

  String? _validate(_Field field, String? raw) {
    final text = raw?.trim() ?? '';
    if (field == _Field.name) {
      return text.isEmpty || text.length > 100 ? '名称须为 1–100 字' : null;
    }
    if (field == _Field.brand) return text.length > 50 ? '品牌最多 50 字' : null;
    if (text.isEmpty && field != _Field.calories) return null;
    final value = double.tryParse(text);
    final (min, max) = switch (field) {
      _Field.calories => (0, 2000),
      _Field.serving => (1, 5000),
      _ => (0, 200),
    };
    return value == null || !value.isFinite || value < min || value > max
        ? '请输入 $min–$max 之间的数值'
        : null;
  }

  String? _validateLogGrams(String? raw) {
    final value = double.tryParse(raw?.trim() ?? '');
    if (value == null || !value.isFinite || value < 1 || value > 5000) {
      return '请输入 1–5000 之间的克数';
    }
    return null;
  }

  Future<void> _save(bool logNow) async {
    if (_saving || !_form.currentState!.validate()) return;
    double? parsedLogGrams;
    if (logNow) {
      parsedLogGrams = double.tryParse(_logGramsInput.text.trim());
      if (parsedLogGrams == null ||
          !parsedLogGrams.isFinite ||
          parsedLogGrams < 1 ||
          parsedLogGrams > 5000) {
        setState(() => _error = '本次食用克数须在 1–5000 之间');
        return;
      }
    }
    _cancelFill();
    setState(() {
      _saving = true;
      _error = null;
    });
    String value(_Field field) => _inputs[field]!.text.trim();
    double? number(_Field field) => double.tryParse(value(field));
    final payload = FoodCreatePayload(
      name: value(_Field.name),
      brand: value(_Field.brand),
      calories: number(_Field.calories)!,
      protein: number(_Field.protein) ?? 0,
      carbs: number(_Field.carbs) ?? 0,
      fat: number(_Field.fat) ?? 0,
      servingGrams: number(_Field.serving),
    );
    try {
      final controller = ref.read(bodyTraceControllerProvider.notifier);
      final food = widget.food;
      if (food != null) {
        var saved = food;
        final patch = FoodPatchPayload.changes(food, payload);
        if (patch.toJson().isNotEmpty) {
          saved = await controller.updateFood(food.id, patch);
        }
        if (mounted) {
          Navigator.pop(context, (food: saved, logNow: false, logGrams: null));
        }
      } else {
        final created = await controller.createFood(payload);
        if (mounted) {
          Navigator.pop(context, (
            food: created,
            logNow: logNow,
            logGrams: parsedLogGrams,
          ));
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = foodErrorMessage(error);
        });
      }
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    final food = widget.food!;
    final tokens = context.tokens;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: tokens.card,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BodyTraceTokens.cardRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '删除「${food.name}」？',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '已记录的历史饮食会保留当时的名称和营养快照。',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    style: TextButton.styleFrom(
                      backgroundColor: tokens.pill,
                      foregroundColor: tokens.inkPrimary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      '取消',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: TextButton.styleFrom(
                      backgroundColor: tokens.coralSoft,
                      foregroundColor: tokens.coral,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      '确认删除',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(bodyTraceControllerProvider.notifier).deleteFood(food.id);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = foodErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final busy = _saving || state.foodWriteBusy;
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
    final canLogNow = widget.food == null && widget.mealType != null;
    final effectiveLogNow = canLogNow && !future && _logAfterSave;
    final caloriesPer100 = double.tryParse(_inputs[_Field.calories]!.text.trim());
    final logGrams = double.tryParse(_logGramsInput.text.trim());
    final previewKcal =
        caloriesPer100 != null &&
            caloriesPer100.isFinite &&
            caloriesPer100 >= 0 &&
            logGrams != null &&
            logGrams.isFinite &&
            logGrams >= 1 &&
            logGrams <= 5000
        ? foodNumber(NutritionMath.scaleFromPer100g(caloriesPer100, logGrams))
        : null;
    final servingValue = double.tryParse(_inputs[_Field.serving]!.text.trim());
    final servingChipText =
        servingValue != null &&
            servingValue.isFinite &&
            servingValue >= 1 &&
            servingValue <= 5000
        ? foodNumber(servingValue)
        : null;

    void selectLogGrams(String text) => setState(() {
      _logGramsManual = true;
      _logGramsInput.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _error = null;
    });

    return PopScope(
      canPop: !busy,
      child: BodyTraceSheetFrame(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        footer: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: tokens.coral),
                ),
                const SizedBox(height: 8),
              ],
              if (busy) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    backgroundColor: tokens.pill,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              FilledButton(
                onPressed: busy ? null : () => _save(effectiveLogNow),
                child: Text(
                  widget.food != null
                      ? '保存修改'
                      : effectiveLogNow
                      ? '存入并记入${widget.mealType!.label}'
                      : '存入食物库',
                ),
              ),
              if (widget.food != null)
                TextButton(
                  onPressed: busy ? null : _delete,
                  child: Text(
                    '删除食物',
                    style: TextStyle(color: tokens.coral),
                  ),
                ),
            ],
          ),
        ),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.food == null ? '新建自定义食物' : '编辑食物',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  BodyTraceSheetCloseButton(
                    onTap: busy ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              for (final field in _Field.values) ...[
                const SizedBox(height: 10),
                if (field == _Field.calories) ...[
                  Row(
                    children: [
                      Text(
                        '每 100g 的营养',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const Spacer(),
                      BodyTraceSoftChip(
                        label: _prefill == null ? 'AI 帮填' : '取消帮填',
                        icon: Icons.auto_awesome,
                        backgroundColor: tokens.blueSoft,
                        foregroundColor: tokens.blue,
                        fontSize: 12,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        onTap: busy
                            ? null
                            : _prefill == null
                            ? _fill
                            : () => setState(_cancelFill),
                      ),
                    ],
                  ),
                  if (_basis != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _basis!,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
                BodyTraceLabeledField(
                  label: field.label,
                  controller: _inputs[field],
                  enabled: !busy,
                  compact: true,
                  tabularNumbers: field.numeric,
                  keyboardType: field.numeric
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  textInputAction: field == _Field.serving && !effectiveLogNow
                      ? TextInputAction.done
                      : TextInputAction.next,
                  validator: (text) => _validate(field, text),
                  onChanged: (_) {
                    if (field == _Field.name || field == _Field.brand) {
                      setState(() {
                        _cancelFill();
                        _basis = null;
                      });
                    } else {
                      _edited.add(field);
                      if (field == _Field.serving) {
                        _syncDefaultLogGrams();
                      }
                      if (effectiveLogNow &&
                          (field == _Field.calories ||
                              field == _Field.serving)) {
                        setState(() {});
                      }
                    }
                  },
                ),
              ],
              if (canLogNow) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        key: const ValueKey('food_editor_log_now_toggle'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: busy || future
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _logAfterSave = !_logAfterSave;
                                  if (_logAfterSave) {
                                    _syncDefaultLogGrams();
                                  }
                                });
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: effectiveLogNow
                                      ? tokens.charcoal
                                      : tokens.pill,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: effectiveLogNow
                                    ? Icon(
                                        Icons.check_rounded,
                                        size: 13.5,
                                        color: tokens.inkOnDark,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '保存后顺手记入${widget.mealType!.label}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: future
                                            ? tokens.inkMuted
                                            : tokens.inkPrimary,
                                      ),
                                    ),
                                    Text(
                                      future
                                          ? '未来日期不能记餐，仅可存入食物库'
                                          : '勾选后可确认本次食用克数',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (effectiveLogNow && previewKcal != null)
                                Text(
                                  '约 $previewKcal kcal',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.sage,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (effectiveLogNow) ...[
                        const SizedBox(height: 10),
                        BodyTraceLabeledField(
                          fieldKey: const ValueKey(
                            'food_editor_log_grams_input',
                          ),
                          label: '本次食用克数',
                          controller: _logGramsInput,
                          enabled: !busy,
                          compact: true,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          tabularNumbers: true,
                          suffixText: 'g',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textInputAction: TextInputAction.done,
                          validator: _validateLogGrams,
                          onChanged: (_) => setState(() {
                            _logGramsManual = true;
                            _error = null;
                          }),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          child: Row(
                            children: [
                              if (servingChipText != null) ...[
                                BodyTraceSoftChip(
                                  label: '1 份 (${servingChipText}g)',
                                  selected:
                                      _logGramsInput.text.trim() ==
                                      servingChipText,
                                  backgroundColor: tokens.sageSoft,
                                  foregroundColor: tokens.sage,
                                  fontSize: 11.5,
                                  onTap: busy
                                      ? null
                                      : () => selectLogGrams(servingChipText),
                                ),
                                const SizedBox(width: 6),
                              ],
                              for (final g in const [50, 100, 150, 200]) ...[
                                if (g != 50) const SizedBox(width: 6),
                                BodyTraceSoftChip(
                                  label: '${g}g',
                                  selected: _logGramsInput.text.trim() == '$g',
                                  backgroundColor: tokens.card,
                                  fontSize: 11.5,
                                  onTap: busy
                                      ? null
                                      : () => selectLogGrams('$g'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}
