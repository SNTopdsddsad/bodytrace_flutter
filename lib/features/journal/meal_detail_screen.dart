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
import '../../core/widgets/open_air_stat.dart';
import '../../core/widgets/sticker_hero.dart';
import 'meal_action_widgets.dart';
import 'meal_photo_card.dart';

/// Builds a gentle, neutral nutrition context tip for Screen 04 without any
/// engineering or storage terminology.
String buildMealNutritionTip(
  MealEntry entry, {
  required double goalCalories,
  required bool isToday,
}) {
  final dayLabel = isToday ? '今日' : '当日';
  if (entry.calories <= 0) {
    return '这份记录几乎不含热量，适合作为清爽的日常补充，记得按节奏保持水分和营养均衡。';
  }
  final proteinEnergyPct = ((entry.protein * 4.0) / entry.calories * 100.0)
      .clamp(0.0, 100.0);
  final carbsEnergyPct = ((entry.carbs * 4.0) / entry.calories * 100.0).clamp(
    0.0,
    100.0,
  );
  final fatEnergyPct = ((entry.fat * 9.0) / entry.calories * 100.0).clamp(
    0.0,
    100.0,
  );
  final per100Kcal = entry.grams > 0 ? (entry.calories / entry.grams * 100) : 0;
  final goalSharePct = goalCalories > 0
      ? (entry.calories / goalCalories * 100.0)
      : null;

  if (proteinEnergyPct >= 28 && entry.protein >= 10) {
    final shareSuffix = goalSharePct != null
        ? '，约占$dayLabel热量目标的 ${NutritionMath.formatNumber(goalSharePct)}%'
        : '';
    return '这份食物蛋白质供能占比较高（约 ${NutritionMath.formatNumber(proteinEnergyPct)}%），饱腹感与肌肉支持表现都不错$shareSuffix。';
  }
  if (goalSharePct != null && goalSharePct >= 35) {
    return '这一份约占$dayLabel热量目标的 ${NutritionMath.formatNumber(goalSharePct)}%，能量很扎实，其余餐次可以搭配清淡蔬果与优质蛋白让全天更平衡。';
  }
  if (carbsEnergyPct >= 60 && proteinEnergyPct < 15) {
    return '这份食物以碳水供能为主，能快速补充能量；搭配一份鸡蛋、奶制品或瘦肉会让这顿${entry.mealType.label}更耐饿。';
  }
  if (fatEnergyPct >= 50 && per100Kcal >= 250) {
    return '这份食物每 100g 热量偏高、风味较浓郁，按实际份量细细享用，并搭配清爽蔬菜会更舒服。';
  }
  final shareClause = goalSharePct != null
      ? '，约占$dayLabel热量目标的 ${NutritionMath.formatNumber(goalSharePct)}%'
      : '';
  return '这份${entry.mealType.label}三大营养素分布较温和$shareClause，随时可以点右上角份量微调克数。';
}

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
    if (_saving) return;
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
      showBodyTraceToast(
        context,
        formatUserError(error, fallback: '份量更新失败，请稍后重试。'),
        isError: true,
        aboveDock: false,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _moveToMeal(MealType target) async {
    if (_saving || target == _entry.mealType) return;
    setState(() => _saving = true);
    try {
      final moved = await ref
          .read(bodyTraceControllerProvider.notifier)
          .moveMealEntry(entry: _entry, targetMealType: target);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _entry = moved);
      showBodyTraceToast(context, '已移至${target.label}', aboveDock: false);
    } on MealMovePartialException catch (error) {
      if (!mounted) return;
      setState(() => _entry = error.createdEntry);
      showBodyTraceToast(
        context,
        error.message,
        isError: true,
        aboveDock: false,
      );
    } catch (error) {
      if (!mounted) return;
      showBodyTraceToast(
        context,
        formatUserError(error, fallback: '移动餐次失败，请稍后重试。'),
        isError: true,
        aboveDock: false,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openMoreActionsSheet() async {
    if (_saving) return;
    final current = _entry;
    final targets = MealType.values
        .where((type) => type != current.mealType)
        .toList();
    final selected = await showModalBottomSheet<_DetailSheetAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = sheetCtx.tokens;
        return BodyTraceSheetFrame(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '移至其他餐次',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '当前在${current.mealType.label} · 保留原克数与营养',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  BodyTraceSheetCloseButton(
                    onTap: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (var i = 0; i < targets.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: Material(
                        color: tokens.mealSoft(targets[i].apiValue),
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey('move_meal_${targets[i].apiValue}'),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.of(sheetCtx).pop(
                              _DetailSheetAction.moveTo(targets[i]),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 8,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: tokens.mealAccent(
                                      targets[i].apiValue,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  targets[i].label,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              BodyTraceSoftChip(
                label: '调整份量（当前 ${NutritionMath.formatNumber(current.grams)}g）',
                icon: Icons.edit_rounded,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                onTap: () => Navigator.of(sheetCtx).pop(
                  const _DetailSheetAction.editGrams(),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || selected == null) return;
    if (selected.targetMeal != null) {
      await _moveToMeal(selected.targetMeal!);
    } else if (selected.editGrams) {
      await _editGrams();
    }
  }

  Future<void> _deleteEntry() async {
    if (_saving) return;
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
      showBodyTraceToast(
        context,
        formatUserError(error, fallback: '删除记录失败，请稍后重试。'),
        isError: true,
        aboveDock: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final summary = state.summary;
    final isToday = _entry.date == state.today;
    final isFuture = BizDate.isFuture(_entry.date, referenceToday: state.today);
    final group = summary?.date == _entry.date
        ? summary!.byMeal
            .where((g) => g.mealType == _entry.mealType)
            .firstOrNull
        : null;
    final photos = group?.photos ?? const <MealPhoto>[];

    final goalCalories =
        (summary?.date == _entry.date && summary!.goals.calories > 0)
        ? summary.goals.calories
        : state.goals.calories.toDouble();
    final per100Kcal = _entry.grams > 0
        ? (_entry.calories / _entry.grams * 100)
        : 0.0;
    final goalShareText = goalCalories > 0
        ? '${NutritionMath.formatNumber(_entry.calories / goalCalories * 100.0)}%'
        : '-';
    final proteinEnergyText = _entry.calories > 0
        ? '${NutritionMath.formatNumber(((_entry.protein * 4.0) / _entry.calories * 100.0).clamp(0.0, 100.0))}%'
        : '-';
    final tipBody = buildMealNutritionTip(
      _entry,
      goalCalories: goalCalories,
      isToday: isToday,
    );

    return PopScope(
      canPop: !_saving,
      child: AmbientScaffold(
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
                      Semantics(
                        button: true,
                        enabled: !_saving,
                        label: '返回',
                        child: Tooltip(
                          message: '返回',
                          child: Material(
                            color: tokens.card.withValues(alpha: 0.84),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _saving
                                  ? null
                                  : () => Navigator.of(context).pop(),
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
                    const Spacer(),
                    InkWell(
                      onTap: _saving || isFuture ? null : _editGrams,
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
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: _saving || isFuture
                          ? null
                          : _openMoreActionsSheet,
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: tokens.inkPrimary,
                      ),
                      tooltip: '更多',
                    ),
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
                if (_saving) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      backgroundColor: tokens.pill,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        tokens.charcoal,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // Sticker hero: prefer real user meal photo cutout, fallback to static meal sticker
                if (photos.isNotEmpty)
                  MealDetailPhotoHero(
                    photos: photos,
                    mealLabel: _entry.mealType.label,
                    size: 168,
                  )
                else
                  StickerHero(
                    assetPath: StickerAssets.forMealType(
                      _entry.mealType.apiValue,
                    ),
                    size: 168,
                    heroTag: 'meal-sticker-${_entry.id}',
                  ),
                const SizedBox(height: 14),

                // Centered title + muted kcal + clickable meal capsule
                Text(
                  _entry.name,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      '${NutritionMath.formatNumber(_entry.calories)} kcal',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w400,
                        color: tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    Material(
                      color: tokens.mealSoft(_entry.mealType.apiValue),
                      borderRadius: BorderRadius.circular(999),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('meal_detail_meal_pill'),
                        onTap: _saving || isFuture
                            ? null
                            : _openMoreActionsSheet,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3.5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _entry.mealType.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                              if (!isFuture) ...[
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 14,
                                  color: tokens.inkSecondary,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),

                // Open-air 6-cell nutrition grid (borderless!)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OpenAirStat(
                              align: CrossAxisAlignment.center,
                              label: '碳水',
                              value:
                                  '${NutritionMath.formatNumber(_entry.carbs)}g',
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              align: CrossAxisAlignment.center,
                              label: '蛋白质',
                              value:
                                  '${NutritionMath.formatNumber(_entry.protein)}g',
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              align: CrossAxisAlignment.center,
                              label: '脂肪',
                              value:
                                  '${NutritionMath.formatNumber(_entry.fat)}g',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OpenAirStat(
                              align: CrossAxisAlignment.center,
                              label: isToday ? '占今日热量目标' : '占当日热量目标',
                              value: goalShareText,
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              align: CrossAxisAlignment.center,
                              label: '蛋白供能比',
                              value: proteinEnergyText,
                            ),
                          ),
                          Expanded(
                            child: OpenAirStat(
                              align: CrossAxisAlignment.center,
                              label: '每 100g 热量',
                              value:
                                  '${NutritionMath.formatNumber(per100Kcal)} kcal',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),

                TipsCard(body: tipBody),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _DetailSheetAction {
  const _DetailSheetAction.moveTo(MealType meal)
      : targetMeal = meal,
        editGrams = false;

  const _DetailSheetAction.editGrams()
      : targetMeal = null,
        editGrams = true;

  final MealType? targetMeal;
  final bool editGrams;
}
