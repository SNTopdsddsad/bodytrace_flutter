import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../meal_action_widgets.dart';

/// 单条食物长按胶囊菜单操作枚举。
enum JournalEntryQuickAction { editGrams, deleteEntry, clearMeal }

/// 餐次头部长按胶囊菜单操作枚举。
enum JournalMealHeaderQuickAction { clearMeal }

/// 打开单条食物克数编辑弹窗，并按该记录已有营养快照等比缩放更新。
Future<void> editJournalMealEntryGrams({
  required BuildContext context,
  required WidgetRef ref,
  required MealEntry entry,
  required bool Function() isMounted,
  required void Function(String message, {bool isError}) onFeedback,
}) async {
  final next = await showMealGramsEditorSheet(context, entry);
  if (next == null || !isMounted()) return;
  try {
    await ref
        .read(bodyTraceControllerProvider.notifier)
        .updateMealGrams(entry: entry, nextGrams: next);
    if (!isMounted()) return;
    HapticFeedback.lightImpact();
    onFeedback('已更新「${entry.name}」为 ${NutritionMath.formatNumber(next)}g');
  } catch (error) {
    if (!isMounted()) return;
    onFeedback(
      formatUserError(error, fallback: '更新份量失败，请稍后重试。'),
      isError: true,
    );
  }
}

/// 长按单条食物弹出胶囊快捷菜单（改克数 / 删除 / 清空本餐）。
Future<void> openJournalEntryContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required MealEntry entry,
  required MealGroup group,
  required Rect anchorRect,
  required bool Function() isMounted,
  required Future<void> Function(MealEntry entry) onEditGrams,
  required void Function(MealEntry entry) onDeleteEntry,
  required Future<void> Function(MealType mealType) onClearMeal,
}) async {
  final state = ref.read(bodyTraceControllerProvider);
  final canClear =
      !BizDate.isFuture(state.selectedDate, referenceToday: state.today) &&
      !state.mealClearBusy &&
      (group.entries.isNotEmpty || group.photos.isNotEmpty);
  final choice = await showMealContextPillMenu<JournalEntryQuickAction>(
    context: context,
    anchorRect: anchorRect,
    actions: [
      const MealContextAction(
        value: JournalEntryQuickAction.editGrams,
        label: '改克数',
        icon: Icons.tune_rounded,
      ),
      const MealContextAction(
        value: JournalEntryQuickAction.deleteEntry,
        label: '删除',
        icon: Icons.delete_outline_rounded,
        destructive: true,
      ),
      if (canClear)
        MealContextAction(
          value: JournalEntryQuickAction.clearMeal,
          label: '清空${group.label}',
          icon: Icons.layers_clear_outlined,
          destructive: true,
        ),
    ],
  );
  if (!isMounted() || choice == null) return;
  switch (choice) {
    case JournalEntryQuickAction.editGrams:
      await onEditGrams(entry);
    case JournalEntryQuickAction.deleteEntry:
      onDeleteEntry(entry);
    case JournalEntryQuickAction.clearMeal:
      await onClearMeal(group.mealType);
  }
}

/// 长按餐次头部弹出「清空本餐」快捷胶囊菜单。
Future<void> openJournalHeaderContextMenu({
  required BuildContext context,
  required MealGroup group,
  required Rect anchorRect,
  required bool Function() isMounted,
  required Future<void> Function(MealType mealType) onClearMeal,
}) async {
  final choice = await showMealContextPillMenu<JournalMealHeaderQuickAction>(
    context: context,
    anchorRect: anchorRect,
    actions: [
      MealContextAction(
        value: JournalMealHeaderQuickAction.clearMeal,
        label: '清空${group.label}',
        icon: Icons.layers_clear_outlined,
        destructive: true,
      ),
    ],
  );
  if (!isMounted() || choice == null) return;
  await onClearMeal(group.mealType);
}

/// 预校验餐次版本、弹出二次确认对话框并执行整餐清空（携带 `version` 防并发冲突）。
Future<void> executeJournalClearMeal({
  required BuildContext context,
  required WidgetRef ref,
  required MealType mealType,
  required bool Function() isMounted,
  required void Function(bool busy) setPreparing,
  required void Function(String message, {bool isError}) onFeedback,
}) async {
  setPreparing(true);
  final controller = ref.read(bodyTraceControllerProvider.notifier);
  final MealGroup? group;
  try {
    group = await controller.prepareMealForClear(mealType);
  } catch (error) {
    if (!isMounted()) return;
    onFeedback(
      formatUserError(error, fallback: '无法读取餐次信息，请稍后重试。'),
      isError: true,
    );
    return;
  } finally {
    setPreparing(false);
  }
  if (!context.mounted || group == null) return;
  if (group.entries.isEmpty && group.photos.isEmpty) {
    onFeedback('${group.label}已经是空的');
    return;
  }
  final version = group.version;
  if (version == null || version.isEmpty) {
    onFeedback('餐次版本未就绪，请下拉刷新后重试。', isError: true);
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
  if (!confirmed || !context.mounted || !isMounted()) return;
  // 若用户在弹窗期间切换了选中日期，则放弃本次清空以免误删新日期数据。
  if (ref.read(bodyTraceControllerProvider).selectedDate != targetDate) {
    return;
  }

  try {
    final cleared = await controller.clearMeal(
      date: targetDate,
      mealType: mealType,
      version: version,
    );
    if (!isMounted()) return;
    HapticFeedback.mediumImpact();
    final msg = switch ((cleared.mealEntries > 0, cleared.mealPhotos > 0)) {
      (true, true) =>
        '已清空${group.label}（${cleared.mealEntries} 条食物、${cleared.mealPhotos} 张餐照）',
      (true, false) => '已清空${group.label}（${cleared.mealEntries} 条食物）',
      (false, true) => '已清空${group.label}（${cleared.mealPhotos} 张餐照）',
      (false, false) => '${group.label}原本就是空的',
    };
    onFeedback(msg);
  } on MealClearConflictException catch (conflict) {
    if (!isMounted()) return;
    onFeedback(conflict.message, isError: true);
  } catch (error) {
    if (!isMounted()) return;
    onFeedback(
      formatUserError(error, fallback: '清空失败，请稍后重试。'),
      isError: true,
    );
  }
}
