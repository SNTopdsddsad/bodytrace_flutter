import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/meal_reuse_helper.dart';
import '../../core/models/meal_models.dart';
import '../../core/models/profile_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/sticker_hero.dart';
import '../capture/meal_reuse_panel.dart';
import '../capture/quick_capture_screen.dart';
import '../trends/diet_trends_screen.dart';
import '../workouts/workout_entry_cards.dart';
import 'meal_action_widgets.dart';
import 'meal_detail_screen.dart';
import 'meal_photo_card.dart';

enum _EntryQuickAction { editGrams, deleteEntry, clearMeal }

enum _MealHeaderQuickAction { clearMeal }

/// Screen 01 · 今日口袋（`wash-green`）.
class JournalScreen extends ConsumerStatefulWidget {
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
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  final ValueNotifier<String?> _openSwipeKey = ValueNotifier<String?>(null);
  bool _preparingClear = false;
  bool _pickingDate = false;

  @override
  void dispose() {
    _openSwipeKey.dispose();
    super.dispose();
  }

  void _showFloatingFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final tokens = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final dockOffset = (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(20, 0, 20, dockOffset),
          backgroundColor: isError ? tokens.coral : tokens.charcoal,
          shape: const StadiumBorder(),
          duration: const Duration(seconds: 3),
          content: Text(
            message,
            style: TextStyle(fontSize: 13, color: tokens.inkOnDark),
          ),
        ),
      );
  }

  void _deleteEntry(MealEntry entry) {
    _openSwipeKey.value = null;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    ref.read(bodyTraceControllerProvider.notifier).stageDeleteMealEntry(entry);
  }

  Future<void> _editEntryGrams(MealEntry entry) async {
    final next = await showMealGramsEditorSheet(context, entry);
    if (next == null || !mounted) return;
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .updateMealGrams(entry: entry, nextGrams: next);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _showFloatingFeedback(
        '已更新「${entry.name}」为 ${NutritionMath.formatNumber(next)}g',
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '更新份量失败，请稍后重试。';
      _showFloatingFeedback(message, isError: true);
    }
  }

  Future<void> _openEntryContextMenu(
    MealEntry entry,
    MealGroup group,
    Rect anchorRect,
  ) async {
    final state = ref.read(bodyTraceControllerProvider);
    final canClear =
        !BizDate.isFuture(state.selectedDate, referenceToday: state.today) &&
        !state.mealClearBusy &&
        (group.entries.isNotEmpty || group.photos.isNotEmpty);
    final choice = await showMealContextPillMenu<_EntryQuickAction>(
      context: context,
      anchorRect: anchorRect,
      actions: [
        const MealContextAction(
          value: _EntryQuickAction.editGrams,
          label: '改克数',
          icon: Icons.tune_rounded,
        ),
        const MealContextAction(
          value: _EntryQuickAction.deleteEntry,
          label: '删除',
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
        if (canClear)
          MealContextAction(
            value: _EntryQuickAction.clearMeal,
            label: '清空${group.label}',
            icon: Icons.layers_clear_outlined,
            destructive: true,
          ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _EntryQuickAction.editGrams:
        await _editEntryGrams(entry);
      case _EntryQuickAction.deleteEntry:
        _deleteEntry(entry);
      case _EntryQuickAction.clearMeal:
        await _requestClearMeal(group.mealType);
    }
  }

  Future<void> _openHeaderContextMenu(
    MealGroup group,
    Rect anchorRect,
  ) async {
    final choice = await showMealContextPillMenu<_MealHeaderQuickAction>(
      context: context,
      anchorRect: anchorRect,
      actions: [
        MealContextAction(
          value: _MealHeaderQuickAction.clearMeal,
          label: '清空${group.label}',
          icon: Icons.layers_clear_outlined,
          destructive: true,
        ),
      ],
    );
    if (!mounted || choice == null) return;
    await _requestClearMeal(group.mealType);
  }

  Future<void> _openTrends() async {
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    if (controller.hasPendingMealDeletion) {
      await controller.flushPendingMealDeletion();
      if (!mounted) return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const DietTrendsScreen()),
    );
  }

  void _openMealInput(MealType mealType) {
    _openSwipeKey.value = null;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => QuickCaptureScreen(
          initialMealType: mealType,
          openAi: false,
          initialMode: CaptureMode.input,
        ),
      ),
    );
  }

  Future<void> _pickDate(String selectedDate, String today) async {
    if (_pickingDate) return;
    _pickingDate = true;
    HapticFeedback.selectionClick();
    try {
      final picked = await pickPastBizDate(
        context,
        initialDate: selectedDate,
        today: today,
      );
      if (picked == null || !mounted) return;
      final currentSelected = ref.read(bodyTraceControllerProvider).selectedDate;
      if (picked == currentSelected) return;
      await ref.read(bodyTraceControllerProvider.notifier).selectDate(picked);
    } finally {
      _pickingDate = false;
    }
  }

  Future<void> _requestClearMeal(MealType mealType) async {
    if (_preparingClear) return;
    _preparingClear = true;
    _openSwipeKey.value = null;
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    final MealGroup? group;
    try {
      group = await controller.prepareMealForClear(mealType);
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '无法读取餐次信息，请稍后重试。';
      _showFloatingFeedback(message, isError: true);
      return;
    } finally {
      _preparingClear = false;
    }
    if (!mounted || group == null) return;
    if (group.entries.isEmpty && group.photos.isEmpty) {
      _showFloatingFeedback('${group.label}已经是空的');
      return;
    }
    final version = group.version;
    if (version == null || version.isEmpty) {
      _showFloatingFeedback('餐次版本未就绪，请下拉刷新后重试。', isError: true);
      return;
    }

    final beforeState = ref.read(bodyTraceControllerProvider);
    final targetDate = beforeState.selectedDate;
    final confirmed = await showClearMealConfirmDialog(
      context: context,
      date: targetDate,
      today: beforeState.today,
      group: group,
    );
    if (!confirmed || !mounted) return;
    if (ref.read(bodyTraceControllerProvider).selectedDate != targetDate) {
      return;
    }

    try {
      final cleared = await controller.clearMeal(
        date: targetDate,
        mealType: mealType,
        version: version,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      final msg = switch ((cleared.mealEntries > 0, cleared.mealPhotos > 0)) {
        (true, true) =>
          '已清空${group.label}（${cleared.mealEntries} 条食物、${cleared.mealPhotos} 张餐照）',
        (true, false) => '已清空${group.label}（${cleared.mealEntries} 条食物）',
        (false, true) => '已清空${group.label}（${cleared.mealPhotos} 张餐照）',
        (false, false) => '${group.label}原本就是空的',
      };
      _showFloatingFeedback(msg);
    } on MealClearConflictException catch (conflict) {
      if (!mounted) return;
      _showFloatingFeedback(conflict.message, isError: true);
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '清空失败，请稍后重试。';
      _showFloatingFeedback(message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(
      bodyTraceControllerProvider.select((s) => s.selectedDate),
      (_, _) => _openSwipeKey.value = null,
    );
    ref.listen<MealNotice?>(
      bodyTraceControllerProvider.select((s) => s.mealNotice),
      (prev, next) {
        if (next != null && next.id != prev?.id) {
          _showFloatingFeedback(next.message, isError: next.isError);
        }
      },
    );

    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final pendingDelete = state.pendingMealDeletion;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final undoBottomOffset =
        (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;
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

    final suppDash = state.supplements;
    final suppToday = suppDash?.recentDays
        .where((d) => d.date == selectedDate)
        .firstOrNull;
    final latestWeight = state.measurements?.latestWeight;

    // 7-day strip: 5 past days + today + 1 future day (disabled per spec).
    final weekDates = [
      for (var delta = -5; delta <= 1; delta++) BizDate.shift(today, delta),
    ];
    final isBeforeWeekStrip = selectedDate.compareTo(weekDates.first) < 0;
    final recordedMealTypes = <MealType>{
      for (final group in groups)
        if (group.entries.isNotEmpty ||
            group.photos.isNotEmpty ||
            state.pendingPhotosFor(selectedDate, group.mealType).isNotEmpty)
          group.mealType,
    };
    final missingMeals = [
      for (final type in MealType.values)
        if (!recordedMealTypes.contains(type)) type,
    ];
    final olderPendingDates = state.pendingPhotos
        .map((item) => item.slot.date)
        .where(
          (date) => date.compareTo(weekDates.first) < 0 && date != selectedDate,
        )
        .toSet();

    return Stack(
      children: [
        NotificationListener<ScrollStartNotification>(
          onNotification: (_) {
            if (_openSwipeKey.value != null) {
              _openSwipeKey.value = null;
            }
            return false;
          },
          child: RefreshIndicator(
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
                    Semantics(
                      button: true,
                      label: '切换查看日期',
                      child: InkWell(
                        key: const ValueKey('journal-date-picker-trigger'),
                        onTap: () => _pickDate(selectedDate, today),
                        borderRadius: BorderRadius.circular(999),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 32),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: 1,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 4,
                              ),
                              child: Text(
                                '${BizDate.displayHeader(selectedDate)} ▾',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.inkSecondary,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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
                onTap: _openTrends,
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

          if (isBeforeWeekStrip) ...[
            _HistoricalDateNoticePill(
              date: selectedDate,
              onTap: () => _pickDate(selectedDate, today),
            ),
            const SizedBox(height: 10),
          ],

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
          if (summary == null && !state.busy && state.isOfflineCached)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: AiryCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isToday
                          ? '今日暂无离线缓存'
                          : '${BizDate.displayMonthDay(selectedDate)}暂无离线缓存',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '可点击上方日期条回看近期已同步记录，或恢复网络后点击顶部「重试连接」。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (state.uncertainMealCopy != null) const UncertainCopyBanner(),
          if (summary == null)
            for (final group in groups) ...[
              _MealPouchCard(
                date: selectedDate,
                group: group,
                openSwipeKey: _openSwipeKey,
                onTapEntry: (entry) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MealDetailScreen(initialEntry: entry),
                    ),
                  );
                },
                onDeleteEntry: _deleteEntry,
                onLongPressEntry: _openEntryContextMenu,
                onClearMeal: _requestClearMeal,
                onLongPressHeader: _openHeaderContextMenu,
                onQuickLog: _openMealInput,
              ),
              const SizedBox(height: 12),
            ],
          if (summary != null) ...[
            // Airy intake progress card: fine breathing ring + 3-col macro silk bars
            _IntakeProgressCard(
              summary: summary,
              fallbackGoals: state.goals,
              isToday: isToday,
            ),
            const SizedBox(height: 18),

            // Meal sticker stream
            Row(
              children: [
                Text(
                  isToday ? '今日餐食贴纸' : '当日餐食贴纸',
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
                onTap: widget.onOpenCapture,
                child: Row(
                  children: [
                    const StickerHero(
                      assetPath: StickerAssets.mealLunch,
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
                            isToday
                                ? '点底部 + 拍张餐照，或输入吃了什么贴进今天'
                                : '点底部 + 拍张餐照，或输入吃了什么贴进${BizDate.displayMonthDay(selectedDate)}',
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
                    openSwipeKey: _openSwipeKey,
                    onTapEntry: (entry) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MealDetailScreen(initialEntry: entry),
                        ),
                      );
                    },
                    onDeleteEntry: _deleteEntry,
                    onLongPressEntry: _openEntryContextMenu,
                    onClearMeal: _requestClearMeal,
                    onLongPressHeader: _openHeaderContextMenu,
                    onQuickLog: _openMealInput,
                  ),
                  const SizedBox(height: 12),
                ],
            ],
            if (!BizDate.isFuture(selectedDate, referenceToday: today) &&
                missingMeals.isNotEmpty) ...[
              if (recordedMealTypes.isEmpty) const SizedBox(height: 12),
              _MissingMealsQuickStrip(
                missingMeals: missingMeals,
                onTapMeal: _openMealInput,
              ),
              const SizedBox(height: 10),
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
                  onTap: widget.onOpenSupplements,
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
                  onTap: widget.onOpenBody,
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
          const JournalWorkoutStrip(),
        ],
      ),
    ),
        ),
          if (pendingDelete != null)
          Positioned(
            left: 20,
            right: 20,
            bottom: undoBottomOffset,
            child: Center(
              child: MealDeleteUndoBar(
                pending: pendingDelete,
                duration: ref
                    .read(bodyTraceControllerProvider.notifier)
                    .mealDeleteUndoWindow,
                onUndo: () => ref
                    .read(bodyTraceControllerProvider.notifier)
                    .undoPendingMealDeletion(),
                onDismiss: () => ref
                    .read(bodyTraceControllerProvider.notifier)
                    .flushPendingMealDeletion(),
              ),
            ),
          ),
      ],
    );
  }
}

class _IntakeProgressCard extends StatelessWidget {
  const _IntakeProgressCard({
    required this.summary,
    required this.fallbackGoals,
    required this.isToday,
  });

  final DailySummary summary;
  final DailyGoals fallbackGoals;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final totalCal = summary.totals.calories;
    final goalCal = summary.goals.calories > 0
        ? summary.goals.calories
        : fallbackGoals.calories.toDouble();
    final goalCarbs = summary.goals.carbs > 0
        ? summary.goals.carbs
        : fallbackGoals.carbs.toDouble();
    final goalProtein = summary.goals.protein > 0
        ? summary.goals.protein
        : fallbackGoals.protein.toDouble();
    final goalFat = summary.goals.fat > 0
        ? summary.goals.fat
        : fallbackGoals.fat.toDouble();

    final hasCalGoal = goalCal > 0;
    final ratio = hasCalGoal ? totalCal / goalCal : 0.0;
    final progress = ratio.clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    final remainingCal = goalCal - totalCal;
    final remainingText = NutritionMath.formatNumber(remainingCal.abs());
    final isOver = hasCalGoal && remainingCal < 0 && remainingText != '0';
    final isHit = hasCalGoal && remainingText == '0';
    final accent = isOver ? tokens.coral : tokens.sage;

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isToday ? '今日已摄入' : '当日已摄入',
                      style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            NutritionMath.formatNumber(totalCal),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 31,
                              height: 1.08,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'kcal',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    if (hasCalGoal) ...[
                      const SizedBox(height: 8),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '目标 ${NutritionMath.formatNumber(goalCal)} · ',
                            ),
                            TextSpan(
                              text: isOver
                                  ? '超出 $remainingText'
                                  : isHit
                                  ? '刚好达标'
                                  : '还可摄入 $remainingText',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkSecondary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasCalGoal) ...[
                const SizedBox(width: 14),
                _CalorieProgressRing(
                  progress: progress,
                  percent: percent,
                  statusLabel: isOver
                      ? '超出'
                      : (percent >= 100 || isHit)
                      ? '达标'
                      : '进度',
                  accentColor: accent,
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: tokens.hairline),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MacroProgressCell(
                  label: '碳水',
                  value: summary.totals.carbs,
                  goal: goalCarbs,
                  color: summary.totals.carbs > goalCarbs && goalCarbs > 0
                      ? tokens.coral
                      : tokens.honey,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MacroProgressCell(
                  label: '蛋白质',
                  value: summary.totals.protein,
                  goal: goalProtein,
                  color: tokens.sage,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MacroProgressCell(
                  label: '脂肪',
                  value: summary.totals.fat,
                  goal: goalFat,
                  color: summary.totals.fat > goalFat && goalFat > 0
                      ? tokens.coral
                      : tokens.peach,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CalorieProgressRing extends StatelessWidget {
  const _CalorieProgressRing({
    required this.progress,
    required this.percent,
    required this.statusLabel,
    required this.accentColor,
  });

  final double progress;
  final int percent;
  final String statusLabel;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      label: '热量目标$statusLabel $percent%',
      child: SizedBox.square(
        dimension: 72,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: progress),
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          builder: (context, animatedProgress, child) {
            return CustomPaint(
              painter: _RingPainter(
                progress: animatedProgress,
                trackColor: tokens.hairline,
                progressColor: accentColor,
                strokeWidth: 5,
              ),
              child: child,
            );
          },
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$percent%',
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 1.0,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;
    final arcPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final sweep = (progress.clamp(0.0, 1.0)) * math.pi * 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _MacroProgressCell extends StatelessWidget {
  const _MacroProgressCell({
    required this.label,
    required this.value,
    required this.goal,
    required this.color,
  });

  final String label;
  final double value;
  final double goal;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasGoal = goal > 0;
    final ratio = hasGoal ? value / goal : 0.0;
    final percent = (ratio * 100).round();
    final progress = ratio.clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: tokens.inkMuted),
              ),
            ),
            if (hasGoal) ...[
              const SizedBox(width: 4),
              Text(
                '$percent%',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 10,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 3),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: NutritionMath.formatNumber(value),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              TextSpan(
                text: hasGoal ? '/${NutritionMath.formatNumber(goal)}g' : 'g',
                style: TextStyle(fontSize: 11, color: tokens.inkMuted),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFeatures: AppTheme.tabularNums),
        ),
        if (hasGoal) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 3,
              child: Stack(
                children: [
                  Container(color: tokens.hairline),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: progress),
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    builder: (context, animated, _) => FractionallySizedBox(
                      widthFactor: animated,
                      child: Container(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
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
    required this.openSwipeKey,
    required this.onTapEntry,
    required this.onDeleteEntry,
    required this.onLongPressEntry,
    required this.onClearMeal,
    required this.onLongPressHeader,
    required this.onQuickLog,
  });

  final String date;
  final MealGroup group;
  final ValueNotifier<String?> openSwipeKey;
  final void Function(MealEntry entry) onTapEntry;
  final void Function(MealEntry entry) onDeleteEntry;
  final void Function(MealEntry entry, MealGroup group, Rect anchorRect)
  onLongPressEntry;
  final void Function(MealType mealType) onClearMeal;
  final void Function(MealGroup group, Rect anchorRect) onLongPressHeader;
  final void Function(MealType mealType) onQuickLog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final hasPending = state.pendingPhotos.any(
      (p) => p.slot.date == date && p.slot.mealType == group.mealType,
    );
    final entries = group.entries;
    final hasEntries = entries.isNotEmpty;
    final isFuture = BizDate.isFuture(date, referenceToday: state.today);
    final canClearHeader =
        !isFuture &&
        !state.mealClearBusy &&
        !state.photoClearing &&
        (hasEntries || group.photos.isNotEmpty);
    final totalCarbs = entries.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalProtein = entries.fold<double>(0, (sum, e) => sum + e.protein);
    final totalFat = entries.fold<double>(0, (sum, e) => sum + e.fat);

    return AiryCard(
      padding: EdgeInsets.fromLTRB(16, 14, 16, hasEntries ? 6 : 14),
      gradient: tokens.mealPouchGradient(group.mealType.apiValue),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwipeableMealActionTile(
            key: ValueKey('meal-header-$date-${group.mealType.apiValue}'),
            swipeKey: 'header:$date:${group.mealType.apiValue}',
            openSwipeKey: openSwipeKey,
            actionLabel: '清空${group.label}',
            actionSemanticLabel: '清空${group.label}',
            actionWidth: 96,
            enabled: canClearHeader,
            onTriggerAction: () => onClearMeal(group.mealType),
            onLongPress: canClearHeader
                ? (rect) => onLongPressHeader(group, rect)
                : null,
            child: Row(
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
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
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
                                    horizontal: 7,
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
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _MealQuickLogPill(
                                  mealType: group.mealType,
                                  disabled:
                                      isFuture ||
                                      state.mealClearBusy ||
                                      state.photoClearing,
                                  onTap: () => onQuickLog(group.mealType),
                                ),
                                MealPhotoCapturePill(date: date, group: group),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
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
              ],
            ),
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
              SwipeableMealActionTile(
                key: ValueKey('meal-row-${entry.id}'),
                swipeKey: 'entry:${entry.id}',
                openSwipeKey: openSwipeKey,
                actionLabel: '删除',
                fullSwipeLabel: '松手即删',
                actionSemanticLabel: '删除 ${entry.name}',
                enabled: !state.mealClearBusy && !state.photoClearing,
                onTap: () => onTapEntry(entry),
                onTriggerAction: () => onDeleteEntry(entry),
                onLongPress: (rect) => onLongPressEntry(entry, group, rect),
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

/// Soft pastel pill shown above the 7-day strip whenever [date] falls before
/// the 7-day window so the user always sees which historical day is active.
class _HistoricalDateNoticePill extends StatelessWidget {
  const _HistoricalDateNoticePill({
    required this.date,
    required this.onTap,
  });

  final String date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      key: const ValueKey('journal-history-date-banner'),
      color: tokens.honeySoft,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 13.5,
                color: tokens.inkSecondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '正在查看 ${BizDate.displayFullDate(date)} · 切换日期',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: tokens.inkSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact frosted pill matching [MealPhotoCapturePill] for direct text/library
/// logging into a meal pouch without opening the camera first.
class _MealQuickLogPill extends StatelessWidget {
  const _MealQuickLogPill({
    required this.mealType,
    required this.disabled,
    required this.onTap,
  });

  final MealType mealType;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return TextButton(
      key: ValueKey('meal-quick-log-${mealType.apiValue}'),
      onPressed: disabled ? null : onTap,
      style: TextButton.styleFrom(
        backgroundColor: disabled
            ? tokens.pill
            : tokens.card.withValues(alpha: 0.92),
        foregroundColor: tokens.inkPrimary,
        disabledForegroundColor: tokens.inkMuted,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
      child: const Text('+ 记餐'),
    );
  }
}

/// Ultra-light single-row pastel shortcut chips for meal slots not yet logged
/// on the selected business date.
class _MissingMealsQuickStrip extends StatelessWidget {
  const _MissingMealsQuickStrip({
    required this.missingMeals,
    required this.onTapMeal,
  });

  final List<MealType> missingMeals;
  final ValueChanged<MealType> onTapMeal;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SingleChildScrollView(
      key: const ValueKey('journal-missing-meals-strip'),
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < missingMeals.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            BodyTraceSoftChip(
              key: ValueKey('journal-quick-add-${missingMeals[i].apiValue}'),
              label: '+ ${missingMeals[i].label}',
              backgroundColor: tokens.mealSoft(missingMeals[i].apiValue),
              foregroundColor: tokens.inkPrimary,
              fontSize: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              onTap: () => onTapMeal(missingMeals[i]),
            ),
          ],
        ],
      ),
    );
  }
}
