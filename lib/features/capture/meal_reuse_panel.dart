import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/meal_reuse_helper.dart';
import '../../core/models/meal_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';

Future<void> _runCopy(
  BuildContext context,
  Future<bool> Function() action,
  MealType target,
  VoidCallback? onLogged,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final route = ModalRoute.of(context);
  try {
    final copied = await action();
    if (!messenger.mounted || !copied) return;
    messenger.showSnackBar(SnackBar(content: Text('已复用到${target.label}')));
    if (route?.isCurrent == true) onLogged?.call();
  } catch (error) {
    if (context.mounted) _showError(context, error);
  }
}

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(error is ApiException ? error.message : '操作失败，请稍后重试。'),
    ),
  );
}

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
    final state = ref.watch(bodyTraceControllerProvider);
    final loaded = state.recentMealsDate == state.selectedDate;
    final meals = filterReusableMeals(
      state.recentMeals,
      state.selectedDate,
      widget.target,
      _filter,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SegmentedPill<MealReuseFilter>(
            items: const [
              (MealReuseFilter.same, '同餐次'),
              (MealReuseFilter.all, '全部餐次'),
            ],
            selected: _filter,
            onChanged: (value) => setState(() => _filter = value),
          ),
        ),
        if (state.uncertainMealCopy != null)
          UncertainCopyBanner(onLogged: widget.onLogged),
        if (state.recentMealsError != null)
          TextButton.icon(
            onPressed: state.busy
                ? null
                : ref
                      .read(bodyTraceControllerProvider.notifier)
                      .loadRecentMeals,
            icon: const Icon(Icons.refresh_rounded),
            label: Text('${state.recentMealsError} · 重试'),
          ),
        if (!loaded && state.recentMealsError == null)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: '加载历史餐次'),
            ),
          ),
        if (loaded && meals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              _filter == MealReuseFilter.same
                  ? '近 14 天没有更早的${widget.target.label}记录。'
                  : '近 14 天没有可复用的其他餐次。',
              textAlign: TextAlign.center,
            ),
          ),
        if (loaded)
          for (final meal in meals)
            MealReuseCard(
              source: meal,
              target: widget.target,
              onLogged: widget.onLogged,
            ),
      ],
    );
  }
}

class MealReuseCard extends ConsumerWidget {
  const MealReuseCard({
    super.key,
    required this.source,
    required this.target,
    this.onLogged,
    this.onOpenHistory,
  });

  final RecentMealSummary source;
  final MealType target;
  final VoidCallback? onLogged;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bodyTraceControllerProvider);
    final tokens = context.tokens;
    final quick = onOpenHistory != null;
    final disabled =
        state.mealCopyBusy ||
        state.uncertainMealCopy != null ||
        state.busy ||
        BizDate.isFuture(state.selectedDate, referenceToday: state.today);
    final onCopy = disabled
        ? null
        : () => _runCopy(
            context,
            () => ref
                .read(bodyTraceControllerProvider.notifier)
                .copyMeal(source: source, targetMealType: target),
            target,
            onLogged,
          );

    if (quick) {
      return AiryCard(
        radius: 999,
        padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
        gradient: tokens.mealStripGradient(target.apiValue),
        onTap: onOpenHistory,
        child: Row(
          children: [
            StickerHero(
              assetPath: StickerAssets.forMealType(target.apiValue),
              size: 34,
              showSparkles: false,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          formatQuickReuseTitle(source, state.today),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${NutritionMath.formatNumber(source.totals.calories)} kcal',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    summarizeMealItems(source.items),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: tokens.inkSecondary),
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
                  horizontal: 13,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(state.mealCopyBusy ? '请稍候' : '复用'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: AiryCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        gradient: tokens.mealStripGradient(source.mealType.apiValue),
        onTap: onOpenHistory,
        child: Row(
          children: [
            StickerHero(
              assetPath: StickerAssets.forMealType(source.mealType.apiValue),
              size: 42,
              showSparkles: false,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatRelativeMealDate(source.date, state.today)} · ${source.label}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    summarizeMealItems(source.items),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: tokens.inkSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${source.itemCount} 项 · ${NutritionMath.formatNumber(source.totals.calories)} kcal',
                    style: TextStyle(
                      color: tokens.inkMuted,
                      fontSize: 11.5,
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
                backgroundColor: tokens.charcoal,
                foregroundColor: tokens.inkOnDark,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(state.mealCopyBusy ? '请稍候' : '复用'),
            ),
          ],
        ),
      ),
    );
  }
}

class UncertainCopyBanner extends ConsumerWidget {
  const UncertainCopyBanner({super.key, this.onLogged});
  final VoidCallback? onLogged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bodyTraceControllerProvider);
    final attempt = state.uncertainMealCopy;
    if (attempt == null) return const SizedBox.shrink();
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    final isTargetDate = attempt.targetDate == state.selectedDate;
    final busy = state.mealCopyBusy || state.busy;
    final checkedEntries = state.summary?.byMeal
        .where((group) => group.mealType == attempt.targetMealType)
        .firstOrNull
        ?.entries;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AiryCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${BizDate.displayMonthDay(attempt.targetDate)} · ${attempt.targetMealType.label}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(attempt.message),
            if (!isTargetDate)
              TextButton(
                onPressed: busy
                    ? null
                    : () => controller.selectDate(attempt.targetDate),
                child: const Text('回到原日期核对'),
              )
            else ...[
              if (attempt.summaryChecked && checkedEntries != null)
                Text(
                  checkedEntries.isEmpty
                      ? '该餐次暂无条目'
                      : checkedEntries
                            .map(
                              (e) =>
                                  '${e.name} ${NutritionMath.formatNumber(e.grams)}g',
                            )
                            .join(' · '),
                ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            try {
                              await controller.verifyUncertainMealCopy();
                            } catch (error) {
                              if (context.mounted) _showError(context, error);
                            }
                          },
                    child: const Text('刷新核对'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _runCopy(
                            context,
                            controller.retryUncertainMealCopy,
                            attempt.targetMealType,
                            onLogged,
                          ),
                    child: const Text('用原编号重试'),
                  ),
                  if (attempt.summaryChecked &&
                      checkedEntries?.isNotEmpty == true)
                    TextButton(
                      onPressed: busy
                          ? null
                          : controller.confirmUncertainMealCopy,
                      child: const Text('确认已入账，关闭提醒'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
