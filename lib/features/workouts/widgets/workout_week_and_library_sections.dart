import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/domain/workout_helper.dart';
import '../../../core/models/workout_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../workout_exercise_editor_sheet.dart';
import '../workout_widgets.dart';
import 'workout_shared_cells.dart';

/// 力量训练「周复盘」视图组件。
///
/// 提供上下周切换、7 日打卡圆点矩阵、训练天数/动作打卡/总组数/周总容量环比卡片及按日分组流水。
class WorkoutWeekSection extends StatelessWidget {
  const WorkoutWeekSection({
    super.key,
    required this.selectedDate,
    required this.dashboard,
    required this.busy,
    required this.controller,
    required this.onShiftWeek,
    required this.onSelectDate,
    required this.onOpenDetail,
  });

  final String selectedDate;
  final WorkoutDashboard dashboard;
  final bool busy;
  final BodyTraceController controller;
  final ValueChanged<String> onShiftWeek;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final w = dashboard.weekReview;
    final c = w.current;
    final p = w.previous;
    final marked = w.entries.map((e) => e.date).toSet();
    final isCurrentWeek =
        w.weekStart.compareTo(getWeekRange(dashboard.today).start) >= 0;

    int signOf(num delta) => delta > 0 ? 1 : (delta < 0 ? -1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _WeekArrowButton(
              tooltip: '上一周',
              icon: Icons.chevron_left_rounded,
              onPressed: () {
                HapticFeedback.selectionClick();
                onShiftWeek(BizDate.shift(w.weekStart, -7));
              },
            ),
            Expanded(
              child: Text(
                formatWeekRangeCn(w.weekStart, w.weekEnd),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ),
            _WeekArrowButton(
              tooltip: '下一周',
              icon: Icons.chevron_right_rounded,
              onPressed: isCurrentWeek
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onShiftWeek(BizDate.shift(w.weekStart, 7));
                    },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              WorkoutDateCell(
                cellDate: BizDate.shift(w.weekStart, i),
                selectedDate: selectedDate,
                today: dashboard.today,
                trained: marked.contains(BizDate.shift(w.weekStart, i)),
                onSelectDate: onSelectDate,
                expand: true,
              ),
          ],
        ),
        const SizedBox(height: 14),
        AiryCard(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: Column(
            children: [
              WorkoutStats([
                WorkoutStatItem(
                  label: '训练天数',
                  value: '${c.trainingDays}',
                  change:
                      '较上周 ${formatSignedInt(c.trainingDays - p.trainingDays, '天')}',
                  changeSign: signOf(c.trainingDays - p.trainingDays),
                ),
                WorkoutStatItem(
                  label: '动作打卡',
                  value: '${c.exerciseCheckins}',
                  change:
                      '较上周 ${formatSignedInt(c.exerciseCheckins - p.exerciseCheckins, '次')}',
                  changeSign: signOf(c.exerciseCheckins - p.exerciseCheckins),
                ),
              ], valueFontSize: 22),
              const SizedBox(height: 16),
              WorkoutStats([
                WorkoutStatItem(
                  label: '总组数',
                  value: '${c.totalSets}',
                  change:
                      '较上周 ${formatSignedInt(c.totalSets - p.totalSets, '组')}',
                  changeSign: signOf(c.totalSets - p.totalSets),
                ),
                WorkoutStatItem(
                  label: '周总容量 kg',
                  value: formatKg(c.totalVolumeKg),
                  change: formatSignedKg(c.totalVolumeKg - p.totalVolumeKg),
                  changeSign: signOf(c.totalVolumeKg - p.totalVolumeKg),
                ),
              ], valueFontSize: 22),
              if (c.prCount > 0) ...[
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 12),
                WorkoutMicroTag(
                  label: '✦ 本周新高 × ${c.prCount}',
                  tone: WorkoutTagTone.honey,
                ),
              ],
            ],
          ),
        ),
        if (w.entries.isEmpty) ...[
          const SizedBox(height: 12),
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            child: Column(
              children: [
                Text(
                  '本周暂无训练记录',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '点上方任意已过去的日期，即可进入该日补录逐组训练。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                ),
              ],
            ),
          ),
        ],
        for (final (i, entry) in w.entries.indexed) ...[
          if (i == 0 || entry.date != w.entries[i - 1].date)
            WorkoutSectionHeader(title: BizDate.displayHeader(entry.date)),
          WorkoutLogEntryListTile(
            entry: entry,
            busy: busy,
            controller: controller,
            onOpenDetail: onOpenDetail,
          ),
        ],
      ],
    );
  }
}

/// 力量训练「动作库」管理视图组件。
///
/// 支持常练动作上下移动排序、编辑、归档与已归档动作恢复，底部提供常用模板一键创建。
class WorkoutLibrarySection extends StatelessWidget {
  const WorkoutLibrarySection({
    super.key,
    required this.allExercises,
    required this.optimisticOrder,
    required this.sortMode,
    required this.busy,
    required this.onToggleSortMode,
    required this.onExitSortMode,
    required this.onOpenDetail,
    required this.onSetArchived,
    required this.onMoveExercise,
  });

