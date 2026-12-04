import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import 'workout_widgets.dart';

/// Returns true when the edited exercise was deleted.
Future<bool?> showWorkoutExerciseEditor(
  BuildContext context, {
  WorkoutExercise? exercise,
  (String, String)? template,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => WorkoutRouteGuard(
    child: WorkoutExerciseEditorSheet(exercise: exercise, template: template),
  ),
);

class WorkoutExerciseEditorSheet extends ConsumerStatefulWidget {
  const WorkoutExerciseEditorSheet({super.key, this.exercise, this.template});
  final WorkoutExercise? exercise;
  final (String, String)? template;
  @override
  ConsumerState<WorkoutExerciseEditorSheet> createState() => _Editor();
}

class _Editor extends ConsumerState<WorkoutExerciseEditorSheet> {
  late final TextEditingController name, note;
  late final int owner;
  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    owner = ctrl.sessionGeneration;
    final exercise = widget.exercise, draft = ctrl.pendingExerciseDraft;
    final initial = exercise != null
        ? (exercise.name, exercise.note)
        : draft != null
        ? (draft.name, draft.note)
        : widget.template;
    name = TextEditingController(text: initial?.$1);
    note = TextEditingController(text: initial?.$2);
  }

  void remember() {
    if (widget.exercise != null || owner != ctrl.sessionGeneration) return;
    try {
      ctrl.rememberExerciseDraft(
        WorkoutExerciseCreatePayload(name.text, note.text),
      );
    } on FormatException {
      return;
    }
  }

  @override
  void dispose() {
    name.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save({bool delete = false}) async {
    if (busy || ctrl.sessionGeneration != owner) return;
    final e = widget.exercise;
    if (delete &&
        !await confirmWorkout(
          context,
          '删除动作？',
          '历史名称与逐组快照会保留，仍可编辑或撤销。同名新动作将从首次基准开始。',
          '确认删除',
        )) {
      return;
    }
    if (!mounted || ctrl.sessionGeneration != owner) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (delete) {
        await ctrl.deleteWorkoutExercise(e!.id);
      } else {
        final p = WorkoutExerciseCreatePayload(name.text, note.text);
        if (e == null) {
          await ctrl.createWorkoutExercise(p);
        } else {
          await ctrl.updateWorkoutExercise(e, p);
        }
      }
      if (mounted &&
          ctrl.sessionGeneration == owner &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, delete);
      }
    } catch (e) {
      if (mounted) setState(() => error = workoutError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkoutSheetFrame(
    title: widget.exercise == null ? '新建动作' : '编辑动作',
    label: busy ? '正在保存…' : '保存动作',
    error: error,
    save: busy ? null : () => save(),
    fields: [
      if (widget.exercise == null) ...[
        if (ctrl.pendingExerciseDraft != null) const Text('上次提交待确认，保存时将核对原动作。'),
        Wrap(
          spacing: 6,
          children: [
            for (final p in workoutExerciseTemplates)
              ActionChip(
                label: Text(p.$1),
                side: BorderSide.none,
                onPressed: busy
                    ? null
                    : () {
                        name.text = p.$1;
                        note.text = p.$2;
                        remember();
                      },
              ),
          ],
        ),
      ],
      TextField(
        controller: name,
        enabled: !busy,
        maxLength: 100,
        decoration: const InputDecoration(labelText: '动作名称'),
        onChanged: (_) => remember(),
      ),
      TextField(
        controller: note,
        enabled: !busy,
        maxLength: 255,
        decoration: const InputDecoration(labelText: '动作备注'),
        onChanged: (_) => remember(),
      ),
      if (widget.exercise != null)
        TextButton(
          onPressed: busy ? null : () => save(delete: true),
          child: Text('删除动作', style: TextStyle(color: context.tokens.coral)),
        ),
    ],
  );
}
