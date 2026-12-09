import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/meal_reuse_helper.dart';
import '../../core/models/meal_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/sticker_hero.dart';

Future<void> _runCopy(
  BuildContext context,
  Future<bool> Function() action,
  MealType target,
  VoidCallback? onLogged, {
  String? successMessage,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final route = ModalRoute.of(context);
  try {
    final copied = await action();
    if (!messenger.mounted || !copied) return;
    messenger.showSnackBar(
      SnackBar(content: Text(successMessage ?? '已复用到${target.label}')),
    );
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

/// Compact full-bleed horizontal strip of recent reusable meals for the unified
/// capture canvas (Scheme B). Same-meal slots are prioritized first.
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
    final state = ref.watch(bodyTraceControllerProvider);
    final loaded = state.recentMealsDate == state.selectedDate;
    final sameMeal = filterReusableMeals(
      state.recentMeals,
      state.selectedDate,
      target,
      MealReuseFilter.same,
    );
    final allMeals = filterReusableMeals(
      state.recentMeals,
      state.selectedDate,
      target,
      MealReuseFilter.all,
    );
    final prioritized = <RecentMealSummary>[
      ...sameMeal,
      for (final m in allMeals)
        if (!sameMeal.contains(m)) m,
    ].take(6).toList();

    if (state.recentMealsError != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: AiryCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          radius: BodyTraceTokens.miniCardRadius,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  state.recentMealsError!,
                  style: TextStyle(fontSize: 12.5, color: tokens.inkSecondary),
                ),
              ),
              BodyTraceSoftChip(
                label: '重试',
                onTap: state.busy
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
        state.mealCopyBusy ||
        state.uncertainMealCopy != null ||
        state.busy ||
        BizDate.isFuture(state.selectedDate, referenceToday: state.today);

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
                  : () => _runCopy(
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
                  gradient: tokens.mealStripGradient(source.mealType.apiValue),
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
                              '${formatRelativeMealDate(source.date, state.today)} · ${source.label}',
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
                        child: Text(state.mealCopyBusy ? '请稍候' : '复用'),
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
    final state = ref.watch(bodyTraceControllerProvider);
    final loaded = state.recentMealsDate == state.selectedDate;
    final meals = filterReusableMeals(
      state.recentMeals,
      state.selectedDate,
      widget.target,
      _filter,
    );
    final isToday = state.selectedDate == state.today;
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
            trailing: Text(
              isToday
                  ? '将复用到今日${widget.target.label}'
                  : '将复用到 ${BizDate.displayMonthDay(state.selectedDate)} ${widget.target.label}',
              style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (state.uncertainMealCopy != null)
          UncertainCopyBanner(onLogged: widget.onLogged),
        if (state.recentMealsError != null)
          AiryCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    state.recentMealsError!,
                    style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
                  ),
                ),
                BodyTraceSoftChip(
                  label: '重试',
                  icon: Icons.refresh_rounded,
                  onTap: state.busy
                      ? null
                      : ref
                            .read(bodyTraceControllerProvider.notifier)
                            .loadRecentMeals,
                ),
              ],
            ),
          ),
        if (!loaded && state.recentMealsError == null)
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

    return _ExpandableMealReuseCard(
      source: source,
      target: target,
      onLogged: onLogged,
    );
  }
}

class _ExpandableMealReuseCard extends ConsumerStatefulWidget {
  const _ExpandableMealReuseCard({
    required this.source,
    required this.target,
    this.onLogged,
  });

  final RecentMealSummary source;
  final MealType target;
  final VoidCallback? onLogged;

  @override
  ConsumerState<_ExpandableMealReuseCard> createState() =>
      _ExpandableMealReuseCardState();
}

