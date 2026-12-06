import 'dart:async';

import 'package:flutter/material.dart';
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
/// Returns the confirmation message when logged, or `null` when dismissed.
Future<String?> showFoodGramsSheet(
  BuildContext context, {
  required FoodItem food,
  required MealType meal,
  required String date,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _GramsSheet(food: food, meal: meal, date: date),
);

/// Clean, borderless China Food Composition Table results card reused by both
/// the full [FoodLookupPanel] and the unified QuickCapture canvas.
class ReferenceFoodSection extends StatelessWidget {
  const ReferenceFoodSection({
    super.key,
    required this.grams,
    required this.onGramsChanged,
    required this.searching,
    required this.error,
    required this.items,
    required this.busy,
    required this.disabled,
    required this.onRetry,
    required this.onLogItem,
  });

  final int grams;
  final ValueChanged<int> onGramsChanged;
  final bool searching;
  final String? error;
  final List<ReferenceFoodItem> items;
  final bool busy;
  final bool disabled;
  final VoidCallback onRetry;
  final ValueChanged<ReferenceFoodItem> onLogItem;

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
              for (final g in const [50, 100, 150, 200]) ...[
                if (g != 50) const SizedBox(width: 4),
                BodyTraceSoftChip(
                  label: '${g}g',
                  selected: grams == g,
                  backgroundColor: tokens.card,
                  foregroundColor: tokens.inkSecondary,
                  fontSize: 11,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  onTap: busy ? null : () => onGramsChanged(g),
                ),
              ],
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
                  Padding(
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
                                '蛋白 ${foodNumber(item.protein)} · 碳水 ${foodNumber(item.carbs)} · 脂肪 ${foodNumber(item.fat)}g',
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
                          label: '+ ${grams}g 入账',
                          backgroundColor: tokens.pill,
                          foregroundColor: tokens.inkPrimary,
                          fontSize: 12,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          onTap: disabled ? null : () => onLogItem(item),
                        ),
                      ],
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
  int _grams = 100;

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
            grams: result.food.servingGrams ?? 100,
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
        ? state.foods.where((f) => matchesFood(f, query)).toList()
        : switch (_group) {
            _Group.recent => state.recentFoods,
            _Group.favorites => favorites,
            _Group.all => state.foods,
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
            grams: _grams,
            onGramsChanged: (g) => setState(() => _grams = g),
            searching: _searching,
            error: _searchError,
            items: _reference,
            busy: busy,
            disabled: disabled,
            onRetry: () => _queryChanged(query),
            onLogItem: (item) => _log(
              () => ref
                  .read(bodyTraceControllerProvider.notifier)
                  .logReferenceFood(
                    reference: item,
                    mealType: widget.mealType,
                    grams: _grams.toDouble(),
                  ),
              '已转存至食物库并记入${widget.mealType.label}',
            ),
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
  });
  final FoodItem food;
  final MealType meal;
  final String date;
  @override
  ConsumerState<_GramsSheet> createState() => _GramsSheetState();
}

class _GramsSheetState extends ConsumerState<_GramsSheet> {
  late final TextEditingController _input;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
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
    var message = '已记入${widget.meal.label}';
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .logMealFromFood(
            food: widget.food,
            mealType: widget.meal,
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
              child: Text('贴进${widget.meal.label}'),
            ),
          ],
        ),
      ),
    );
  }
}
