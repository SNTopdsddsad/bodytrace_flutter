import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/domain/workout_helper.dart';
import '../../../core/models/workout_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../workout_exercise_editor_sheet.dart';
import '../workout_set_editor_sheet.dart';
import '../workout_widgets.dart';

/// 力量训练近 14 日横条与周复盘 7 日条共用的单日胶囊按钮。
///
/// 未来日期按规范置灰禁用不可点击；已训练日期在数字下方展示圆点指示。
class WorkoutDateCell extends StatelessWidget {
  const WorkoutDateCell({
    super.key,
    required this.cellDate,
    required this.selectedDate,
    required this.today,
    required this.trained,
    required this.onSelectDate,
    this.expand = false,
  });

  final String cellDate;
  final String selectedDate;
  final String today;
  final bool trained;
  final ValueChanged<String> onSelectDate;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final selected = cellDate == selectedDate;
    final future = BizDate.isFuture(cellDate, referenceToday: today);
    final isToday = cellDate == today;

    final cell = Semantics(
      key: ValueKey('workout-date-$cellDate'),
      button: true,
      enabled: !future,
      label: '$cellDate${trained ? ' 已训练' : ''}',
      selected: selected,
      child: Opacity(
        opacity: future ? 0.34 : 1.0,
        child: Material(
          color: selected ? tokens.charcoal : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: future ? null : () => onSelectDate(cellDate),
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: expand ? null : 45,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isToday ? '今' : '周${BizDate.shortWeekday(cellDate)}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: isToday ? FontWeight.w600 : FontWeight.w400,
                        color: selected
                            ? tokens.inkOnDark.withValues(alpha: 0.72)
                            : tokens.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      cellDate.substring(8),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: selected ? tokens.inkOnDark : tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 4.5,
                      width: 4.5,
                      child: trained
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                color: selected
                                    ? tokens.honeyOnCharcoal
                                    : tokens.sage,
                                shape: BoxShape.circle,
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return expand ? Expanded(child: cell) : cell;
  }
}

/// 常用健身房动作预设模板胶囊组（已存在于动作库的名称显示勾选灰态）。
class WorkoutTemplateChips extends StatelessWidget {
  const WorkoutTemplateChips({
    super.key,
    required this.busy,
    this.existingNames = const {},
    this.surfaceCard = false,
  });

  final bool busy;
  final Set<String> existingNames;
  final bool surfaceCard;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final preset in workoutExerciseTemplates)
          Builder(
            builder: (ctx) {
              final added = existingNames.contains(preset.$1);
              return BodyTraceSoftChip(
                label: added ? '✓ ${preset.$1}' : '+ ${preset.$1}',
                backgroundColor: added
                    ? tokens.card.withValues(alpha: 0.56)
                    : surfaceCard
                    ? tokens.card
                    : tokens.pill,
                foregroundColor: added ? tokens.inkMuted : tokens.inkPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11.5,
                  vertical: 7,
                ),
                fontSize: 12,
                onTap: busy || added
                    ? null
                    : () => showWorkoutExerciseEditor(ctx, template: preset),
              );
            },
          ),
      ],
    );
  }
}

/// 今日已练与周复盘共用的单条训练记录卡片封装（绑定详情跳转、快捷加组、编辑与撤销删除）。
class WorkoutLogEntryListTile extends StatelessWidget {
  const WorkoutLogEntryListTile({
    super.key,
    required this.entry,
    required this.busy,
    required this.controller,
    required this.onOpenDetail,
    this.hint,
  });

  final WorkoutLogEntry entry;
  final bool busy;
  final BodyTraceController controller;
  final ValueChanged<String> onOpenDetail;
  final WorkoutPreviousHint? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WorkoutEntryCard(
        entry,
        detail: entry.exerciseId == null
            ? null
            : () => onOpenDetail(entry.exerciseId!),
        quickAddSet: busy || entry.sets.length >= 30
            ? null
            : () => showWorkoutSetEditor(
                context,
                date: entry.date,
                entry: entry,
                hint: hint,
                appendNewSet: true,
              ),
        edit: busy
            ? null
            : () => showWorkoutSetEditor(
                context,
                date: entry.date,
                entry: entry,
                hint: hint,
              ),
        remove: busy ? null : () => undoWorkout(context, controller, entry),
      ),
    );
  }
}

/// 待打卡常练动作行：左侧展示动作名、备注微标与上次组数参考，右侧提供炭黑打卡/核对胶囊。
class WorkoutPendingExerciseRow extends StatelessWidget {
  const WorkoutPendingExerciseRow({
    super.key,
    required this.exercise,
    required this.hint,
    required this.pendingDraft,
    required this.busy,
    required this.onTapDetail,
    required this.onCheckIn,
  });

  final WorkoutExercise exercise;
  final WorkoutPreviousHint? hint;
  final bool pendingDraft;
  final bool busy;
  final VoidCallback onTapDetail;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final subLine = hint == null
        ? '尚无历史记录 · 首次将设为基准'
        : '上次 ${BizDate.displayMonthDay(hint!.date)} · ${formatSetsCompact(hint!.sets)}';

    final noteText = exercise.note?.trim() ?? '';
    final shortNote = noteText.isNotEmpty && noteText.length <= 14;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: onTapDetail,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        exercise.name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      if (shortNote)
                        WorkoutMicroTag(label: noteText, maxWidth: 140),
                    ],
                  ),
                  if (noteText.isNotEmpty && !shortNote) ...[
                    const SizedBox(height: 2),
                    Text(
                      noteText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    subLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          BodyTraceSoftChip(
            label: pendingDraft ? '核对' : '打卡',
            selected: true,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7.5),
            fontSize: 12.5,
            onTap: busy ? null : onCheckIn,
          ),
        ],
      ),
    );
  }
}
