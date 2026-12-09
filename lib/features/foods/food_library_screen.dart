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
import '../../core/widgets/segmented_pill.dart';
import 'food_editor_sheet.dart';
import 'food_lookup_panel.dart';
import 'food_widgets.dart';

class FoodLibraryScreen extends ConsumerStatefulWidget {
  const FoodLibraryScreen({super.key});
  @override
  ConsumerState<FoodLibraryScreen> createState() => _FoodLibraryScreenState();
}

class _FoodLibraryScreenState extends ConsumerState<FoodLibraryScreen> {
  final _search = TextEditingController();
  bool _favoritesOnly = false;
  String? _savingId;
  bool _loadingFoods = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    Future.microtask(_ensureFoodsLoaded);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _ensureFoodsLoaded() async {
    if (!mounted) return;
    if (ref.read(bodyTraceControllerProvider).foodsLoaded) return;
    setState(() {
      _loadingFoods = true;
      _loadError = null;
    });
    try {
      await ref.read(bodyTraceControllerProvider.notifier).loadFoods();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadError = formatUserError(
            error,
            fallback: '暂时无法加载食物库，请稍后重试。',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _loadingFoods = false);
    }
  }

  MealType _defaultMealForNow() {
    final shanghai = DateTime.now().toUtc().add(AppConfig.appUtcOffset);
    final hour = shanghai.hour;
    if (hour < 10) return MealType.breakfast;
    if (hour < 15) return MealType.lunch;
    if (hour < 21) return MealType.dinner;
    return MealType.snack;
  }

  Future<void> _logFood(FoodItem food, String date) async {
    final route = ModalRoute.of(context);
    final message = await showFoodGramsSheet(
      context,
      food: food,
      meal: _defaultMealForNow(),
      date: date,
      allowMealPicker: true,
    );
    if (message == null || !mounted || route?.isCurrent != true) return;
    HapticFeedback.lightImpact();
    showBodyTraceToast(context, message, aboveDock: false);
  }

  Future<void> _favorite(FoodItem food) async {
    if (_savingId != null) return;
    setState(() => _savingId = food.id);
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .updateFood(food.id, FoodPatchPayload(isFavorite: !food.isFavorite));
    } catch (error) {
      if (mounted) {
        showBodyTraceToast(
          context,
          foodErrorMessage(error),
          isError: true,
          aboveDock: false,
        );
      }
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final busy = state.foodWriteBusy || _savingId != null;
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
    final filtered = state.foods.where(
      (food) =>
          (!_favoritesOnly || food.isFavorite) &&
          matchesFood(food, _search.text),
    );
    final foods = sortFoodsForDisplay(filtered, state.recentFoods);
    final showList = state.foodsLoaded && foods.isNotEmpty;

    return AmbientScaffold(
      wash: AmbientWash.green,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Semantics(
                            button: true,
                            label: '返回',
                            child: Tooltip(
                              message: '返回',
                              child: Material(
                                color: tokens.card.withValues(alpha: 0.84),
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => Navigator.of(context).maybePop(),
                                  child: SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: Icon(
                                      Icons.chevron_left_rounded,
                                      size: 22,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '我的食物库',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineMedium,
                                ),
                                if (state.foodsLoaded)
                                  Text(
                                    '共 ${state.foods.length} 种 · 点选可直接记餐',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: tokens.inkMuted,
                                      fontFeatures: AppTheme.tabularNums,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Semantics(
                            button: true,
                            enabled: !busy,
                            label: '新建食物',
                            child: Material(
                              color: busy ? tokens.pillMuted : tokens.charcoal,
                              borderRadius: BorderRadius.circular(999),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: busy
                                    ? null
                                    : () {
                                        HapticFeedback.selectionClick();
                                        showFoodEditor(
                                          context,
                                          initialName: _search.text.trim(),
                                        );
                                      },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    '+ 新建',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: busy
                                          ? tokens.inkMuted
                                          : tokens.inkOnDark,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      FoodSearchField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SegmentedPill<bool>(
                            items: const [(false, '全部'), (true, '仅收藏')],
                            selected: _favoritesOnly,
                            onChanged: (next) =>
                                setState(() => _favoritesOnly = next),
                          ),
                          const Spacer(),
                          Text(
                            '收藏与常吃优先',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      if (future) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.coralSoft,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '当前选中未来日期，仅支持编辑与收藏食物。',
                            style: TextStyle(fontSize: 12, color: tokens.coral),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (!state.foodsLoaded)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  sliver: SliverToBoxAdapter(
                    child: _loadingFoods || _loadError == null
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                minHeight: 4,
                                backgroundColor: tokens.pill,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  tokens.charcoal,
                                ),
                              ),
                            ),
                          )
                        : AiryCard(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                Text(
                                  _loadError!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                BodyTraceSoftChip(
                                  label: '重新加载',
                                  onTap: _ensureFoodsLoaded,
                                ),
                              ],
                            ),
                          ),
                  ),
                )
              else if (!showList)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  sliver: SliverToBoxAdapter(
                    child: AiryCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 26,
                      ),
                      child: Text(
                        _search.text.isNotEmpty
                            ? '没有匹配的食物'
                            : _favoritesOnly
                            ? '还没有收藏的食物'
                            : '食物库为空，点「+ 新建」添加食物。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  sliver: DecoratedSliver(
                    decoration: BoxDecoration(
                      color: tokens.card,
                      borderRadius: BorderRadius.circular(
                        BodyTraceTokens.cardRadius,
                      ),
                      boxShadow: BodyTraceTokens.airyCardShadow,
                    ),
                    sliver: SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      sliver: SliverList.separated(
                        itemCount: foods.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (_, index) {
                          final food = foods[index];
                          return Material(
                            type: MaterialType.transparency,
                            borderRadius: BorderRadius.circular(14),
                            clipBehavior: Clip.antiAlias,
                            child: FoodRow(
                              food: food,
                              onTap: busy || future
                                  ? null
                                  : () => _logFood(food, state.selectedDate),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '编辑${food.name}',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints.tightFor(
                                      width: 38,
                                      height: 40,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => showFoodEditor(
                                            context,
                                            food: food,
                                          ),
                                    icon: Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                      color: tokens.inkSecondary,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: food.isFavorite
                                        ? '取消收藏${food.name}'
                                        : '收藏${food.name}',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints.tightFor(
                                      width: 38,
                                      height: 40,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => _favorite(food),
                                    icon: _savingId == food.id
                                        ? const SizedBox.square(
                                            dimension: 17,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Icon(
                                            food.isFavorite
                                                ? Icons.star_rounded
                                                : Icons.star_outline_rounded,
                                            size: 20,
                                            color: food.isFavorite
                                                ? tokens.honey
                                                : tokens.inkMuted,
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
