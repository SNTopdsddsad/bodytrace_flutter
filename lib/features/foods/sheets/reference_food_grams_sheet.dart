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

/// 打开中国食物成分表条目的无边框食用克数确认底部弹窗。
///
/// 支持 `1–5000g` 自由输入、快捷份量胶囊与「顺便存入我的食物库」开关（默认关闭以保持个人库整洁）。
Future<String?> showReferenceFoodGramsSheet(
  BuildContext context, {
  required ReferenceFoodItem item,
  required MealType meal,
  required String date,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => ReferenceFoodGramsSheet(item: item, meal: meal, date: date),
);

/// 中国食物成分表参考食物份量确认与落库底部弹窗。
class ReferenceFoodGramsSheet extends ConsumerStatefulWidget {
  const ReferenceFoodGramsSheet({
    super.key,
    required this.item,
    required this.meal,
    required this.date,
  });

  final ReferenceFoodItem item;
  final MealType meal;
  final String date;

  @override
  ConsumerState<ReferenceFoodGramsSheet> createState() =>
      _ReferenceFoodGramsSheetState();
}

class _ReferenceFoodGramsSheetState
    extends ConsumerState<ReferenceFoodGramsSheet> {
  final _input = TextEditingController(text: '100');
  bool _saveToLibrary = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// 根据是否勾选「存入我的食物库」选择防重入库记餐或单次营养快照记餐。
  Future<void> _save(double grams) async {
    if (_saving) return;
    final route = ModalRoute.of(context);
    final item = widget.item;
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final saveToLib = _saveToLibrary;
    var message = saveToLib
        ? '已存入食物库并记入${widget.meal.label}'
        : '已记入${widget.meal.label}';
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (saveToLib) {
        await ctrl.logReferenceFood(
          reference: item,
          mealType: widget.meal,
          grams: grams,
        );
      } else {
        await ctrl.logQuickSnapshotMeal(
          mealType: widget.meal,
          name: item.name,
          grams: grams,
          caloriesPer100g: item.calories ?? 0,
          proteinPer100g: item.protein ?? 0,
          carbsPer100g: item.carbs ?? 0,
          fatPer100g: item.fat ?? 0,
        );
      }
    } on MealSaveUnconfirmed catch (error) {
      message = saveToLib ? '食物已存入个人库。${error.message}' : error.message;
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
    final item = widget.item;
    final value = double.tryParse(_input.text.trim());
    final valid =
        value != null && value.isFinite && value >= 1 && value <= 5000;
    final sameDay =
        selectedDate == widget.date &&
        !BizDate.isFuture(widget.date, referenceToday: today);
    final isToday = widget.date == today;
    final busy = foodWriteBusy || _saving;

    String scaled(double? n) => (valid && n != null)
        ? foodNumber(NutritionMath.scaleFromPer100g(n, value))
        : '-';

    void selectGrams(String text) => setState(() {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _error = null;
    });

    final currentTrim = _input.text.trim();
    final submitLabel = isToday
        ? '贴进${widget.meal.label}'
        : '贴进 ${BizDate.displayMonthDay(widget.date)} ${widget.meal.label}';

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
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if (item.category.trim().isNotEmpty)
                            item.category.trim(),
                          '每 100g · ${item.calories == null ? '无能量数据' : '${foodNumber(item.calories)} kcal'}',
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '每 100g：蛋白 ${foodNumber(item.protein)}g · 碳水 ${foodNumber(item.carbs)}g · 脂肪 ${foodNumber(item.fat)}g',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                      if (item.dietaryFiber != null || item.edible != null) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (item.dietaryFiber != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.sageSoft,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '膳食纤维 ${foodNumber(item.dietaryFiber)} g/100g',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.sage,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ),
                            if (item.edible != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.blueSoft,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '可食部 ${item.edible}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.blue,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                BodyTraceSheetCloseButton(
                  onTap: busy ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            BodyTraceLabeledField(
              fieldKey: const ValueKey('reference_food_grams_input'),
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
              calories: scaled(item.calories),
              protein: scaled(item.protein),
              carbs: scaled(item.carbs),
              fat: scaled(item.fat),
            ),
            const SizedBox(height: 10),
            Material(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('reference_save_to_library_toggle'),
                onTap: busy
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() => _saveToLibrary = !_saveToLibrary);
                      },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _saveToLibrary ? tokens.charcoal : tokens.pill,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: _saveToLibrary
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
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '顺便存入我的食物库',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              _saveToLibrary
                                  ? '将自动防重存入个人库，下次可直接点选'
                                  : '不勾选仅本次记餐，不会增加个人食物库条目',
                              style: TextStyle(
                                fontSize: 11,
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
