import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import 'food_editor_sheet.dart';
import 'food_library_screen.dart';
import 'food_widgets.dart';

enum _Group { recent, favorites, all }

/// Opens the redesigned borderless grams bottom sheet for a personal food item.
/// When [allowMealPicker] is `true`, the sheet also allows selecting the target
/// meal slot (e.g. when logging directly from `FoodLibraryScreen`).
/// Returns the confirmation message when logged, or `null` when dismissed.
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
  builder: (_) => _GramsSheet(
    food: food,
    meal: meal,
    date: date,
    allowMealPicker: allowMealPicker,
  ),
);

/// Opens the unified borderless grams confirmation sheet for a China Food
/// Composition Table item, supporting arbitrary grams (`1–5000g`) and optional
/// saving to the personal food library (default off to avoid polluting library).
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
  builder: (_) => _ReferenceGramsSheet(item: item, meal: meal, date: date),
);

/// Clean, borderless China Food Composition Table results card reused by both
/// the full [FoodLookupPanel] and the unified QuickCapture canvas.
class ReferenceFoodSection extends StatelessWidget {
  const ReferenceFoodSection({
    super.key,
    required this.searching,
    required this.error,
    required this.items,
    required this.disabled,
    required this.onRetry,
    required this.onSelectItem,
  });

