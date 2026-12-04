import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import 'workout_exercise_detail_screen.dart';
import 'workout_exercise_editor_sheet.dart';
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
  late String date, week;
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(workoutError(e))));
      }
    }
  }

  Future<void> move(List<WorkoutExercise> items, int index, int offset) async {
    final next = [...items];
    next.insert(index + offset, next.removeAt(index));
    setState(() => optimisticOrder = next);
    try {
      await action(
        () => ctrl.reorderWorkoutExercises(next.map((e) => e.id).toList()),
      );
    } finally {
      if (mounted) setState(() => optimisticOrder = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => s.workoutWriteBusy || s.photoClearing,
      ),
    );
    final provider = workoutDashboardProvider((date, week));
    Widget retry(Object e, VoidCallback reload) =>
        TextButton(onPressed: reload, child: Text('${workoutError(e)} 点击重试'));
    final manage = view == _View.exercises;
    return AmbientScaffold(
      wash: AmbientWash.sage,
      body: RefreshIndicator(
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
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: [
            Row(
              children: [
                const BackButton(),
                Expanded(
                  child: Text(
                    '力量训练',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (manage)
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () => showWorkoutExerciseEditor(context),
                    child: const Text('+ 新建动作'),
                  ),
                if (view == _View.day && date != BizDate.today())
                  TextButton(
                    onPressed: () => openDay(BizDate.today()),
                    child: const Text('回今天'),
                  ),
              ],
            ),
            Center(
              child: SegmentedPill<_View>(
                selected: view,
                items: const [
                  (_View.day, '今日打卡'),
                  (_View.week, '周复盘'),
                  (_View.exercises, '动作库'),
                ],
                onChanged: (v) => setState(() => view = v),
              ),
            ),
            const SizedBox(height: 16),
            if (manage)
              ref
                  .watch(workoutExercisesProvider)
                  .when(
                    skipLoadingOnReload: optimisticOrder != null,
                    skipLoadingOnRefresh: false,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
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
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => retry(e, () => ref.invalidate(provider)),
                    data: (dash) => view == _View.day
                        ? dayView(dash, busy)
                        : weekView(dash, busy),
                  ),
          ],
        ),
      ),
    );
  }

  Widget templates(bool busy) => Wrap(
    spacing: 6,
    children: [
      for (final p in workoutExerciseTemplates)
        ActionChip(
          label: Text(p.$1),
          side: BorderSide.none,
          onPressed: busy
              ? null
              : () => showWorkoutExerciseEditor(context, template: p),
        ),
    ],
  );
  Widget entryCard(WorkoutLogEntry e, bool busy) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: WorkoutEntryCard(
      e,
      detail: e.exerciseId == null ? null : () => detail(e.exerciseId!),
      edit: busy
          ? null
          : () => showWorkoutSetEditor(context, date: e.date, entry: e),
      remove: busy ? null : () => undoWorkout(context, ctrl, e),
    ),
  );
  Widget dayView(WorkoutDashboard dash, bool busy) {
    final done = {for (final e in dash.dayLogs) e.exerciseId};
    final pending = dash.exercises.where(
      (e) =>
          e.status == 'active' &&
          (!done.contains(e.id) ||
              ctrl.pendingWorkoutDraft(e.id, date) != null),
    );
    final stats = summarizeWorkoutWeek(date, dash.dayLogs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          BizDate.displayHeader(date),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        SingleChildScrollView(
          reverse: true,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final d in dash.recentDays)
                dateButton(d.date, d.exerciseCount > 0, dash.today),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const StickerHero(
              assetPath: StickerAssets.scale,
              size: 56,
              showSparkles: false,
            ),
            Expanded(
              child: WorkoutStats([
                ('已完成动作', '${stats.exerciseCheckins}', null),
                ('总组数', '${stats.totalSets}', null),
                ('总容量 kg', formatKg(stats.totalVolumeKg), null),
              ]),
            ),
          ],
        ),
        for (final e in dash.dayLogs) entryCard(e, busy),
        const SizedBox(height: 12),
        AiryCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('待打卡动作', style: Theme.of(context).textTheme.titleMedium),
              if (dash.exercises.isEmpty)
                templates(busy)
              else if (pending.isEmpty)
                const Text('当天没有待打卡动作。'),
              for (final ex in pending)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ex.name),
                  onTap: () => detail(ex.id),
                  subtitle: Text(
                    [
                      if (ex.note != null) ex.note!,
                      if (dash.previousByExercise[ex.id] case final hint?)
                        '上次 ${hint.date} · ${formatSetsCompact(hint.sets)}',
                    ].join('\n'),
                  ),
                  trailing: FilledButton(
                    onPressed: busy
                        ? null
                        : () => showWorkoutSetEditor(
                            context,
                            date: date,
                            exercise: ex,
                            hint: dash.previousByExercise[ex.id],
                          ),
                    child: Text(
                      ctrl.pendingWorkoutDraft(ex.id, date) == null
                          ? '打卡'
                          : '核对',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget dateButton(String d, bool trained, String today) {
    final selected = d == date;
    return Semantics(
      key: ValueKey('workout-date-$d'),
      label: '$d${trained ? ' 已训练' : ''}',
      selected: selected,
      child: TextButton(
        onPressed: BizDate.isFuture(d, referenceToday: today)
            ? null
            : () => openDay(d),
        style: TextButton.styleFrom(
          minimumSize: const Size(38, 42),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          backgroundColor: selected ? context.tokens.pill : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '周${BizDate.shortWeekday(d)}',
              style: const TextStyle(fontSize: 10),
            ),
            Text(d.substring(8)),
            SizedBox(
              height: 4,
              width: 4,
              child: trained
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.tokens.sage,
                        shape: BoxShape.circle,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget weekView(WorkoutDashboard dash, bool busy) {
    final w = dash.weekReview, c = w.current, p = w.previous;
    final marked = w.entries.map((e) => e.date).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '上一周',
              icon: const Icon(Icons.chevron_left),
              onPressed: () =>
                  setState(() => week = BizDate.shift(w.weekStart, -7)),
            ),
            Expanded(
              child: Text(
                formatWeekRangeCn(w.weekStart, w.weekEnd),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: '下一周',
              icon: const Icon(Icons.chevron_right),
              onPressed:
                  w.weekStart.compareTo(getWeekRange(dash.today).start) >= 0
                  ? null
                  : () => setState(() => week = BizDate.shift(w.weekStart, 7)),
            ),
          ],
        ),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: dateButton(
                  BizDate.shift(w.weekStart, i),
                  marked.contains(BizDate.shift(w.weekStart, i)),
                  dash.today,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        AiryCard(
          child: Column(
            children: [
              WorkoutStats([
                (
                  '训练天数',
                  '${c.trainingDays}',
                  formatSignedInt(c.trainingDays - p.trainingDays, '天'),
                ),
                (
                  '动作打卡',
                  '${c.exerciseCheckins}',
                  formatSignedInt(c.exerciseCheckins - p.exerciseCheckins, '次'),
                ),
              ]),
              const SizedBox(height: 12),
              WorkoutStats([
                (
                  '总组数',
                  '${c.totalSets}',
                  formatSignedInt(c.totalSets - p.totalSets, '组'),
                ),
                (
                  '周总容量 kg',
                  formatKg(c.totalVolumeKg),
                  formatSignedKg(c.totalVolumeKg - p.totalVolumeKg),
                ),
              ]),
              if (c.prCount > 0)
                Chip(
                  label: Text('本周新高 × ${c.prCount}'),
                  side: BorderSide.none,
                  backgroundColor: context.tokens.honey.withValues(alpha: .2),
                ),
            ],
          ),
        ),
        if (w.entries.isEmpty)
          const Padding(
            padding: EdgeInsets.all(14),
            child: Text('这周还没有训练记录，点上方日期可补录。'),
          ),
        for (final (i, e) in w.entries.indexed) ...[
          if (i == 0 || e.date != w.entries[i - 1].date)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(BizDate.displayHeader(e.date)),
            ),
          entryCard(e, busy),
        ],
      ],
    );
  }

  Widget library(List<WorkoutExercise> all, bool busy) {
    final active =
            optimisticOrder ?? all.where((e) => e.status == 'active').toList(),
        archived = all.where((e) => e.status == 'archived').toList();
    Widget group(String title, List<WorkoutExercise> items, bool archived) =>
        AiryCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (items.isEmpty) const Text('还没有常练动作，选一个模板开始。'),
              for (final (i, e) in items.indexed) ...[
                if (i > 0) const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.name),
                  subtitle: e.note == null ? null : Text(e.note!),
                  onTap: () => detail(e.id),
                  trailing: TextButton(
                    onPressed: busy
                        ? null
                        : () => showWorkoutExerciseEditor(context, exercise: e),
                    child: const Text('编辑'),
                  ),
                ),
                Wrap(
                  children: [
                    if (!archived) ...[
                      IconButton(
                        tooltip: '上移动作',
                        onPressed: busy || i == 0
                            ? null
                            : () => move(items, i, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: '下移动作',
                        onPressed: busy || i == items.length - 1
                            ? null
                            : () => move(items, i, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => action(
                              () => ctrl.setWorkoutArchived(e.id, !archived),
                            ),
                      child: Text(archived ? '恢复' : '归档'),
                    ),
                    TextButton(
                      onPressed: () => detail(e.id),
                      child: const Text('走势'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        group('常练动作', active, false),
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 12),
          group('已归档', archived, true),
        ],
        const SizedBox(height: 12),
        templates(busy),
      ],
    );
  }
}
