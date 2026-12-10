import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/meal_reuse_helper.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/sticker_hero.dart';
import 'widgets/meal_reuse_card.dart';
import 'widgets/uncertain_copy_banner.dart';

export 'widgets/meal_reuse_card.dart'
    show MealReuseCard, runMealCopyAction, showMealCopyError;
export 'widgets/uncertain_copy_banner.dart' show UncertainCopyBanner;

/// 一页融通输入台嵌入的全出血横向近 14 天可复用餐次条（Scheme B）。
///
/// 优先排列同餐次历史记录，最多展示 6 张贴纸渐变小卡，支持一键整餐复用或跳转全部复用页。
class MealReuseHorizontalStrip extends ConsumerWidget {
  const MealReuseHorizontalStrip({
    super.key,
    required this.target,
    required this.onLogged,
    required this.onOpenAll,
  });

  final MealType target;
  final VoidCallback onLogged;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final (
      today,
      selectedDate,
      recentMealsDate,
      recentMealsError,
      recentMeals,
      mealCopyBusy,
      hasUncertainCopy,
      busy,
    ) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.today,
          s.selectedDate,
          s.recentMealsDate,
          s.recentMealsError,
          s.recentMeals,
          s.mealCopyBusy,
          s.uncertainMealCopy != null,
          s.busy,
        ),
      ),
    );
    final loaded = recentMealsDate == selectedDate;
    final sameMeal = filterReusableMeals(
      recentMeals,
      selectedDate,
      target,
      MealReuseFilter.same,
    );
    final allMeals = filterReusableMeals(
      recentMeals,
      selectedDate,
      target,
      MealReuseFilter.all,
    );
    final prioritized = <RecentMealSummary>[
      ...sameMeal,
      for (final m in allMeals)
        if (!sameMeal.contains(m)) m,
    ].take(6).toList();

    if (recentMealsError != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: AiryCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          radius: BodyTraceTokens.miniCardRadius,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  recentMealsError,
                  style: TextStyle(fontSize: 12.5, color: tokens.inkSecondary),
                ),
              ),
              BodyTraceSoftChip(
                label: '重试',
                onTap: busy
                    ? null
                    : ref
                          .read(bodyTraceControllerProvider.notifier)
                          .loadRecentMeals,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!loaded || prioritized.isEmpty) {
      return const SizedBox.shrink();
    }

    final disabled =
        mealCopyBusy ||
        hasUncertainCopy ||
        busy ||
        BizDate.isFuture(selectedDate, referenceToday: today);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Text(
                  '顺手复用',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '近 14 天常吃组合',
                  style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: onOpenAll,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '全部复用',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: tokens.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: (MediaQuery.textScalerOf(context).scale(62) + 22).clamp(
              82.0,
              132.0,
            ),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: prioritized.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, index) {
                final source = prioritized[index];
                final onCopy = disabled
                    ? null
                    : () => runMealCopyAction(
                        context,
                        () => ref
                            .read(bodyTraceControllerProvider.notifier)
                            .copyMeal(source: source, targetMealType: target),
                        target,
                        onLogged,
                      );
                return SizedBox(
                  width: 278,
                  child: AiryCard(
                    radius: BodyTraceTokens.miniCardRadius,
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    gradient: tokens.mealStripGradient(
                      source.mealType.apiValue,
                    ),
                    child: Row(
                      children: [
                        StickerHero(
                          assetPath: StickerAssets.forMealType(
                            source.mealType.apiValue,
                          ),
                          size: 40,
                          showSparkles: false,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${formatRelativeMealDate(source.date, today)} · ${source.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                summarizeMealItems(source.items),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${source.itemCount} 项 · ${NutritionMath.formatNumber(source.totals.calories)} kcal',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.inkMuted,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: onCopy,
                          style: FilledButton.styleFrom(
                            backgroundColor: tokens.pill,
                            foregroundColor: tokens.inkPrimary,
                            disabledBackgroundColor: tokens.pillMuted,
                            disabledForegroundColor: tokens.inkMuted,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: Text(mealCopyBusy ? '请稍候' : '复用'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 历史餐次复用完整面板：支持「同餐次 / 全部餐次」分段过滤与展开勾选部分条目复制。
class MealReusePanel extends ConsumerStatefulWidget {
  const MealReusePanel({
    super.key,
    required this.target,
    required this.onLogged,
  });

  final MealType target;
  final VoidCallback onLogged;

  @override
  ConsumerState<MealReusePanel> createState() => _MealReusePanelState();
}

class _MealReusePanelState extends ConsumerState<MealReusePanel> {
  MealReuseFilter _filter = MealReuseFilter.same;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (
      selectedDate,
      recentMealsDate,
      recentMealsError,
      recentMeals,
      hasUncertainCopy,
      busy,
    ) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.selectedDate,
          s.recentMealsDate,
          s.recentMealsError,
          s.recentMeals,
          s.uncertainMealCopy != null,
          s.busy,
        ),
      ),
    );
    final loaded = recentMealsDate == selectedDate;
    final meals = filterReusableMeals(
      recentMeals,
      selectedDate,
      widget.target,
      _filter,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: BodyTraceUnderlineTabs<MealReuseFilter>(
            items: const [
              (MealReuseFilter.same, '同餐次'),
              (MealReuseFilter.all, '全部餐次'),
            ],
            selected: _filter,
            onChanged: (value) => setState(() => _filter = value),
            trailing: loaded
                ? Text(
                    '近 14 天 · ${meals.length} 餐',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 8),
        if (hasUncertainCopy) UncertainCopyBanner(onLogged: widget.onLogged),
        if (recentMealsError != null)
          AiryCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    recentMealsError,
                    style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
                  ),
                ),
                BodyTraceSoftChip(
                  label: '重试',
                  icon: Icons.refresh_rounded,
                  onTap: busy
                      ? null
                      : ref
                            .read(bodyTraceControllerProvider.notifier)
                            .loadRecentMeals,
                ),
              ],
            ),
          ),
        if (!loaded && recentMealsError == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: '加载历史餐次'),
            ),
          ),
        if (loaded && meals.isEmpty)
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              children: [
                StickerHero(
                  assetPath: StickerAssets.forMealType(widget.target.apiValue),
                  size: 52,
                  showSparkles: false,
                ),
                const SizedBox(height: 10),
                Text(
                  _filter == MealReuseFilter.same
                      ? '近 14 天没有更早的${widget.target.label}记录。'
                      : '近 14 天没有可复用的其他餐次。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: tokens.inkSecondary),
                ),
                if (_filter == MealReuseFilter.same) ...[
                  const SizedBox(height: 12),
                  BodyTraceSoftChip(
                    label: '查看全部餐次',
                    onTap: () => setState(() => _filter = MealReuseFilter.all),
                  ),
                ],
              ],
            ),
          ),
        if (loaded)
          for (final meal in meals)
            MealReuseCard(
              key: ValueKey('${meal.date}_${meal.mealType.apiValue}'),
              source: meal,
              target: widget.target,
              onLogged: widget.onLogged,
            ),
      ],
    );
  }
}
