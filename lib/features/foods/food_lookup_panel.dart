import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import 'food_editor_sheet.dart';
import 'food_library_screen.dart';
import 'food_widgets.dart';
import 'sheets/food_grams_sheet.dart';
import 'sheets/reference_food_grams_sheet.dart';
import 'widgets/reference_food_section.dart';

export 'sheets/food_grams_sheet.dart' show FoodGramsSheet, showFoodGramsSheet;
export 'sheets/reference_food_grams_sheet.dart'
    show ReferenceFoodGramsSheet, showReferenceFoodGramsSheet;
export 'widgets/reference_food_section.dart' show ReferenceFoodSection;

/// 食物库面板分组标签枚举：最近吃过、收藏夹、全部食物。
enum FoodLookupGroup { recent, favorites, all }

/// 全部食物库检索与记餐子面板。
///
/// 支持个人食物库分组浏览（最近/收藏/全部）、关键词即时过滤、中国食物成分表 300ms 防抖检索、
/// 跳转食物库管理页以及新建自定义食物并顺手记入当前餐次。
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
  FoodLookupGroup _group = FoodLookupGroup.recent;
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

  /// 处理关键词变更并防抖检索中国食物成分表。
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

  /// 执行新建食物后的顺手记餐写入，并兼容记餐状态待核对异常。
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

  /// 点选个人食物库条目弹出克数确认弹窗。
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

  /// 点选中国食物成分表条目弹出克数确认弹窗。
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

  /// 打开新建自定义食物弹窗，并在用户勾选立即记餐时写入当前餐次。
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
      setState(() => _group = FoodLookupGroup.all);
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
    // 仅订阅食物库相关状态切片与业务日期标量，不创建新集合字面量
    final (selectedDate, today, foodWriteBusy, allFoods, recentFoods) = ref
        .watch(
          bodyTraceControllerProvider.select(
            (s) => (
              s.selectedDate,
              s.today,
              s.foodWriteBusy,
              s.foods,
              s.recentFoods,
            ),
          ),
        );
    final future = BizDate.isFuture(selectedDate, referenceToday: today);
    final busy = foodWriteBusy || _saving;
    final disabled = future || busy;
    final query = _search.text.trim();
    final favorites = allFoods.where((f) => f.isFavorite).toList();
    final foods = query.isNotEmpty
        ? sortFoodsForDisplay(
            allFoods.where((f) => matchesFood(f, query)),
            recentFoods,
          )
        : switch (_group) {
            FoodLookupGroup.recent => recentFoods,
            FoodLookupGroup.favorites => sortFoodsForDisplay(
              favorites,
              recentFoods,
            ),
            FoodLookupGroup.all => sortFoodsForDisplay(allFoods, recentFoods),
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
                  child: BodyTraceUnderlineTabs<FoodLookupGroup>(
                    selected: _group,
                    onChanged: (g) => setState(() => _group = g),
                    items: [
                      (FoodLookupGroup.recent, '最近 (${recentFoods.length})'),
                      (FoodLookupGroup.favorites, '收藏 (${favorites.length})'),
                      (FoodLookupGroup.all, '全部 (${allFoods.length})'),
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
                              : _group == FoodLookupGroup.recent
                              ? '最近还没有记过库里的食物'
                              : _group == FoodLookupGroup.favorites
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
                                  : () => _personal(food, selectedDate),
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
            onSelectItem: (item) => _referenceItem(item, selectedDate),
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
            onTap: busy ? null : () => _create(selectedDate),
          ),
        ),
      ],
    );
  }
}