  final List<WorkoutExercise> allExercises;
  final List<WorkoutExercise>? optimisticOrder;
  final bool sortMode;
  final bool busy;
  final VoidCallback onToggleSortMode;
  final VoidCallback onExitSortMode;
  final ValueChanged<String> onOpenDetail;
  final void Function(String exerciseId, bool archived) onSetArchived;
  final void Function(List<WorkoutExercise> active, int index, int offset)
  onMoveExercise;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final active =
        optimisticOrder ??
        allExercises.where((e) => e.status == 'active').toList();
    final archived = allExercises.where((e) => e.status == 'archived').toList();
    final existingNames = {for (final e in allExercises) e.name};
    final effectiveSortMode = sortMode && active.length > 1;
    // 当启用中动作减少至 1 项及以下时，首帧后自动退出排序态
    if (sortMode && active.length <= 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onExitSortMode());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AiryCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '常练动作',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${active.length} 项',
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                  const Spacer(),
                  if (active.length > 1)
                    BodyTraceSoftChip(
                      label: effectiveSortMode ? '完成排序' : '调整顺序',
                      selected: effectiveSortMode,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      fontSize: 11.5,
                      onTap: busy ? null : onToggleSortMode,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (active.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      '还没有常练动作，点下方常用模板快速创建。',
                      style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                    ),
                  ),
                )
              else
                for (final (i, e) in active.indexed) ...[
                  if (i > 0) const Divider(),
                  WorkoutLibraryExerciseRow(
                    key: ValueKey('workout-lib-${e.id}'),
                    exercise: e,
                    archived: false,
                    sortMode: effectiveSortMode,
                    busy: busy,
                    canMoveUp: i > 0,
                    canMoveDown: i < active.length - 1,
                    onTapDetail: () => onOpenDetail(e.id),
                    onEdit: () =>
                        showWorkoutExerciseEditor(context, exercise: e),
                    onToggleArchive: () => onSetArchived(e.id, true),
                    onMoveUp: () => onMoveExercise(active, i, -1),
                    onMoveDown: () => onMoveExercise(active, i, 1),
                  ),
                ],
            ],
          ),
        ),
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 12),
          AiryCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '已归档',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${archived.length} 项',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final (i, e) in archived.indexed) ...[
                  if (i > 0) const Divider(),
                  WorkoutLibraryExerciseRow(
                    key: ValueKey('workout-lib-${e.id}'),
                    exercise: e,
                    archived: true,
                    sortMode: false,
                    busy: busy,
                    canMoveUp: false,
                    canMoveDown: false,
                    onTapDetail: () => onOpenDetail(e.id),
                    onEdit: () =>
                        showWorkoutExerciseEditor(context, exercise: e),
                    onToggleArchive: () => onSetArchived(e.id, false),
                  ),
                ],
              ],
            ),
          ),
        ],
        const WorkoutSectionHeader(title: '常用健身房模板', meta: '轻点快速添加'),
        WorkoutTemplateChips(
          busy: busy,
          existingNames: existingNames,
          surfaceCard: true,
        ),
      ],
    );
  }
}

/// 动作库中的单行动作条目（常练态与已归档态复用，支持排序箭头或编辑/归档胶囊）。
class WorkoutLibraryExerciseRow extends StatelessWidget {
  const WorkoutLibraryExerciseRow({
    super.key,
    required this.exercise,
    required this.archived,
    required this.sortMode,
    required this.busy,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onTapDetail,
    required this.onEdit,
    required this.onToggleArchive,
    this.onMoveUp,
    this.onMoveDown,
  });

  final WorkoutExercise exercise;
  final bool archived;
  final bool sortMode;
  final bool busy;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onTapDetail;
  final VoidCallback onEdit;
  final VoidCallback onToggleArchive;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: onTapDetail,
              behavior: HitTestBehavior.opaque,
              child: Opacity(
                opacity: archived ? 0.68 : 1.0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exercise.name,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    if (exercise.note != null && exercise.note!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        exercise.note!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (sortMode && !archived) ...[
            _OrderIconButton(
              tooltip: '上移动作',
              icon: Icons.arrow_upward_rounded,
              onPressed: busy || !canMoveUp ? null : onMoveUp,
            ),
            const SizedBox(width: 6),
            _OrderIconButton(
              tooltip: '下移动作',
              icon: Icons.arrow_downward_rounded,
              onPressed: busy || !canMoveDown ? null : onMoveDown,
            ),
          ] else ...[
            BodyTraceSoftChip(
              label: '编辑',
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
              fontSize: 12,
              onTap: busy ? null : onEdit,
            ),
            const SizedBox(width: 6),
            BodyTraceSoftChip(
              label: archived ? '恢复' : '归档',
              backgroundColor: archived ? tokens.sageSoft : tokens.canvas,
              foregroundColor: archived ? tokens.sage : tokens.inkMuted,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
              fontSize: 12,
              onTap: busy ? null : onToggleArchive,
            ),
          ],
        ],
      ),
    );
  }
}

/// 动作库排序模式下的圆形上移/下移图标按钮。
class _OrderIconButton extends StatelessWidget {
  const _OrderIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: onPressed == null ? tokens.canvas : tokens.pill,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(
              icon,
              size: 16,
              color: onPressed == null ? tokens.pillMuted : tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// 周复盘顶部的上一周/下一周圆形箭头按钮。
class _WeekArrowButton extends StatelessWidget {
  const _WeekArrowButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: onPressed == null
            ? tokens.card.withValues(alpha: 0.45)
            : tokens.card.withValues(alpha: 0.9),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 22,
              color: onPressed == null ? tokens.pillMuted : tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
