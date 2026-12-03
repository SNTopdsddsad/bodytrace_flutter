import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';

String foodErrorMessage(Object error) =>
    error is ApiException ? error.message : error.toString();

String foodNumber(double? value) =>
    value == null ? '-' : NutritionMath.formatNumber(value);

bool matchesFood(FoodItem food, String query) {
  final needle = query.trim().toLowerCase();
  return food.name.toLowerCase().contains(needle) ||
      (food.brand ?? '').toLowerCase().contains(needle);
}

class FoodSearchField extends StatelessWidget {
  const FoodSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    textInputAction: TextInputAction.search,
    onChanged: onChanged,
    decoration: InputDecoration(
      hintText: '搜索食物名称或品牌',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: '清空搜索',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
    ),
  );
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
    final loaded = ref.watch(
      bodyTraceControllerProvider.select((state) => state.foodsLoaded),
    );
    return FutureBuilder<void>(
      future: _loading,
      builder: (_, result) {
        if (loaded) return widget.child;
        if (result.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        return Column(
          children: [
            Text(
              result.error is ApiException
                  ? (result.error! as ApiException).message
                  : '暂时无法加载食物库，请稍后重试。',
            ),
            TextButton(
              onPressed: () => setState(() {
                _loading = _load();
              }),
              child: const Text('重新加载'),
            ),
          ],
        );
      },
    );
  }
}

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
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      onTap: onTap,
      title: Text(food.name, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(
        [
          if (food.brand?.isNotEmpty == true) food.brand!,
          '每 100g · ${foodNumber(food.calories)} kcal',
          '蛋白 ${foodNumber(food.protein)}g · 碳水 ${foodNumber(food.carbs)}g · 脂肪 ${foodNumber(food.fat)}g',
          if (food.servingGrams != null)
            '1 份 ${foodNumber(food.servingGrams)}g',
        ].join('\n'),
        style: TextStyle(color: tokens.inkSecondary, fontSize: 12),
      ),
      trailing: trailing,
    );
  }
}
