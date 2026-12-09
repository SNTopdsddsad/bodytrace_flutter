import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/domain/workout_helper.dart';
import '../../../core/models/workout_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../../../core/widgets/sticker_hero.dart';
import '../workout_exercise_editor_sheet.dart';
import '../workout_set_editor_sheet.dart';
import '../workout_widgets.dart';
import 'workout_shared_cells.dart';

/// 力量训练「今日打卡」主视图组件。
///
/// 包含近 14 日横向滑条、写实哑铃贴纸 + 3 列空气感指标头、当日已练列表、
/// 分化部位筛选胶囊（推/拉/腿/核心/自重）以及待打卡动作列表。
class WorkoutDaySection extends ConsumerWidget {
  const WorkoutDaySection({
    super.key,
    required this.date,
    required this.dashboard,
    required this.busy,
    required this.splitFilter,
    required this.onSelectDate,
    required this.onSplitFilterChanged,
    required this.onOpenExercisesTab,
    required this.onOpenDetail,
  });

  final String date;
  final WorkoutDashboard dashboard;
  final bool busy;
  final WorkoutSplitFilter splitFilter;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<WorkoutSplitFilter> onSplitFilterChanged;
  final VoidCallback onOpenExercisesTab;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    // 订阅本地训练草稿修订号与会话代数，确保放弃待核对草稿后「核对」徽标立即刷新
    ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (s.workoutDraftRevision, s.sessionEpoch),
      ),
    );
    final splitOverrides = ref.watch(workoutSplitOverridesProvider);
    final done = {for (final e in dashboard.dayLogs) e.exerciseId};
    final activeExercises = dashboard.exercises
        .where((e) => e.status == 'active')
        .toList();
    final pending = activeExercises
        .where(
          (e) =>
              !done.contains(e.id) ||
              ctrl.pendingWorkoutDraft(e.id, date) != null,
        )
        .toList();
    final filteredPending = pending
        .where(
          (e) => matchesWorkoutSplit(
            e,
            splitFilter,
            customSplit: splitOverrides[e.id],
          ),
        )
        .toList();
    final stats = summarizeWorkoutWeek(date, dashboard.dayLogs);
    final dayTotalReps = dashboard.dayLogs.fold<int>(
      0,
      (n, e) => n + e.totalReps,
    );
    final pureBodyweightDay =
        dashboard.dayLogs.isNotEmpty &&
        isPureBodyweightHistory(dashboard.dayLogs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部当前训练日期标题 + 滑动提示
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  BizDate.displayHeader(date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                    letterSpacing: -0.2,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '左右滑动看近 14 日',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                ),
              ),
            ],
          ),
        ),

        // 近 14 日带左侧边缘渐隐的无框日期横条
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            stops: [0.0, 0.045, 1.0],
            colors: [Colors.transparent, Colors.white, Colors.white],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: SingleChildScrollView(
            reverse: true,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 10),
            child: Row(
              children: [
                for (final (i, d) in dashboard.recentDays.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  WorkoutDateCell(
                    cellDate: d.date,
                    selectedDate: date,
                    today: dashboard.today,
                    trained: d.exerciseCount > 0,
                    onSelectDate: onSelectDate,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 写实白边哑铃贴纸主角 + 三列空气感无框核心指标 + 破纪录微标
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              StickerHero(
                assetPath: StickerAssets.workout,
                size: 68,
                sparkleColor: tokens.sage.withValues(alpha: 0.56),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WorkoutStats(
                      [
                        WorkoutStatItem(
                          label: '已练动作',
                          value: '${stats.exerciseCheckins}',
                          suffix: ' 项',
                        ),
                        WorkoutStatItem(
                          label: '总组数',
                          value: '${stats.totalSets}',
                          suffix: ' 组',
                        ),
                        pureBodyweightDay
                            ? WorkoutStatItem(
                                label: '总次数',
                                value: '$dayTotalReps',
                                suffix: ' 次',
                              )
                            : WorkoutStatItem(
                                label: '总容量',
                                value: formatKg(stats.totalVolumeKg),
                                suffix: ' kg',
                              ),
                      ],
                      align: CrossAxisAlignment.start,
                      valueFontSize: 18,
                    ),
                    if (stats.prCount > 0) ...[
                      const SizedBox(height: 8),
                      WorkoutMicroTag(
                        label: '✦ 本日刷新 ${stats.prCount} 项新高',
                        tone: WorkoutTagTone.honey,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // 当日已完成训练记录区
        if (dashboard.dayLogs.isNotEmpty) ...[
          WorkoutSectionHeader(
            title: date == dashboard.today ? '今日已练' : '当日已练',
            meta: '${dashboard.dayLogs.length} 项 · ${stats.totalSets} 组',
          ),
          for (final entry in dashboard.dayLogs)
            WorkoutLogEntryListTile(
              entry: entry,
              busy: busy,
              controller: ctrl,
              onOpenDetail: onOpenDetail,
              hint: entry.exerciseId == null
                  ? null
                  : dashboard.previousByExercise[entry.exerciseId],
            ),
        ],

        // 待打卡动作挑选区
        WorkoutSectionHeader(
          title: '选择动作打卡',
          meta: activeExercises.isEmpty
              ? '暂无启用动作'
              : pending.isEmpty
              ? '动作库今日已全部记录'
              : splitFilter == WorkoutSplitFilter.all
              ? '${pending.length} 项可选'
              : '${splitFilter.label} · ${filteredPending.length} 项',
        ),

        if (pending.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                for (final (i, filter) in WorkoutSplitFilter.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  BodyTraceSoftChip(
                    key: ValueKey('workout-split-${filter.key}'),
                    label: filter.label,
                    selected: splitFilter == filter,
                    backgroundColor: tokens.card.withValues(alpha: 0.92),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6.5,
                    ),
                    fontSize: 12,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onSplitFilterChanged(filter);
                    },
                  ),
                ],
              ],
            ),
          ),

        if (dashboard.exercises.isEmpty)
          AiryCard(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '选一个常练动作开始',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '轻点常用模板自动预填，保存后即可逐组打卡。',
                  style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                ),
                const SizedBox(height: 12),
                WorkoutTemplateChips(busy: busy),
              ],
            ),
          )
        else if (activeExercises.isEmpty)
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
            child: Column(
              children: [
                Text(
                  '当前没有启用中的常练动作',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '已有动作均已归档，可前往动作库恢复，或直接新建一个常练动作。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    BodyTraceSoftChip(
                      label: '去动作库恢复',
                      backgroundColor: tokens.pill,
                      foregroundColor: tokens.inkPrimary,
                      onTap: onOpenExercisesTab,
                    ),
                    BodyTraceSoftChip(
                      label: '+ 新建动作',
                      backgroundColor: tokens.sageSoft,
                      foregroundColor: tokens.sage,
                      onTap: busy
                          ? null
                          : () => showWorkoutExerciseEditor(context),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (pending.isEmpty)
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
            child: Column(
              children: [
                Text(
                  date == dashboard.today ? '今日动作库已全部记录 ✦' : '当日动作库已全部记录 ✦',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  pureBodyweightDay
                      ? '共完成 ${stats.exerciseCheckins} 项动作、${stats.totalSets} 组、$dayTotalReps 次。'
                      : '共完成 ${stats.exerciseCheckins} 项动作、${stats.totalSets} 组，容量 ${formatKg(stats.totalVolumeKg)} kg。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkMuted,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const SizedBox(height: 14),
                BodyTraceSoftChip(
                  label: '+ 顺手加练一个动作',
                  backgroundColor: tokens.sageSoft,
                  foregroundColor: tokens.sage,
                  onTap: busy
                      ? null
                      : () => showWorkoutExerciseEditor(context),
                ),
              ],
            ),
          )
        else if (filteredPending.isEmpty)
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            child: Column(
              children: [
                Text(
                  '「${splitFilter.label}」分组下暂无未打卡动作',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '可切换其他分化筛选，或直接添加一个「${splitFilter.label}」新动作。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    BodyTraceSoftChip(
                      label: '查看全部动作',
                      backgroundColor: tokens.pill,
                      foregroundColor: tokens.inkPrimary,
                      onTap: () => onSplitFilterChanged(WorkoutSplitFilter.all),
                    ),
                    BodyTraceSoftChip(
                      label: '+ 新建动作',
                      backgroundColor: tokens.sageSoft,
                      foregroundColor: tokens.sage,
                      onTap: busy
                          ? null
                          : () => showWorkoutExerciseEditor(context),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          AiryCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, ex) in filteredPending.indexed) ...[
                  if (i > 0) const Divider(),
                  WorkoutPendingExerciseRow(
                    key: ValueKey('workout-pending-${ex.id}'),
                    exercise: ex,
                    hint: dashboard.previousByExercise[ex.id],
                    pendingDraft: ctrl.pendingWorkoutDraft(ex.id, date) != null,
                    busy: busy,
                    onTapDetail: () => onOpenDetail(ex.id),
                    onCheckIn: () => showWorkoutSetEditor(
                      context,
                      date: date,
                      exercise: ex,
                      hint: dashboard.previousByExercise[ex.id],
                    ),
                  ),
                ],
                const Divider(),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => showWorkoutExerciseEditor(context),
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.sage,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  child: const Text(
                    '+ 添加新动作',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
