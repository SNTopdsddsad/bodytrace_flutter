import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/open_air_stat.dart';
import '../../core/widgets/sticker_hero.dart';
import 'meal_action_widgets.dart';

/// Screen 04 · 餐食贴纸详情（动态餐次氛围渐变）.
class MealDetailScreen extends ConsumerStatefulWidget {
  const MealDetailScreen({super.key, required this.initialEntry});

  final MealEntry initialEntry;

  @override
  ConsumerState<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends ConsumerState<MealDetailScreen> {
  late MealEntry _entry;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _entry = widget.initialEntry;
  }

  Future<void> _editGrams() async {
    final next = await showMealGramsEditorSheet(context, _entry);
    if (next == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final updated = await ref
          .read(bodyTraceControllerProvider.notifier)
          .updateMealGrams(entry: _entry, nextGrams: next);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _entry = updated);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('更新失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteEntry() async {
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    if (controller.stageDeleteMealEntry(_entry)) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
      return;
    }
    setState(() => _saving = true);
    try {
      await controller.deleteMealEntry(_entry.id);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final per100Kcal =
        _entry.grams > 0 ? (_entry.calories / _entry.grams * 100) : 0.0;

    return AmbientScaffold(
      wash: _entry.mealType.wash,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
            child: Column(
              children: [
                // Top bar
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                        color: tokens.inkPrimary,
                      ),
                      tooltip: '返回',
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _saving ? null : _editGrams,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.card.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${NutritionMath.formatNumber(_entry.grams)}g',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.edit_rounded,
                              size: 13,
                              color: tokens.inkSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: _saving ? null : _deleteEntry,
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: tokens.inkSecondary,
                      ),
                      tooltip: '删除记录',
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Sticker hero
                StickerHero(
                  assetPath: StickerAssets.forMealType(_entry.mealType.apiValue),
                  size: 168,
                  heroTag: 'meal-sticker-${_entry.id}',
                ),
                const SizedBox(height: 14),

                // Centered title + muted kcal
                Text(
                  _entry.name,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${NutritionMath.formatNumber(_entry.calories)} kcal',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w400,
                    color: tokens.inkMuted,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const SizedBox(height: 26),

                // Open-air 6-cell nutrition grid (borderless!)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OpenAirStat(
                              label: '碳水',
                              value: '${NutritionMath.formatNumber(_entry.carbs)}g',
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              label: '蛋白质',
                              value:
                                  '${NutritionMath.formatNumber(_entry.protein)}g',
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              label: '脂肪',
                              value: '${NutritionMath.formatNumber(_entry.fat)}g',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OpenAirStat(
                              label: '每 100g 热量',
                              value:
                                  '${NutritionMath.formatNumber(per100Kcal)} kcal',
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              label: '餐次归属',
                              value: _entry.mealType.label,
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              label: '记录方式',
                              value: _entry.foodId == null ? '单次快照' : '个人食物库',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),

                TipsCard(
                  body:
                      '当前营养数值按记录写入时的每 100g 快照折算；修改上方克数会按原基准精确重算，即使后续修改或删除食物库原条目也不会影响这条记录。',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
