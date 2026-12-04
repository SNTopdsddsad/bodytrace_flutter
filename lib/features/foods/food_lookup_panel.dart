import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';
import 'food_editor_sheet.dart';
import 'food_library_screen.dart';
import 'food_widgets.dart';

enum _Group { recent, favorites, all }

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
    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.card,
      builder: (_) => _GramsSheet(food: food, meal: meal, date: date),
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
              child: Text(
                '个人食物库',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const FoodLibraryScreen(),
                      ),
                    ),
              child: const Text('管理'),
            ),
          ],
        ),
        FoodSearchField(controller: _search, onChanged: _queryChanged),
        if (future)
          Text(
            '未来日期不能记餐，可继续管理食物库。',
            style: TextStyle(color: context.tokens.coral),
          ),
        if (busy) const LinearProgressIndicator(),
        const SizedBox(height: 10),
        FoodDataView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (query.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SegmentedPill<_Group>(
                      selected: _group,
                      onChanged: (g) => setState(() => _group = g),
                      items: [
                        (_Group.recent, '最近 (${state.recentFoods.length})'),
                        (_Group.favorites, '收藏 (${favorites.length})'),
                        (_Group.all, '全部 (${state.foods.length})'),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              AiryCard(
                child: foods.isEmpty
                    ? Text(
                        query.isNotEmpty
                            ? '个人库里没有匹配的食物'
                            : _group == _Group.recent
                            ? '最近还没有记过库里的食物'
                            : _group == _Group.favorites
                            ? '还没有收藏的食物'
                            : '个人食物库为空',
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
          Row(
            children: [
              Expanded(
                child: Text(
                  '中国食物成分表',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              DropdownButton<int>(
                value: _grams,
                underline: const SizedBox.shrink(),
                items: [
                  for (final g in [50, 100, 150, 200])
                    DropdownMenuItem(value: g, child: Text('${g}g')),
                ],
                onChanged: busy ? null : (g) => setState(() => _grams = g!),
              ),
            ],
          ),
          if (_searching)
            const LinearProgressIndicator()
          else if (_searchError != null)
            Column(
              children: [
                Text(_searchError!),
                TextButton(
                  onPressed: () => _queryChanged(query),
                  child: const Text('重新搜索'),
                ),
              ],
            )
          else if (_reference.isEmpty)
            const Text('参考库里没有匹配的食物')
          else
            AiryCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in _reference) ...[
                    if (item != _reference.first) const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text('[${item.foodCode}] · ${item.category}'),
                          Text(
                            '每 100g · ${item.calories == null ? '无能量数据' : '${foodNumber(item.calories)} kcal'}',
                          ),
                          Text(
                            '蛋白 ${foodNumber(item.protein)} · 碳水 ${foodNumber(item.carbs)} · 脂肪 ${foodNumber(item.fat)}（g）',
                          ),
                          if (item.edible != null) Text('可食部 ${item.edible}%'),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: disabled
                                  ? null
                                  : () => _log(
                                      () => ref
                                          .read(
                                            bodyTraceControllerProvider
                                                .notifier,
                                          )
                                          .logReferenceFood(
                                            reference: item,
                                            mealType: widget.mealType,
                                            grams: _grams.toDouble(),
                                          ),
                                      '已转存至食物库并记入${widget.mealType.label}',
                                    ),
                              child: Text('+ ${_grams}g 入账'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
        TextButton(
          onPressed: busy ? null : () => _create(state.selectedDate),
          child: const Text('新建自定义食物'),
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
    return PopScope(
      canPop: !busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(food.name, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                TextField(
                  controller: _input,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: '食用克数',
                    suffixText: 'g',
                    errorText: valid ? null : '请输入 1–5000g',
                  ),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    for (final g in [50, 100, 150, 200])
                      TextButton(
                        onPressed: busy ? null : () => select('$g'),
                        child: Text('${g}g'),
                      ),
                    if (food.servingGrams != null)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => select(food.servingGrams.toString()),
                        child: Text('1 份 (${foodNumber(food.servingGrams)}g)'),
                      ),
                  ],
                ),
                Text(
                  '${scaled(food.calories)} kcal · 蛋白 ${scaled(food.protein)}g · 碳水 ${scaled(food.carbs)}g · 脂肪 ${scaled(food.fat)}g',
                ),
                if (!sameDay) const Text('记录日期已变化，请回到记餐页重新选择。'),
                if (_error != null)
                  Text(_error!, style: TextStyle(color: context.tokens.coral)),
                const SizedBox(height: 10),
                if (busy) const LinearProgressIndicator(),
                FilledButton(
                  onPressed: valid && !busy && sameDay
                      ? () => _save(value)
                      : null,
                  child: Text('贴进${widget.meal.label}'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
