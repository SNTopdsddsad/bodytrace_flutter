import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import 'workout_widgets.dart';

Future<void> showWorkoutSetEditor(
  BuildContext context, {
  required String date,
  WorkoutExercise? exercise,
  WorkoutLogEntry? entry,
  WorkoutPreviousHint? hint,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => WorkoutRouteGuard(
    log: true,
    child: WorkoutSetEditorSheet(
      date: date,
      exercise: exercise,
      entry: entry,
      hint: hint,
    ),
  ),
);

class WorkoutSetEditorSheet extends ConsumerStatefulWidget {
  const WorkoutSetEditorSheet({
    super.key,
    required this.date,
    this.exercise,
    this.entry,
    this.hint,
  }) : assert(exercise != null || entry != null);
  final String date;
  final WorkoutExercise? exercise;
  final WorkoutLogEntry? entry;
  final WorkoutPreviousHint? hint;
  @override
  ConsumerState<WorkoutSetEditorSheet> createState() => _Editor();
}

class _RowFields {
  _RowFields([String? w, String? r])
    : weight = TextEditingController(text: w),
      reps = TextEditingController(text: r);
  final TextEditingController weight, reps;
  void dispose() {
    weight.dispose();
    reps.dispose();
  }

  WorkoutSet read() => WorkoutSet(
    weightKg: double.tryParse(weight.text.trim()) ?? double.nan,
    reps: int.tryParse(reps.text.trim()) ?? 0,
  );
}

class _Editor extends ConsumerState<WorkoutSetEditorSheet> {
  final rows = <_RowFields>[], note = TextEditingController();
  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);
  late final int owner, generation;
  bool busy = false;
  String? error;
  WorkoutLogConflict? conflict;
  bool get valid =>
      mounted &&
      ctrl.sessionGeneration == owner &&
      ctrl.workoutLogGeneration == generation;
  String? get exerciseId => widget.exercise?.id ?? widget.entry?.exerciseId;
  @override
  void initState() {
    super.initState();
    owner = ctrl.sessionGeneration;
    generation = ctrl.workoutLogGeneration;
    final entry = widget.entry,
        draft = entry == null && exerciseId != null
            ? ctrl.pendingWorkoutDraft(exerciseId!, widget.date)
            : null;
    fill(draft?.sets ?? entry?.sets ?? []);
    note.text = draft?.note ?? entry?.note ?? '';
  }

  void fill(List<WorkoutSet> sets) {
    for (final row in rows) {
      row.dispose();
    }
    rows.clear();
    for (final set in sets) {
      rows.add(_RowFields(set.weightKg.toString(), set.reps.toString()));
    }
    if (rows.isEmpty) rows.add(_RowFields());
  }

  @override
  void dispose() {
    for (final row in rows) {
      row.dispose();
    }
    note.dispose();
    super.dispose();
  }

  WorkoutLogUpdatePayload value() =>
      WorkoutLogUpdatePayload(rows.map((r) => r.read()).toList(), note.text);
  void changed() {
    setState(() {});
    if (widget.entry == null && valid) {
      try {
        ctrl.rememberWorkoutDraft(exerciseId!, widget.date, value());
      } on FormatException {
        return;
      }
    }
  }

  Future<void> save({WorkoutLogEntry? reviewed, bool restart = false}) async {
    if (busy || !valid) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final desired = value(), e = widget.entry;
      if (restart) ctrl.discardWorkoutDraft(exerciseId!, widget.date);
      if (e != null) {
        await ctrl.updateWorkoutLog(e, desired, reviewed: reviewed);
      } else {
        await ctrl.createWorkoutLog(
          exerciseId!,
          widget.date,
          desired,
          reviewed: reviewed,
        );
      }
      if (mounted && valid && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } on WorkoutLogConflict catch (e) {
      if (valid) {
        setState(() {
          conflict = e;
          error = e.message;
        });
      }
    } catch (e) {
      if (valid) setState(() => error = workoutError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = rows
        .map((r) => r.read())
        .where(
          (s) =>
              s.weightKg.isFinite &&
              s.weightKg >= 0 &&
              s.weightKg <= 1000 &&
              s.reps > 0 &&
              s.reps <= 200,
        );
    final m = computeWorkoutMetrics(draft), remote = conflict?.current;
    final hint =
        widget.hint ??
        (widget.entry?.exerciseId == null
            ? null
            : ref
                  .watch(
                    workoutDashboardProvider((
                      widget.date,
                      getWeekRange(widget.date).start,
                    )),
                  )
                  .asData
                  ?.value
                  .previousByExercise[exerciseId]);
    final pending =
        widget.entry == null &&
        exerciseId != null &&
        ctrl.pendingWorkoutDraft(exerciseId!, widget.date) != null;
    return WorkoutSheetFrame(
      title:
          '${widget.entry?.exerciseName ?? widget.exercise!.name} · ${widget.date}',
      label: busy
          ? '正在保存…'
          : conflict != null
          ? '请先核对记录'
          : pending
          ? '重试上次提交'
          : widget.entry == null
          ? '保存打卡'
          : '保存修改',
      error: error,
      save: busy || conflict != null ? null : () => save(),
      fields: [
        if (hint != null)
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              label: Text('带入上次（${hint.sets.length} 组）'),
              onPressed: busy
                  ? null
                  : () {
                      fill(hint.sets);
                      changed();
                    },
            ),
          ),
        for (final (i, row) in rows.indexed)
          Row(
            key: ObjectKey(row),
            children: [
              Text('第 ${i + 1} 组'),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.weight,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: '重量 kg'),
                  onChanged: (_) => changed(),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Text('×'),
              ),
              Expanded(
                child: TextField(
                  controller: row.reps,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '次数'),
                  onChanged: (_) => changed(),
                ),
              ),
              IconButton(
                tooltip: '删除第 ${i + 1} 组',
                onPressed: busy || rows.length == 1
                    ? null
                    : () {
                        rows.removeAt(i).dispose();
                        changed();
                      },
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
        TextButton(
          onPressed: busy || rows.length >= 30
              ? null
              : () {
                  final last = rows.last;
                  rows.add(_RowFields(last.weight.text, last.reps.text));
                  changed();
                },
          child: const Text('+ 复制上一组'),
        ),
        Text(
          '共 ${rows.length} 组 · ${m.totalReps} 次 · 最大 ${formatKg(m.maxWeightKg)} kg · 总容量 ${formatKg(m.totalVolumeKg)} kg',
        ),
        TextField(
          controller: note,
          enabled: !busy,
          maxLength: 300,
          decoration: const InputDecoration(labelText: '训练备注'),
          onChanged: (_) => changed(),
        ),
        if (conflict != null) ...[
          Text(
            remote == null
                ? '服务端当前没有可编辑的记录。'
                : '服务端 v${remote.version}：${formatSetsCompact(remote.sets)} · ${remote.note ?? '无备注'}',
          ),
          if (remote != null)
            TextButton(
              onPressed: busy ? null : () => save(reviewed: remote),
              child: const Text('用当前草稿更新这条记录'),
            ),
          if (remote == null && widget.entry == null)
            TextButton(
              onPressed: busy ? null : () => save(restart: true),
              child: const Text('用当前草稿重新打卡'),
            ),
          TextButton(
            onPressed: busy
                ? null
                : () {
                    if (exerciseId != null) {
                      ctrl.discardWorkoutDraft(exerciseId!, widget.date);
                    }
                    Navigator.pop(context);
                  },
            child: const Text('保留服务端结果'),
          ),
        ],
      ],
    );
  }
}
