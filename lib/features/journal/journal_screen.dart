import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/meal_reuse_helper.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/open_air_stat.dart';
import '../../core/widgets/sticker_hero.dart';
import '../capture/meal_reuse_panel.dart';
import '../capture/quick_capture_screen.dart';
import '../trends/diet_trends_screen.dart';
import 'meal_detail_screen.dart';
import 'meal_photo_card.dart';

/// Screen 01 · 今日口袋（`wash-green`）.
class JournalScreen extends ConsumerWidget {
  const JournalScreen({
    super.key,
    required this.onOpenSupplements,
    required this.onOpenBody,
    required this.onOpenCapture,
  });

  final VoidCallback onOpenSupplements;
  final VoidCallback onOpenBody;
  final VoidCallback onOpenCapture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final today = state.today;
    final selectedDate = state.selectedDate;
    final summary = state.summary?.date == selectedDate ? state.summary : null;
    final groups = [
      ...?summary?.byMeal,
      for (final type in MealType.values)
        if (state.pendingPhotosFor(selectedDate, type).isNotEmpty &&
            (summary?.byMeal.every((g) => g.mealType != type) ?? true))
          MealGroup(
            mealType: type,
            label: type.label,
            entries: const [],
            photos: const [],
          ),
    ];
    final isToday = selectedDate == today;
    final shortcuts = <MealType, RecentMealSummary>{
      if (summary != null && state.recentMealsDate == selectedDate)
        for (final group in summary.byMeal)
          if (group.entries.isEmpty)
            group.mealType: ?findLatestSameMeal(
              state.recentMeals,
              selectedDate,
              group.mealType,
            ),
    };
    void openHistory([MealType? target]) {
      Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) =>
              QuickCaptureScreen(initialMealType: target, openHistory: true),
        ),
      );
    }

    final totalCal = summary?.totals.calories ?? 0;
    final goalCal = summary?.goals.calories ?? state.goals.calories.toDouble();
    final remainingCal = goalCal - totalCal;
    final progress = goalCal > 0 ? (totalCal / goalCal).clamp(0.0, 1.0) : 0.0;

    final suppDash = state.supplements;
    final suppToday = suppDash?.recentDays
        .where((d) => d.date == selectedDate)
        .firstOrNull;
    final latestWeight = state.measurements?.latestWeight;

    // 7-day strip: 5 past days + today + 1 future day (disabled per spec).
    final weekDates = [
      for (var delta = -5; delta <= 1; delta++) BizDate.shift(today, delta),
    ];
    final olderPendingDates = state.pendingPhotos
        .map((item) => item.slot.date)
        .where(
          (date) => date.compareTo(weekDates.first) < 0 && date != selectedDate,
        )
        .toSet();

    return RefreshIndicator(
      color: tokens.charcoal,
      onRefresh: () =>
          ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '今日食光',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        if (state.isDemo)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.card.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '演示模式',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.sage,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      BizDate.displayHeader(selectedDate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AiryCard(
                radius: 999,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DietTrendsScreen(),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.trending_up_rounded,
                      size: 15,
                      color: tokens.sage,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '趋势',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isToday) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(bodyTraceControllerProvider.notifier)
                        .selectDate(today);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.charcoal,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '回今天',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkOnDark,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),

          // Frameless 7-day strip (future dates disabled)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final ymd in weekDates)
                _DayStripCell(
                  ymd: ymd,
                  isSelected: ymd == selectedDate,
                  isFuture: BizDate.isFuture(ymd, referenceToday: today),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(bodyTraceControllerProvider.notifier)
                        .selectDate(ymd);
                  },
                ),
            ],
          ),
          if (olderPendingDates.isNotEmpty)
            Wrap(
              children: [
                for (final date in olderPendingDates)
                  TextButton(
                    onPressed: () => ref
                        .read(bodyTraceControllerProvider.notifier)
                        .selectDate(date),
                    child: Text('查看 ${BizDate.displayMonthDay(date)} 待核对餐照'),
                  ),
              ],
            ),
          const SizedBox(height: 16),

          if (state.errorMessage != null)
            AiryCard(
              child: Row(
                children: [
                  Expanded(child: Text(state.errorMessage!)),
                  TextButton(
                    onPressed: state.busy
                        ? null
                        : ref
                              .read(bodyTraceControllerProvider.notifier)
                              .refreshAll,
                    child: const Text('重试刷新'),
                  ),
                ],
              ),
            ),
          if (summary == null && state.busy)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: CircularProgressIndicator(semanticsLabel: '正在加载日记'),
              ),
            ),
          if (state.uncertainMealCopy != null) const UncertainCopyBanner(),
          if (summary == null)
            for (final group in groups) ...[
              _MealPouchCard(
                date: selectedDate,
                group: group,
                onTapEntry: (entry) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MealDetailScreen(initialEntry: entry),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
          if (summary != null) ...[
            // Airy calorie card + thin 4pt sage progress bar + 3-col open-air macros
            AiryCard(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            remainingCal >= 0 ? '今日还可摄入' : '已超出目标',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                NutritionMath.formatNumber(remainingCal.abs()),
                                style: TextStyle(
                                  fontSize: 32,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                  color: remainingCal >= 0
                                      ? tokens.inkPrimary
                                      : tokens.coral,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'kcal',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '已记录 ${NutritionMath.formatNumber(totalCal)}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkSecondary,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '目标 ${NutritionMath.formatNumber(goalCal)} kcal',
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.inkMuted,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 4,
                      child: Stack(
                        children: [
                          Container(color: tokens.hairline),
                          FractionallySizedBox(
                            widthFactor: progress,
                            child: Container(
                              decoration: BoxDecoration(
                                color: remainingCal >= 0
                                    ? tokens.sage
                                    : tokens.coral,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OpenAirStat(
                          label: '碳水',
                          value:
                              '${NutritionMath.formatNumber(summary.totals.carbs)}g',
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: '蛋白质',
                          value:
                              '${NutritionMath.formatNumber(summary.totals.protein)}g',
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: '脂肪',
                          value:
                              '${NutritionMath.formatNumber(summary.totals.fat)}g',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Meal sticker stream
            Row(
              children: [
                Text(
                  '今日餐食贴纸',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () => openHistory(),
                  borderRadius: BorderRadius.circular(999),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 36),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '复用历史',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkSecondary,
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
                ),
              ],
            ),
            const SizedBox(height: 6),

            if (state.recentMealsError != null)
              TextButton(
                onPressed: ref
                    .read(bodyTraceControllerProvider.notifier)
                    .loadRecentMeals,
                child: const Text('历史餐次加载失败，重试'),
              ),
            if (shortcuts.isEmpty &&
                groups.every(
                  (group) =>
                      group.entries.isEmpty &&
                      group.photos.isEmpty &&
                      state
                          .pendingPhotosFor(selectedDate, group.mealType)
                          .isEmpty,
                ))
              AiryCard(
                onTap: onOpenCapture,
                child: Row(
                  children: [
                    const StickerHero(
                      assetPath: StickerAssets.salad,
                      size: 62,
                      showSparkles: false,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '口袋还是空的',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '点底部 + 拍张餐照，或直接说一句「吃了什么」贴进今天',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              if (shortcuts.isNotEmpty) ...[
                _QuickReuseStrip(
                  shortcuts: [
                    for (final type in MealType.values)
                      if (shortcuts[type] case final source?) (type, source),
                  ],
                  onOpenHistory: openHistory,
                ),
                const SizedBox(height: 12),
              ],
              for (final group in groups)
                if (group.entries.isNotEmpty ||
                    group.photos.isNotEmpty ||
                    state
                        .pendingPhotosFor(selectedDate, group.mealType)
                        .isNotEmpty) ...[
                  _MealPouchCard(
                    date: selectedDate,
                    group: group,
                    onTapEntry: (entry) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MealDetailScreen(initialEntry: entry),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          ],

          const SizedBox(height: 6),

          // Mini dual sticker cards (Supplements + Weight)
          Row(
            children: [
              Expanded(
                child: AiryCard(
                  radius: BodyTraceTokens.miniCardRadius,
                  padding: const EdgeInsets.all(14),
                  onTap: onOpenSupplements,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const StickerHero(
                            assetPath: StickerAssets.supplements,
                            size: 46,
                            showSparkles: false,
                          ),
                          const Spacer(),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '每日补剂',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        suppToday != null
                            ? '${suppToday.completed} / ${suppToday.planned} 已打卡'
                            : '点击打卡',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AiryCard(
                  radius: BodyTraceTokens.miniCardRadius,
                  padding: const EdgeInsets.all(14),
                  onTap: onOpenBody,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const StickerHero(
                            assetPath: StickerAssets.scale,
                            size: 46,
                            showSparkles: false,
                          ),
                          const Spacer(),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '最新体重',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        latestWeight?.value != null
                            ? '${latestWeight!.value} kg'
                            : '暂未记录',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayStripCell extends StatelessWidget {
  const _DayStripCell({
    required this.ymd,
    required this.isSelected,
    required this.isFuture,
    required this.onTap,
  });

  final String ymd;
  final bool isSelected;
  final bool isFuture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dayNum = BizDate.parse(ymd).day.toString();
    final weekday = BizDate.shortWeekday(ymd);

    return GestureDetector(
      onTap: isFuture ? null : onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: isFuture ? 0.36 : 1.0,
        child: SizedBox(
          width: 44,
          child: Column(
            children: [
              Text(
                weekday,
                style: TextStyle(
                  fontSize: 11,
                  color: isSelected ? tokens.inkPrimary : tokens.inkMuted,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? tokens.charcoal : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  dayNum,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? tokens.inkOnDark : tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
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

class _QuickReuseStrip extends StatelessWidget {
  const _QuickReuseStrip({
    required this.shortcuts,
    required this.onOpenHistory,
  });

  final List<(MealType, RecentMealSummary)> shortcuts;
  final void Function(MealType target) onOpenHistory;

  @override
  Widget build(BuildContext context) {
    if (shortcuts.length == 1) {
      final (type, source) = shortcuts.single;
      return MealReuseCard(
        source: source,
        target: type,
        onOpenHistory: () => onOpenHistory(type),
      );
    }

    final cardWidth = (MediaQuery.sizeOf(context).width - 68).clamp(
      260.0,
      324.0,
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < shortcuts.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            SizedBox(
              width: cardWidth,
              child: MealReuseCard(
                source: shortcuts[i].$2,
                target: shortcuts[i].$1,
                onOpenHistory: () => onOpenHistory(shortcuts[i].$1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Unified meal pouch card ("一餐一袋"): merges meal photos, default sticker,
/// capture pill, pending upload notice, and hairline-separated food entries.
class _MealPouchCard extends ConsumerWidget {
  const _MealPouchCard({
    required this.date,
    required this.group,
    required this.onTapEntry,
  });

  final String date;
  final MealGroup group;
  final void Function(MealEntry entry) onTapEntry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final hasPending = ref.watch(
      bodyTraceControllerProvider.select(
        (state) => state.pendingPhotos.any(
          (p) => p.slot.date == date && p.slot.mealType == group.mealType,
        ),
      ),
    );
    final entries = group.entries;
    final hasEntries = entries.isNotEmpty;
    final totalCarbs = entries.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalProtein = entries.fold<double>(0, (sum, e) => sum + e.protein);
    final totalFat = entries.fold<double>(0, (sum, e) => sum + e.fat);

    return AiryCard(
      padding: EdgeInsets.fromLTRB(16, 14, 16, hasEntries ? 6 : 14),
      gradient: tokens.mealPouchGradient(group.mealType.apiValue),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MealPhotoHeroSlot(
                group: group,
                heroTag: entries.length == 1
                    ? 'meal-sticker-${entries.single.id}'
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          group.label,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.card.withValues(alpha: 0.86),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            hasEntries ? '${entries.length} 项' : '餐照',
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
                    const SizedBox(height: 3),
                    if (hasEntries)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: NutritionMath.formatNumber(
                                group.totalCalories,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' kcal · 碳${NutritionMath.formatNumber(totalCarbs)} 蛋${NutritionMath.formatNumber(totalProtein)} 脂${NutritionMath.formatNumber(totalFat)}',
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      )
                    else
                      Text(
                        group.photos.isNotEmpty
                            ? '${group.photos.length} 张餐照贴纸'
                            : '餐照待核对',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MealPhotoCapturePill(date: date, group: group),
            ],
          ),
          if (hasPending) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: tokens.hairline),
            const SizedBox(height: 8),
            MealPendingPhotosNotice(date: date, group: group),
          ],
          if (hasEntries) ...[
            const SizedBox(height: 12),
            for (final entry in entries) ...[
              Divider(height: 1, thickness: 1, color: tokens.hairline),
              InkWell(
                onTap: () => onTapEntry(entry),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    entry.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${NutritionMath.formatNumber(entry.grams)}g',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.inkMuted,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '蛋白 ${NutritionMath.formatNumber(entry.protein)}g · 碳水 ${NutritionMath.formatNumber(entry.carbs)}g · 脂肪 ${NutritionMath.formatNumber(entry.fat)}g',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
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
                        children: [
                          Text(
                            NutritionMath.formatNumber(entry.calories),
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                          Text(
                            'kcal',
                            style: TextStyle(
                              fontSize: 10,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
