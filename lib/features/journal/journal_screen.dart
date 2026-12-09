import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/meal_reuse_helper.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../capture/quick_capture_screen.dart';
import '../trends/diet_trends_screen.dart';
import '../workouts/workout_entry_cards.dart';
import 'meal_action_widgets.dart';
import 'meal_detail_screen.dart';
import 'widgets/journal_date_header.dart';
import 'widgets/journal_intake_card.dart';
import 'widgets/journal_meal_actions.dart';
import 'widgets/journal_meal_stream.dart';
import 'widgets/journal_quick_strips.dart';
import 'widgets/meal_pouch_card.dart';

export 'widgets/journal_date_header.dart';
export 'widgets/journal_intake_card.dart';
export 'widgets/journal_meal_actions.dart';
export 'widgets/journal_meal_stream.dart';
export 'widgets/journal_quick_strips.dart';
export 'widgets/meal_pouch_card.dart';

/// Screen 01 · 今日口袋（`wash-green` 氛围页）。
///
/// 负责编排顶部日期切换条、空气感热量与三大宏量进度卡、写实美食贴纸餐次流、
/// 底部补剂/体重迷你双卡、力量训练摘要条以及延迟删除撤销浮条。
class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({
    super.key,
    required this.onOpenSupplements,
    required this.onOpenBody,
    required this.onOpenCapture,
  });

  /// 仅在 Debug / 测试断言下递增的主屏 `build` 计数器（Release 零开销），
  /// 用于自动化验证 4-Tab `.select(...)` 跨页面重建隔离。
  static int debugBuildCount = 0;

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

  /// 弹出轻盈浮动提示气泡。
  void _showFloatingFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    showBodyTraceToast(context, message, isError: isError);
  }

  /// 将食物条目放入延迟删除撤销窗口，并收起当前打开的左滑抽屉。
  void _deleteEntry(MealEntry entry) {
    _openSwipeKey.value = null;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    ref.read(bodyTraceControllerProvider.notifier).stageDeleteMealEntry(entry);
  }

  /// 打开克数编辑面板并按该记录已有营养快照等比缩放提交。
  Future<void> _editEntryGrams(MealEntry entry) => editJournalMealEntryGrams(
    context: context,
    ref: ref,
    entry: entry,
    isMounted: () => mounted,
    onFeedback: _showFloatingFeedback,
  );

  /// 长按食物条目弹出「改克数 / 删除 / 清空本餐」快捷胶囊菜单。
  Future<void> _openEntryContextMenu(
    MealEntry entry,
    MealGroup group,
    Rect anchorRect,
  ) => openJournalEntryContextMenu(
    context: context,
    ref: ref,
    entry: entry,
    group: group,
    anchorRect: anchorRect,
    isMounted: () => mounted,
    onEditGrams: _editEntryGrams,
    onDeleteEntry: _deleteEntry,
    onClearMeal: _requestClearMeal,
  );

  /// 长按餐次头部弹出「清空本餐」快捷胶囊菜单。
  Future<void> _openHeaderContextMenu(MealGroup group, Rect anchorRect) =>
      openJournalHeaderContextMenu(
        context: context,
        group: group,
        anchorRect: anchorRect,
        isMounted: () => mounted,
        onClearMeal: _requestClearMeal,
      );

  /// 预校验餐次版本、弹出二次确认并执行整餐清空。
  Future<void> _requestClearMeal(MealType mealType) async {
    if (_preparingClear) return;
    _openSwipeKey.value = null;
    await executeJournalClearMeal(
      context: context,
      ref: ref,
      mealType: mealType,
      isMounted: () => mounted,
      setPreparing: (busy) => _preparingClear = busy,
      onFeedback: _showFloatingFeedback,
    );
  }

  /// 跳转饮食趋势页前先落盘挂起的延迟删除记录，保证趋势口径一致。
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

  /// 直达指定餐次的「输入」极速补记页。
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

  /// 打开历史业务日期选择器（防重入，且遵循 `BizDate` 禁止选择未来日期）。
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
      final currentSelected =
          ref.read(bodyTraceControllerProvider).selectedDate;
      if (picked == currentSelected) return;
      await ref.read(bodyTraceControllerProvider.notifier).selectDate(picked);
    } finally {
      _pickingDate = false;
    }
  }

  /// 构建单个餐次贴纸口袋卡片并绑定统一的导航、删除、长按与清空回调。
  Widget _buildMealPouchCard(String date, MealGroup group) {
    return MealPouchCard(
      date: date,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    assert(() {
      JournalScreen.debugBuildCount++;
      return true;
    }());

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
    // 精细化 `.select` 订阅：仅提取本页渲染所需的标量原始值与稳定不可变对象引用。
    // 切勿在 `.select` 内新建 List / Map / Set 字面量，否则每次比较均不等价会导致隔离失效。
    // 底部双迷你卡仅提取补剂打卡数（completed/planned）与最新体重标量字符串（latestWeightValue），
    // 确保在「身体」页切换 7/30/90 天窗口、记录血压/体脂、编辑食物库、AI 估算或记录训练时本页 0 次重建。
    final (
      today,
      selectedDate,
      summary,
      goals,
      pendingPhotos,
      recentMeals,
      recentMealsDate,
      recentMealsError,
      suppCompleted,
      suppPlanned,
      latestWeightValue,
      pendingDelete,
      isDemo,
      busy,
      errorMessage,
      isOfflineCached,
      hasUncertainMealCopy,
    ) = ref.watch(
      bodyTraceControllerProvider.select((s) {
        final suppDay = s.supplements?.recentDays
            .where((d) => d.date == s.selectedDate)
            .firstOrNull;
        return (
          s.today,
          s.selectedDate,
          s.summary?.date == s.selectedDate ? s.summary : null,
          s.goals,
          s.pendingPhotos,
          s.recentMeals,
          s.recentMealsDate,
          s.recentMealsError,
          suppDay?.completed,
          suppDay?.planned,
          s.measurements?.latestWeight?.value,
          s.pendingMealDeletion,
          s.isDemo,
          s.busy,
          s.errorMessage,
          s.isOfflineCached,
          s.uncertainMealCopy != null,
        );
      }),
    );

    bool hasPendingPhotosFor(MealType type) => pendingPhotos.any(
      (p) => p.slot.date == selectedDate && p.slot.mealType == type,
    );

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final undoBottomOffset =
        (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;
    final groups = [
      ...?summary?.byMeal,
      for (final type in MealType.values)
        if (hasPendingPhotosFor(type) &&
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
      if (summary != null && recentMealsDate == selectedDate)
        for (final group in summary.byMeal)
          if (group.entries.isEmpty)
            group.mealType: ?findLatestSameMeal(
              recentMeals,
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

    // 7 日无框切换条：过去 5 天 + 今天 + 未来 1 天（按设计规范置灰禁用）。
    final weekDates = [
      for (var delta = -5; delta <= 1; delta++) BizDate.shift(today, delta),
    ];
    final isBeforeWeekStrip = selectedDate.compareTo(weekDates.first) < 0;
    final recordedMealTypes = <MealType>{
      for (final group in groups)
        if (group.entries.isNotEmpty ||
            group.photos.isNotEmpty ||
            hasPendingPhotosFor(group.mealType))
          group.mealType,
    };
    final missingMeals = [
      for (final type in MealType.values)
        if (!recordedMealTypes.contains(type)) type,
    ];
    final olderPendingDates = pendingPhotos
        .map((item) => item.slot.date)
        .where(
          (date) => date.compareTo(weekDates.first) < 0 && date != selectedDate,
        )
        .toSet();
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);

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
            onRefresh: ctrl.refreshAll,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
              children: [
                JournalDateHeader(
                  selectedDate: selectedDate,
                  today: today,
                  isDemo: isDemo,
                  weekDates: weekDates,
                  isBeforeWeekStrip: isBeforeWeekStrip,
                  olderPendingDates: olderPendingDates,
                  onPickDate: () => _pickDate(selectedDate, today),
                  onOpenTrends: _openTrends,
                  onSelectDate: ctrl.selectDate,
                ),
                const SizedBox(height: 16),
                JournalStatusNotices(
                  selectedDate: selectedDate,
                  isToday: isToday,
                  hasSummary: summary != null,
                  busy: busy,
                  isOfflineCached: isOfflineCached,
                  hasUncertainMealCopy: hasUncertainMealCopy,
                  errorMessage: errorMessage,
                  onRetryRefresh: ctrl.refreshAll,
                ),
                if (summary == null)
                  for (final group in groups) ...[
                    _buildMealPouchCard(selectedDate, group),
                    const SizedBox(height: 12),
                  ],
                if (summary != null) ...[
                  IntakeProgressCard(
                    summary: summary,
                    fallbackGoals: goals,
                    isToday: isToday,
                  ),
                  const SizedBox(height: 18),
                  JournalMealStreamSection(
                    selectedDate: selectedDate,
                    today: today,
                    isToday: isToday,
                    groups: groups,
                    recordedMealTypes: recordedMealTypes,
                    missingMeals: missingMeals,
                    shortcuts: shortcuts,
                    recentMealsError: recentMealsError,
                    onRetryRecentMeals: ctrl.loadRecentMeals,
                    onOpenHistory: openHistory,
                    onOpenCapture: widget.onOpenCapture,
                    onQuickLogMeal: _openMealInput,
                    buildMealPouchCard: _buildMealPouchCard,
                  ),
                ],
                const SizedBox(height: 6),
                JournalMiniSummaryRow(
                  suppCompleted: suppCompleted,
                  suppPlanned: suppPlanned,
                  latestWeightValue: latestWeightValue,
                  onOpenSupplements: widget.onOpenSupplements,
                  onOpenBody: widget.onOpenBody,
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
                duration: ctrl.mealDeleteUndoWindow,
                onUndo: ctrl.undoPendingMealDeletion,
                onDismiss: ctrl.flushPendingMealDeletion,
              ),
            ),
          ),
      ],
    );
  }
}
