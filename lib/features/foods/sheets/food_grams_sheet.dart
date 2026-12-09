import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../food_widgets.dart';

/// 打开个人食物库条目的无边框食用克数确认底部弹窗。
///
/// 当 [allowMealPicker] 为 `true` 时（例如从「我的食物库」管理页直接记餐），
/// 额外展示四餐次切换胶囊。成功落库后返回确认提示文案，取消则返回 `null`。
Future<String?> showFoodGramsSheet(
  BuildContext context, {
  required FoodItem food,
  required MealType meal,
  required String date,
  bool allowMealPicker = false,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => FoodGramsSheet(
    food: food,
    meal: meal,
    date: date,
    allowMealPicker: allowMealPicker,
  ),
);

/// 个人食物库条目食用份量与实时营养预览底部弹窗。
class FoodGramsSheet extends ConsumerStatefulWidget {
  const FoodGramsSheet({
    super.key,
    required this.food,
    required this.meal,
    required this.date,
    this.allowMealPicker = false,
  });

  final FoodItem food;
  final MealType meal;
  final String date;
  final bool allowMealPicker;

  @override
  ConsumerState<FoodGramsSheet> createState() => _FoodGramsSheetState();
}

class _FoodGramsSheetState extends ConsumerState<FoodGramsSheet> {
  late final TextEditingController _input;
  late MealType _meal;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _meal = widget.meal;
    final serving = widget.food.servingGrams ?? 100.0;
    _input = TextEditingController(
      text: serving == serving.truncateToDouble()
          ? serving.toInt().toString()
          : serving.toString(),
    );
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// 按当前克数将该食物记入目标餐次。
  Future<void> _save(double grams) async {
    if (_saving) return;
    final route = ModalRoute.of(context);
    var message = '已记入${_meal.label}';
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .logMealFromFood(
            food: widget.food,
            mealType: _meal,
            grams: grams,
          );
    } on MealSaveUnconfirmed catch (error) {
      message = error.message;
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = foodErrorMessage(error);
          _saving = false;
        });
      }
      return;
    }
    if (mounted && route?.isCurrent == true) Navigator.pop(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (selectedDate, today, foodWriteBusy) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (s.selectedDate, s.today, s.foodWriteBusy),
      ),
    );
    final food = widget.food;
    final value = double.tryParse(_input.text.trim());
    final valid =
        value != null && value.isFinite && value >= 1 && value <= 5000;
    final sameDay =
        selectedDate == widget.date &&
        !BizDate.isFuture(widget.date, referenceToday: today);
    final isToday = widget.date == today;
    final busy = foodWriteBusy || _saving;

    String scaled(double n) =>
        valid ? foodNumber(NutritionMath.scaleFromPer100g(n, value)) : '-';

    void selectGrams(String text) => setState(() {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _error = null;
    });

    final currentTrim = _input.text.trim();
    final servingText = food.servingGrams == null
        ? null
        : foodNumber(food.servingGrams);
    final submitLabel = isToday
        ? '贴进${_meal.label}'
        : '贴进 ${BizDate.displayMonthDay(widget.date)} ${_meal.label}';

    return PopScope(
      canPop: !busy,
      child: BodyTraceSheetFrame(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        food.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '每 100g · ${foodNumber(food.calories)} kcal',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                BodyTraceSheetCloseButton(
                  onTap: busy ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (widget.allowMealPicker) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Text(
                  isToday
                      ? '记入今日餐次'
                      : '记入 ${BizDate.displayMonthDay(widget.date)} 餐次',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < MealType.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _MealSlotChoicePill(
                        label: MealType.values[i].label,
                        selected: _meal == MealType.values[i],
                        onTap: busy
                            ? null
                            : () => setState(() {
                                _meal = MealType.values[i];
                                _error = null;
                              }),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 12),
            BodyTraceLabeledField(
              fieldKey: const ValueKey('food_grams_input'),
              label: '食用克数',
              controller: _input,
              enabled: !busy,
              compact: true,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              tabularNumbers: true,
              suffixText: 'g',
              errorText: valid ? null : '请输入 1–5000g',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  if (food.servingGrams != null && servingText != null) ...[
                    BodyTraceSoftChip(
                      label: '1 份 (${servingText}g)',
                      selected:
                          currentTrim == servingText ||
                          currentTrim == food.servingGrams.toString(),
                      backgroundColor: tokens.sageSoft,
                      foregroundColor: tokens.sage,
                      onTap: busy ? null : () => selectGrams(servingText),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final g in const [50, 100, 150, 200]) ...[
                    if (g != 50) const SizedBox(width: 8),
                    BodyTraceSoftChip(
                      label: '${g}g',
                      selected: currentTrim == '$g',
                      onTap: busy ? null : () => selectGrams('$g'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            BodyTraceNutritionStrip(
              calories: scaled(food.calories),
              protein: scaled(food.protein),
              carbs: scaled(food.carbs),
              fat: scaled(food.fat),
            ),
            if (!sameDay) ...[
              const SizedBox(height: 8),
              Text(
                '记录日期已变化，请回到记餐页重新选择。',
                style: TextStyle(fontSize: 12, color: tokens.coral),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(fontSize: 12, color: tokens.coral),
              ),
            ],
            const SizedBox(height: 14),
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
              onPressed: valid && !busy && sameDay ? () => _save(value) : null,
              child: Text(submitLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// 份量确认弹窗内的四餐次选择药丸按钮。
class _MealSlotChoicePill extends StatelessWidget {
  const _MealSlotChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: onTap == null
          ? tokens.pillMuted
          : (selected ? tokens.charcoal : tokens.pill),
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: onTap == null
                  ? tokens.inkMuted
                  : (selected ? tokens.inkOnDark : tokens.inkSecondary),
            ),
          ),
        ),
      ),
    );
  }
}
