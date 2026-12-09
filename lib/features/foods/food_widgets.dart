import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';

String foodErrorMessage(Object error) {
  if (error is ApiException) return error.message;
  if (error is FormatException) return error.message;
  return '操作失败，请稍后重试。';
}

String foodNumber(double? value) =>
    value == null ? '-' : NutritionMath.formatNumber(value);

bool matchesFood(FoodItem food, String query) {
  final needle = query.trim().toLowerCase();
  return food.name.toLowerCase().contains(needle) ||
      (food.brand ?? '').toLowerCase().contains(needle);
}

/// Orders personal foods with favorites first, then recently used items
/// (most recent first), and finally alphabetically by name.
List<FoodItem> sortFoodsForDisplay(
  Iterable<FoodItem> foods,
  List<FoodItem> recentFoods,
) {
  final recentRank = <String, int>{
    for (var i = 0; i < recentFoods.length; i++) recentFoods[i].id: i,
  };
  return foods.toList()
    ..sort((a, b) {
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      final rankA = recentRank[a.id];
      final rankB = recentRank[b.id];
      if (rankA != null || rankB != null) {
        if (rankA == null) return 1;
        if (rankB == null) return -1;
        if (rankA != rankB) return rankA.compareTo(rankB);
      }
      final lower = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return lower != 0 ? lower : a.name.compareTo(b.name);
    });
}

class FoodSearchField extends StatelessWidget {
  const FoodSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hintText = '搜索食物名称或品牌',
    this.floatingCard = true,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hintText;
  final bool floatingCard;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final field = TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: tokens.inkPrimary,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        filled: true,
        fillColor: floatingCard ? tokens.card : tokens.pill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(
            color: tokens.charcoal.withValues(alpha: 0.16),
            width: 1.1,
          ),
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 19,
          color: tokens.inkMuted,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 42,
          minHeight: 38,
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空搜索',
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: tokens.inkMuted,
                ),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ),
    );
    if (!floatingCard) return field;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: BodyTraceTokens.airyCardShadow,
      ),
      child: field,
    );
  }
}

class FoodDataView extends ConsumerStatefulWidget {
  const FoodDataView({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<FoodDataView> createState() => _FoodDataViewState();
}

class _FoodDataViewState extends ConsumerState<FoodDataView> {
  late Future<void> _loading;

  Future<void> _load() => Future.microtask(() async {
    if (mounted && !ref.read(bodyTraceControllerProvider).foodsLoaded) {
      await ref.read(bodyTraceControllerProvider.notifier).loadFoods();
    }
  });

  @override
  void initState() {
    super.initState();
    _loading = _load();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final loaded = ref.watch(
      bodyTraceControllerProvider.select((state) => state.foodsLoaded),
    );
    return FutureBuilder<void>(
      future: _loading,
      builder: (_, result) {
        if (loaded) return widget.child;
        if (result.connectionState != ConnectionState.done) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: tokens.pill,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
              ),
            ),
          );
        }
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.card,
            borderRadius: BorderRadius.circular(BodyTraceTokens.miniCardRadius),
            boxShadow: BodyTraceTokens.airyCardShadow,
          ),
          child: Column(
            children: [
              Text(
                result.error is ApiException
                    ? (result.error! as ApiException).message
                    : '暂时无法加载食物库，请稍后重试。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
              ),
              const SizedBox(height: 10),
              BodyTraceSoftChip(
                label: '重新加载',
                onTap: () => setState(() {
                  _loading = _load();
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// High-scannability two-line journal food row:
/// Left: food name + soft serving pill + subtle macro line;
/// Right: crisp tabular-nums kcal/100g figure (+ optional trailing control).
class FoodRow extends StatelessWidget {
  const FoodRow({
    super.key,
    required this.food,
    required this.onTap,
    this.trailing,
  });

  final FoodItem food;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final brand = food.brand?.trim();
    final macroLine = [
      if (brand != null && brand.isNotEmpty) brand,
      '蛋白 ${foodNumber(food.protein)}g · 碳水 ${foodNumber(food.carbs)}g · 脂肪 ${foodNumber(food.fat)}g',
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        food.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      if (food.servingGrams != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.pill,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '1份 ${foodNumber(food.servingGrams)}g',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkSecondary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    macroLine,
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
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  foodNumber(food.calories),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'kcal/100g',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
            if (trailing != null) ...[
              const SizedBox(width: 2),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
