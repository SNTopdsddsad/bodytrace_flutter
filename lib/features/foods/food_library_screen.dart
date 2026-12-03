import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';
import 'food_editor_sheet.dart';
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(foodErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bodyTraceControllerProvider);
    final busy = state.foodWriteBusy || _savingId != null;
    final foods = state.foods
        .where(
          (food) =>
              (!_favoritesOnly || food.isFavorite) &&
              matchesFood(food, _search.text),
        )
        .toList();
    return AmbientScaffold(
      wash: AmbientWash.green,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Row(
            children: [
              const BackButton(),
              Expanded(
                child: Text(
                  '我的食物库',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () => showFoodEditor(
                        context,
                        initialName: _search.text.trim(),
                      ),
                child: const Text('+ 新建'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FoodSearchField(
            controller: _search,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedPill<bool>(
              items: const [(false, '全部'), (true, '仅收藏')],
              selected: _favoritesOnly,
              onChanged: (next) => setState(() => _favoritesOnly = next),
            ),
          ),
          const SizedBox(height: 14),
          FoodDataView(
            child: AiryCard(
              child: foods.isEmpty
                  ? Text(
                      _search.text.isNotEmpty
                          ? '没有匹配的食物'
                          : _favoritesOnly
                          ? '还没有收藏的食物'
                          : '食物库为空，点「+ 新建」添加食物。',
                    )
                  : Column(
                      children: [
                        for (final food in foods) ...[
                          if (food != foods.first) const Divider(),
                          FoodRow(
                            food: food,
                            onTap: busy
                                ? null
                                : () => showFoodEditor(context, food: food),
                            trailing: IconButton(
                              tooltip: food.isFavorite
                                  ? '取消收藏${food.name}'
                                  : '收藏${food.name}',
                              onPressed: busy ? null : () => _favorite(food),
                              icon: _savingId == food.id
                                  ? const SizedBox.square(
                                      dimension: 19,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      food.isFavorite
                                          ? Icons.star_rounded
                                          : Icons.star_outline_rounded,
                                      color: food.isFavorite
                                          ? context.tokens.honey
                                          : context.tokens.inkMuted,
                                    ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