class _ExpandableMealReuseCardState
    extends ConsumerState<_ExpandableMealReuseCard> {
  bool _expanded = false;
  late Set<int> _selectedIndices;

  @override
  void initState() {
    super.initState();
    _selectedIndices = _allIndices(widget.source.items.length);
  }

  bool _sameItems(List<RecentMealItem> a, List<RecentMealItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].grams != b[i].grams) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant _ExpandableMealReuseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final mealChanged =
        oldWidget.source.date != widget.source.date ||
        oldWidget.source.mealType != widget.source.mealType;
    if (mealChanged || !_sameItems(oldWidget.source.items, widget.source.items)) {
      _selectedIndices = _allIndices(widget.source.items.length);
      if (mealChanged) _expanded = false;
    }
  }

  Set<int> _allIndices(int count) => {for (var i = 0; i < count; i++) i};

  void _toggleItem(int index) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIndices.contains(index)) {
        _selectedIndices.remove(index);
      } else {
        _selectedIndices.add(index);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bodyTraceControllerProvider);
    final tokens = context.tokens;
    final source = widget.source;
    final items = source.items;
    final canPick = items.isNotEmpty;
    final selectedCount = canPick ? _selectedIndices.length : source.itemCount;
    final allSelected = !canPick || selectedCount == items.length;
    final noneSelected = canPick && selectedCount == 0;
    final selectedItems = [
      for (var i = 0; i < items.length; i++)
        if (_selectedIndices.contains(i)) items[i],
    ];
    final selectedCalories = allSelected
        ? source.totals.calories
        : selectedItems.fold<double>(0, (sum, item) => sum + item.calories);

    final baseDisabled =
        state.mealCopyBusy ||
        state.uncertainMealCopy != null ||
        state.busy ||
        BizDate.isFuture(state.selectedDate, referenceToday: state.today);
    final disabled = baseDisabled || noneSelected;

    final onCopy = disabled
        ? null
        : () {
            final ctrl = ref.read(bodyTraceControllerProvider.notifier);
            if (allSelected) {
              _runCopy(
                context,
                () => ctrl.copyMeal(
                  source: source,
                  targetMealType: widget.target,
                ),
                widget.target,
                widget.onLogged,
              );
            } else {
              _runCopy(
                context,
                () => ctrl.copyMealItems(
                  source: source,
                  targetMealType: widget.target,
                  items: selectedItems,
                ),
                widget.target,
                widget.onLogged,
                successMessage:
                    '已复用 ${selectedItems.length} 项到${widget.target.label}',
              );
            }
          };

    final buttonLabel = state.mealCopyBusy
        ? '请稍候'
        : noneSelected
        ? '请勾选'
        : allSelected
        ? '复用'
        : '复用 $selectedCount 项';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: AiryCard(
        padding: EdgeInsets.zero,
        gradient: tokens.mealStripGradient(source.mealType.apiValue),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: canPick
                  ? () {
                      HapticFeedback.selectionClick();
                      setState(() => _expanded = !_expanded);
                    }
                  : null,
              borderRadius: _expanded && canPick
                  ? const BorderRadius.vertical(
                      top: Radius.circular(BodyTraceTokens.cardRadius),
                    )
                  : BorderRadius.circular(BodyTraceTokens.cardRadius),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                child: Row(
                  children: [
                    StickerHero(
                      assetPath: StickerAssets.forMealType(
                        source.mealType.apiValue,
                      ),
                      size: 44,
                      showSparkles: false,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${formatRelativeMealDate(source.date, state.today)} · ${source.label}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ),
                              if (canPick) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  _expanded
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: tokens.inkMuted,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            summarizeMealItems(items),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: tokens.inkSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            allSelected
                                ? '${source.itemCount} 项 · ${NutritionMath.formatNumber(selectedCalories)} kcal'
                                : '已选 $selectedCount/${items.length} 项 · ${NutritionMath.formatNumber(selectedCalories)} kcal',
                            style: TextStyle(
                              color: tokens.inkMuted,
                              fontSize: 11.5,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: onCopy,
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.charcoal,
                        foregroundColor: tokens.inkOnDark,
                        disabledBackgroundColor: tokens.pillMuted,
                        disabledForegroundColor: tokens.inkMuted,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(buttonLabel),
                    ),
                  ],
                ),
              ),
            ),
            if (_expanded && canPick) ...[
              const Divider(height: 1),
              ColoredBox(
                color: tokens.card.withValues(alpha: 0.9),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    Row(
                      children: [
                        Text(
                          '勾选需要复用的条目',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkSecondary,
                          ),
                        ),
                        const Spacer(),
                        if (!allSelected)
                          GestureDetector(
                            onTap: baseDisabled
                                ? null
                                : () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedIndices = _allIndices(
                                        items.length,
                                      ),
                                    );
                                  },
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Text(
                                '恢复全选',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.sage,
                                ),
                              ),
                            ),
                          )
                        else
                          Text(
                            '全选将整餐复制',
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.inkMuted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      InkWell(
                        key: ValueKey(
                          'reuse_pick_${source.date}_${source.mealType.apiValue}_$i',
                        ),
                        onTap: baseDisabled ? null : () => _toggleItem(i),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                width: 19,
                                height: 19,
                                decoration: BoxDecoration(
                                  color: _selectedIndices.contains(i)
                                      ? tokens.charcoal
                                      : tokens.pill,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: _selectedIndices.contains(i)
                                    ? Icon(
                                        Icons.check_rounded,
                                        size: 13,
                                        color: tokens.inkOnDark,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: items[i].name,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: _selectedIndices.contains(i)
                                              ? tokens.inkPrimary
                                              : tokens.inkMuted,
                                          decoration:
                                              _selectedIndices.contains(i)
                                              ? null
                                              : TextDecoration.lineThrough,
                                        ),
                                      ),
                                      TextSpan(
                                        text:
                                            '  ${NutritionMath.formatNumber(items[i].grams)}g',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                          fontFeatures: AppTheme.tabularNums,
                                        ),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${NutritionMath.formatNumber(items[i].calories)} kcal',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: _selectedIndices.contains(i)
                                      ? tokens.inkSecondary
                                      : tokens.inkMuted,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    ],
                  ),
                ),
              ),
            ],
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
    final tokens = context.tokens;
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
      padding: const EdgeInsets.only(bottom: 10),
      child: AiryCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: tokens.coral,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${BizDate.displayMonthDay(attempt.targetDate)} · ${attempt.targetMealType.label}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              attempt.message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 10),
            if (!isTargetDate)
              BodyTraceSoftChip(
                label: '回到原日期核对',
                onTap: busy
                    ? null
                    : () => controller.selectDate(attempt.targetDate),
              )
            else ...[
              if (attempt.summaryChecked && checkedEntries != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    checkedEntries.isEmpty
                        ? '该餐次暂无条目'
                        : checkedEntries
                              .map(
                                (e) =>
                                    '${e.name} ${NutritionMath.formatNumber(e.grams)}g',
                              )
                              .join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  BodyTraceSoftChip(
                    label: '刷新核对',
                    onTap: busy
                        ? null
                        : () async {
                            try {
                              await controller.verifyUncertainMealCopy();
                            } catch (error) {
                              if (context.mounted) _showError(context, error);
                            }
                          },
                  ),
                  BodyTraceSoftChip(
                    label: '用原编号重试',
                    selected: true,
                    onTap: busy
                        ? null
                        : () => _runCopy(
                            context,
                            controller.retryUncertainMealCopy,
                            attempt.targetMealType,
                            onLogged,
                          ),
                  ),
                  if (attempt.summaryChecked &&
                      checkedEntries?.isNotEmpty == true)
                    BodyTraceSoftChip(
                      label: '确认已入账，关闭提醒',
                      backgroundColor: tokens.sageSoft,
                      foregroundColor: tokens.sage,
                      onTap: busy
                          ? null
                          : controller.confirmUncertainMealCopy,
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