  final bool searching;
  final String? error;
  final List<ReferenceFoodItem> items;
  final bool disabled;
  final VoidCallback onRetry;
  final ValueChanged<ReferenceFoodItem> onSelectItem;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '中国食物成分表',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              Text(
                '点选输入克数',
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (searching)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: tokens.pill,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
              ),
            ),
          )
        else if (error != null)
          AiryCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    error!,
                    style: TextStyle(fontSize: 12.5, color: tokens.inkSecondary),
                  ),
                ),
                BodyTraceSoftChip(
                  label: '重新搜索',
                  onTap: onRetry,
                  fontSize: 12,
                ),
              ],
            ),
          )
        else if (items.isEmpty)
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Text(
              '参考库里没有匹配的食物',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
            ),
          )
        else
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items) ...[
                  if (item != items.first) const Divider(),
                  InkWell(
                    onTap: disabled ? null : () => onSelectItem(item),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: tokens.inkPrimary,
                                        ),
                                      ),
                                    ),
                                    if (item.edible != null) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.blueSoft,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '可食部 ${item.edible}%',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: tokens.blue,
                                            fontFeatures: AppTheme.tabularNums,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if (item.category.trim().isNotEmpty)
                                      item.category.trim(),
                                    '每 100g · ${item.calories == null ? '无能量数据' : '${foodNumber(item.calories)} kcal'}',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkSecondary,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    '蛋白 ${foodNumber(item.protein)} · 碳水 ${foodNumber(item.carbs)} · 脂肪 ${foodNumber(item.fat)}g',
                                    if (item.dietaryFiber != null)
                                      '纤维 ${foodNumber(item.dietaryFiber)}g',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.inkMuted,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          BodyTraceSoftChip(
                            label: '选克数',
                            backgroundColor: tokens.pill,
                            foregroundColor: tokens.inkPrimary,
                            fontSize: 12,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            onTap: disabled ? null : () => onSelectItem(item),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class FoodLookupPanel extends ConsumerStatefulWidget {
  const FoodLookupPanel({
    super.key,
    required this.mealType,
    required this.onLogged,
  });
  final MealType mealType;
  final VoidCallback onLogged;
  @override
  ConsumerState<FoodLookupPanel> createState() => _FoodLookupPanelState();
}

class _FoodLookupPanelState extends ConsumerState<FoodLookupPanel> {
  final _search = TextEditingController();
  Timer? _debounce;
  int _sequence = 0;
  _Group _group = _Group.recent;
  List<ReferenceFoodItem> _reference = [];
  String? _searchError;
  bool _searching = false;
  bool _saving = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _queryChanged(String input) {
    _debounce?.cancel();
    final query = input.trim();
    final sequence = ++_sequence;
    setState(() {
      _reference = [];
      _searchError = null;
      _searching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final hits = await ref
            .read(bodyTraceControllerProvider.notifier)
            .searchReferenceFoods(query);
        if (mounted && sequence == _sequence) {
          setState(() {
            _reference = hits;
            _searching = false;
          });
        }
      } catch (error) {
        if (mounted && sequence == _sequence) {
          setState(() {
            _searchError = foodErrorMessage(error);
            _searching = false;
          });
        }
      }
    });
  }

  void _notify(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _log(
    Future<void> Function() save,
    String success, {
    String? errorPrefix,
  }) async {
    if (_saving) return;
    final route = ModalRoute.of(context);
    var message = success;
    setState(() => _saving = true);
    try {
      await save();
    } on MealSaveUnconfirmed catch (error) {
      message = '食物已存入个人库。${error.message}';
    } catch (error) {
      if (mounted && route?.isCurrent == true) {
        _notify('${errorPrefix ?? ''}${foodErrorMessage(error)}');
      }
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted || route?.isCurrent != true) return;
    _notify(message);
    widget.onLogged();
  }

  Future<void> _personal(FoodItem food, String date) async {
    final meal = widget.mealType;
    final route = ModalRoute.of(context);
    final message = await showFoodGramsSheet(
      context,
      food: food,
      meal: meal,
      date: date,
    );
    if (message == null || !mounted || route?.isCurrent != true) return;
    _notify(message);
    widget.onLogged();
  }

  Future<void> _referenceItem(ReferenceFoodItem item, String date) async {
    final meal = widget.mealType;
    final route = ModalRoute.of(context);
    final message = await showReferenceFoodGramsSheet(
      context,
      item: item,
      meal: meal,
      date: date,
    );
    if (message == null || !mounted || route?.isCurrent != true) return;
    _notify(message);
    widget.onLogged();
  }

  Future<void> _create(String date) async {
    final meal = widget.mealType;
    final result = await showFoodEditor(
      context,
      initialName: _search.text.trim(),
      mealType: meal,
    );
    if (!mounted || result == null) return;
    if (!result.logNow ||
        ref.read(bodyTraceControllerProvider).selectedDate != date) {
      setState(() => _group = _Group.all);
      _notify('已存入食物库');
      return;
    }
    await _log(
      () => ref
          .read(bodyTraceControllerProvider.notifier)
          .logMealFromFood(
            food: result.food,
            mealType: meal,
            grams: result.logGrams ?? result.food.servingGrams ?? 100,
          ),
      '已存入食物库并记入${meal.label}',
      errorPrefix: '食物已存入，记餐未完成。',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
    final busy = state.foodWriteBusy || _saving;
    final disabled = future || busy;
    final query = _search.text.trim();
    final favorites = state.foods.where((f) => f.isFavorite).toList();
    final foods = query.isNotEmpty
        ? sortFoodsForDisplay(
            state.foods.where((f) => matchesFood(f, query)),
            state.recentFoods,
          )
        : switch (_group) {
            _Group.recent => state.recentFoods,
            _Group.favorites => sortFoodsForDisplay(
              favorites,
              state.recentFoods,
            ),
            _Group.all => sortFoodsForDisplay(state.foods, state.recentFoods),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FoodSearchField(
                controller: _search,
                onChanged: _queryChanged,
              ),
            ),
            const SizedBox(width: 8),
            BodyTraceSoftChip(
              label: '管理',
              backgroundColor: tokens.card.withValues(alpha: 0.88),
              foregroundColor: tokens.inkSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              onTap: busy
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const FoodLibraryScreen(),
                      ),
                    ),
            ),
          ],
        ),
        if (future) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.coralSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '未来日期不能记餐，可继续管理食物库。',
              style: TextStyle(fontSize: 12, color: tokens.coral),
            ),
          ),
        ],
        if (busy) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 4,
              backgroundColor: tokens.pill,
              valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
            ),
          ),
        ],
        const SizedBox(height: 12),
        FoodDataView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (query.isEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: BodyTraceUnderlineTabs<_Group>(
                    selected: _group,
                    onChanged: (g) => setState(() => _group = g),
                    items: [
                      (_Group.recent, '最近 (${state.recentFoods.length})'),
                      (_Group.favorites, '收藏 (${favorites.length})'),
                      (_Group.all, '全部 (${state.foods.length})'),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              AiryCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: foods.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          query.isNotEmpty
                              ? '个人库里没有匹配的食物'
                              : _group == _Group.recent
                              ? '最近还没有记过库里的食物'
                              : _group == _Group.favorites
                              ? '还没有收藏的食物'
                              : '个人食物库为空',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.inkMuted,
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          for (final food in foods) ...[
                            if (food != foods.first) const Divider(),
                            FoodRow(
                              food: food,
                              onTap: disabled
                                  ? null
                                  : () => _personal(food, state.selectedDate),
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
        if (query.isNotEmpty) ...[
          const SizedBox(height: 14),
          ReferenceFoodSection(
            searching: _searching,
            error: _searchError,
            items: _reference,
            disabled: disabled,
            onRetry: () => _queryChanged(query),
            onSelectItem: (item) => _referenceItem(item, state.selectedDate),
          ),
        ],
        const SizedBox(height: 14),
        Center(
          child: BodyTraceSoftChip(
            label: '新建自定义食物',
            icon: Icons.add_rounded,
            backgroundColor: tokens.card.withValues(alpha: 0.9),
            foregroundColor: tokens.inkPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            onTap: busy ? null : () => _create(state.selectedDate),
          ),
        ),
      ],
    );
  }
}

class _GramsSheet extends ConsumerStatefulWidget {
  const _GramsSheet({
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
  ConsumerState<_GramsSheet> createState() => _GramsSheetState();
}

class _GramsSheetState extends ConsumerState<_GramsSheet> {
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
    final state = ref.watch(bodyTraceControllerProvider);
    final food = widget.food;
    final value = double.tryParse(_input.text.trim());
    final valid =
        value != null && value.isFinite && value >= 1 && value <= 5000;
    final sameDay =
        state.selectedDate == widget.date &&
        !BizDate.isFuture(widget.date, referenceToday: state.today);
    final isToday = widget.date == state.today;
    final busy = state.foodWriteBusy || _saving;

    String scaled(double n) =>
        valid ? foodNumber(NutritionMath.scaleFromPer100g(n, value)) : '-';

    void select(String text) => setState(() {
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
                      onTap: busy ? null : () => select(servingText),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final g in const [50, 100, 150, 200]) ...[
                    if (g != 50) const SizedBox(width: 8),
                    BodyTraceSoftChip(
                      label: '${g}g',
                      selected: currentTrim == '$g',
                      onTap: busy ? null : () => select('$g'),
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

class _ReferenceGramsSheet extends ConsumerStatefulWidget {
  const _ReferenceGramsSheet({
    required this.item,
    required this.meal,
    required this.date,
  });

  final ReferenceFoodItem item;
  final MealType meal;
  final String date;

  @override
  ConsumerState<_ReferenceGramsSheet> createState() =>
      _ReferenceGramsSheetState();
}

class _ReferenceGramsSheetState extends ConsumerState<_ReferenceGramsSheet> {
  final _input = TextEditingController(text: '100');
  bool _saveToLibrary = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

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
    final state = ref.watch(bodyTraceControllerProvider);
    final item = widget.item;
    final value = double.tryParse(_input.text.trim());
    final valid =
        value != null && value.isFinite && value >= 1 && value <= 5000;
    final sameDay =
        state.selectedDate == widget.date &&
        !BizDate.isFuture(widget.date, referenceToday: state.today);
    final isToday = widget.date == state.today;
    final busy = state.foodWriteBusy || _saving;

    String scaled(double? n) => (valid && n != null)
        ? foodNumber(NutritionMath.scaleFromPer100g(n, value))
        : '-';

    void select(String text) => setState(() {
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
                      onTap: busy ? null : () => select('$g'),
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
