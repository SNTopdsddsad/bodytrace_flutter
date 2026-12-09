import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import 'workout_exercise_detail_screen.dart';
import 'workout_exercise_editor_sheet.dart';
import 'workout_rest_timer.dart';
import 'workout_set_editor_sheet.dart';
import 'workout_widgets.dart';

Future<void> openWorkouts(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => const WorkoutRouteGuard(child: WorkoutsScreen()),
  ),
);

enum _View { day, week, exercises }

class WorkoutsScreen extends ConsumerStatefulWidget {
  const WorkoutsScreen({super.key});

  @override
  ConsumerState<WorkoutsScreen> createState() => _Screen();
}

class _Screen extends ConsumerState<WorkoutsScreen> {
  _View view = _View.day;
  WorkoutSplitFilter splitFilter = WorkoutSplitFilter.all;
  late String date;
  late String week;
  bool sortMode = false;
  List<WorkoutExercise>? optimisticOrder;

  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    date = ref.read(bodyTraceControllerProvider).selectedDate;
    week = getWeekRange(date).start;
  }

  void openDay(String d) {
    HapticFeedback.selectionClick();
    setState(() {
      date = d;
      week = getWeekRange(d).start;
      view = _View.day;
    });
  }

  void detail(String id) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          WorkoutRouteGuard(child: WorkoutExerciseDetailScreen(id: id)),
    ),
  );

  Future<void> action(Future<void> Function() run) async {
    try {
      await run();
    } catch (e) {
      if (mounted) {
        showWorkoutFeedback(context, workoutError(e), isError: true);
      }
    }
  }

  Future<void> move(List<WorkoutExercise> items, int index, int offset) async {
    HapticFeedback.selectionClick();
    final next = [...items];
    next.insert(index + offset, next.removeAt(index));
    setState(() => optimisticOrder = next);
    try {
      await ctrl.reorderWorkoutExercises(next.map((e) => e.id).toList());
      // Wait for refreshed list before clearing optimisticOrder to prevent loading flash.
      await ref.read(workoutExercisesProvider.future);
    } catch (e) {
      if (mounted) {
        showWorkoutFeedback(context, workoutError(e), isError: true);
      }
    } finally {
      if (mounted) setState(() => optimisticOrder = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final busy = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => s.workoutWriteBusy || s.photoClearing,
      ),
    );
    final today = ref.watch(
      bodyTraceControllerProvider.select((s) => s.today),
    );
    final timerVisible = ref.watch(
      workoutRestTimerProvider.select((s) => s.panelVisible),
    );
    final provider = workoutDashboardProvider((date, week));
    final manage = view == _View.exercises;

    Widget retry(Object e, VoidCallback reload) => AiryCard(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: TextButton(
          onPressed: reload,
          child: Text('${workoutError(e)} 点击重试'),
        ),
      ),
    );

    return AmbientScaffold(
      wash: AmbientWash.sage,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BodyTraceTokens.pagePaddingH,
              8,
              BodyTraceTokens.pagePaddingH,
              8,
            ),
            child: Column(
              children: [
                // Minimum-height single-row header so switching tabs never shifts layout
                // while safely accommodating large dynamic text scales.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      const WorkoutBackButton(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '力量训练',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const WorkoutRestTimerTopChip(),
                      const SizedBox(width: 6),
                      if (manage)
                        WorkoutTopActionPill(
                          label: '+ 新建动作',
                          filled: true,
                          onTap: busy
                              ? null
                              : () => showWorkoutExerciseEditor(context),
                        )
                      else if (view == _View.day && date != today)
                        WorkoutTopActionPill(
                          label: '回今天',
                          filled: false,
                          onTap: () => openDay(today),
                        )
                      else if (view == _View.day)
                        WorkoutTopActionPill(
                          label: '+ 动作',
                          filled: false,
                          onTap: busy
                              ? null
                              : () => showWorkoutExerciseEditor(context),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: SegmentedPill<_View>(
                    selected: view,
                    items: const [
                      (_View.day, '今日打卡'),
                      (_View.week, '周复盘'),
                      (_View.exercises, '动作库'),
                    ],
                    onChanged: (v) => setState(() {
                      view = v;
                      if (v != _View.exercises) sortMode = false;
                    }),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                RefreshIndicator(
                  color: tokens.charcoal,
                  onRefresh: () => action(() async {
                    if (manage) {
                      ref.invalidate(workoutExercisesProvider);
                      await ref.read(workoutExercisesProvider.future);
                    } else {
                      ref.invalidate(provider);
                      await ref.read(provider.future);
                    }
                  }),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      BodyTraceTokens.pagePaddingH,
                      6,
                      BodyTraceTokens.pagePaddingH,
                      timerVisible ? 124 : 40,
                    ),
                    children: [
                      if (manage)
                        ref
                            .watch(workoutExercisesProvider)
                            .when(
                              skipLoadingOnReload: optimisticOrder != null,
                              skipLoadingOnRefresh: false,
                              loading: () => const Padding(
                                padding: EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                              error: (e, _) => retry(
                                e,
                                () => ref.invalidate(workoutExercisesProvider),
                              ),
                              data: (ex) => library(ex, busy),
                            )
                      else
                        ref
                            .watch(provider)
                            .when(
                              skipLoadingOnRefresh: false,
                              skipLoadingOnReload: false,
                              loading: () => const Padding(
                                padding: EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                              error: (e, _) =>
                                  retry(e, () => ref.invalidate(provider)),
                              data: (dash) => view == _View.day
                                  ? dayView(dash, busy)
                                  : weekView(dash, busy),
                            ),
                    ],
                  ),
                ),
                const WorkoutTopFadeOverlay(),
                if (timerVisible)
                  const Positioned(
                    left: BodyTraceTokens.pagePaddingH,
                    right: BodyTraceTokens.pagePaddingH,
                    bottom: 12,
                    child: WorkoutRestTimerFloatingBar(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget templateChips(
    bool busy, {
    Set<String> existingNames = const {},
    bool surfaceCard = false,
  }) {
    final tokens = context.tokens;
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final p in workoutExerciseTemplates)
          Builder(
            builder: (_) {
              final added = existingNames.contains(p.$1);
              return BodyTraceSoftChip(
                label: added ? '✓ ${p.$1}' : '+ ${p.$1}',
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
                    : () => showWorkoutExerciseEditor(context, template: p),
              );
            },
          ),
      ],
    );
  }

  Widget entryCard(
    WorkoutLogEntry e,
    bool busy, {
    WorkoutPreviousHint? hint,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: WorkoutEntryCard(
      e,
      detail: e.exerciseId == null ? null : () => detail(e.exerciseId!),
      quickAddSet: busy || e.sets.length >= 30
          ? null
          : () => showWorkoutSetEditor(
              context,
              date: e.date,
              entry: e,
              hint: hint,
              appendNewSet: true,
            ),
      edit: busy
          ? null
          : () => showWorkoutSetEditor(
              context,
              date: e.date,
              entry: e,
              hint: hint,
            ),
      remove: busy ? null : () => undoWorkout(context, ctrl, e),
    ),
  );

  Widget dayView(WorkoutDashboard dash, bool busy) {
    final tokens = context.tokens;
    final splitOverrides = ref.watch(workoutSplitOverridesProvider);
    final done = {for (final e in dash.dayLogs) e.exerciseId};
    final activeExercises = dash.exercises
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
    final stats = summarizeWorkoutWeek(date, dash.dayLogs);
    final dayTotalReps = dash.dayLogs.fold<int>(0, (n, e) => n + e.totalReps);
    final pureBodyweightDay =
        dash.dayLogs.isNotEmpty && isPureBodyweightHistory(dash.dayLogs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                for (final (i, d) in dash.recentDays.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  dateButton(d.date, d.exerciseCount > 0, dash.today),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Open-air workout hero: dumbbell sticker + 3-col frameless metrics + PR micro tag
        // (no misleading full-library denominator or progress bar).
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

        if (dash.dayLogs.isNotEmpty) ...[
          WorkoutSectionHeader(
            title: date == dash.today ? '今日已练' : '当日已练',
            meta: '${dash.dayLogs.length} 项 · ${stats.totalSets} 组',
          ),
          for (final e in dash.dayLogs)
            entryCard(
              e,
              busy,
              hint: e.exerciseId == null
                  ? null
                  : dash.previousByExercise[e.exerciseId],
            ),
        ],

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

        if (pending.isNotEmpty) ...[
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
                      setState(() => splitFilter = filter);
                    },
                  ),
                ],
              ],
            ),
          ),
        ],

        if (dash.exercises.isEmpty)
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
                templateChips(busy),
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
                      onTap: () => setState(() => view = _View.exercises),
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
                  date == dash.today ? '今日动作库已全部记录 ✦' : '当日动作库已全部记录 ✦',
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
                      onTap: () =>
                          setState(() => splitFilter = WorkoutSplitFilter.all),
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
                  _PendingExerciseRow(
                    key: ValueKey('workout-pending-${ex.id}'),
                    exercise: ex,
                    hint: dash.previousByExercise[ex.id],
                    pendingDraft: ctrl.pendingWorkoutDraft(ex.id, date) != null,
                    busy: busy,
                    onTapDetail: () => detail(ex.id),
                    onCheckIn: () => showWorkoutSetEditor(
                      context,
                      date: date,
                      exercise: ex,
                      hint: dash.previousByExercise[ex.id],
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

  Widget dateButton(
    String d,
    bool trained,
    String today, {
    bool expand = false,
  }) {
    final tokens = context.tokens;
    final selected = d == date;
    final future = BizDate.isFuture(d, referenceToday: today);
    final isToday = d == today;

    final cell = Semantics(
      key: ValueKey('workout-date-$d'),
      button: true,
      enabled: !future,
      label: '$d${trained ? ' 已训练' : ''}',
      selected: selected,
      child: Opacity(
        opacity: future ? 0.34 : 1.0,
        child: Material(
          color: selected ? tokens.charcoal : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: future ? null : () => openDay(d),
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: expand ? null : 45,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isToday ? '今' : '周${BizDate.shortWeekday(d)}',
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
                      d.substring(8),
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

  Widget weekView(WorkoutDashboard dash, bool busy) {
    final tokens = context.tokens;
    final w = dash.weekReview;
    final c = w.current;
    final p = w.previous;
    final marked = w.entries.map((e) => e.date).toSet();
    final isCurrentWeek =
        w.weekStart.compareTo(getWeekRange(dash.today).start) >= 0;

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
                setState(() => week = BizDate.shift(w.weekStart, -7));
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
                      setState(() => week = BizDate.shift(w.weekStart, 7));
                    },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              dateButton(
                BizDate.shift(w.weekStart, i),
                marked.contains(BizDate.shift(w.weekStart, i)),
                dash.today,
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
        for (final (i, e) in w.entries.indexed) ...[
          if (i == 0 || e.date != w.entries[i - 1].date)
            WorkoutSectionHeader(title: BizDate.displayHeader(e.date)),
          entryCard(e, busy),
        ],
      ],
    );
  }

  Widget library(List<WorkoutExercise> all, bool busy) {
    final tokens = context.tokens;
    final active =
        optimisticOrder ?? all.where((e) => e.status == 'active').toList();
    final archived = all.where((e) => e.status == 'archived').toList();
    final existingNames = {for (final e in all) e.name};
    final effectiveSortMode = sortMode && active.length > 1;
    if (sortMode && active.length <= 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && sortMode) setState(() => sortMode = false);
      });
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
                      onTap: busy
                          ? null
                          : () => setState(() => sortMode = !sortMode),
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
                  _LibraryExerciseRow(
                    key: ValueKey('workout-lib-${e.id}'),
                    exercise: e,
                    archived: false,
                    sortMode: effectiveSortMode,
                    busy: busy,
                    canMoveUp: i > 0,
                    canMoveDown: i < active.length - 1,
                    onTapDetail: () => detail(e.id),
                    onEdit: () => showWorkoutExerciseEditor(context, exercise: e),
                    onToggleArchive: () =>
                        action(() => ctrl.setWorkoutArchived(e.id, true)),
                    onMoveUp: () => move(active, i, -1),
                    onMoveDown: () => move(active, i, 1),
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
                  _LibraryExerciseRow(
                    key: ValueKey('workout-lib-${e.id}'),
                    exercise: e,
                    archived: true,
                    sortMode: false,
                    busy: busy,
                    canMoveUp: false,
                    canMoveDown: false,
                    onTapDetail: () => detail(e.id),
                    onEdit: () => showWorkoutExerciseEditor(context, exercise: e),
                    onToggleArchive: () =>
                        action(() => ctrl.setWorkoutArchived(e.id, false)),
                  ),
                ],
              ],
            ),
          ),
        ],
        const WorkoutSectionHeader(title: '常用健身房模板', meta: '轻点快速添加'),
        templateChips(busy, existingNames: existingNames, surfaceCard: true),
      ],
    );
  }
}

class _PendingExerciseRow extends StatelessWidget {
  const _PendingExerciseRow({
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

class _LibraryExerciseRow extends StatelessWidget {
  const _LibraryExerciseRow({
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
