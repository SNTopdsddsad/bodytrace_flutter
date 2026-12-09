import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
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
  backgroundColor: Colors.transparent,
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
  late final TextEditingController name;
  late final TextEditingController note;
  late final int owner;
  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);
  bool busy = false;
  String? error;
  WorkoutSplitFilter? selectedSplit;

  @override
  void initState() {
    super.initState();
    owner = ctrl.sessionGeneration;
    final exercise = widget.exercise;
    if (exercise != null) {
      selectedSplit = ref.read(workoutSplitOverridesProvider)[exercise.id];
    }
    final draft = ctrl.pendingExerciseDraft;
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
        await ref
            .read(workoutSplitOverridesProvider.notifier)
            .removeExercise(e.id);
      } else {
        final p = WorkoutExerciseCreatePayload(name.text, note.text);
        final saved = e == null
            ? await ctrl.createWorkoutExercise(p)
            : await ctrl.updateWorkoutExercise(e, p);
        await ref
            .read(workoutSplitOverridesProvider.notifier)
            .setSplit(saved.id, selectedSplit);
      }
      if (mounted &&
          ctrl.sessionGeneration == owner &&
          ModalRoute.of(context)?.isCurrent == true) {
        HapticFeedback.lightImpact();
        Navigator.pop(context, delete);
      }
    } catch (e) {
      if (mounted) setState(() => error = workoutError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isCreate = widget.exercise == null;

    return WorkoutSheetFrame(
      title: isCreate ? '新建动作' : '编辑动作',
      subtitle: isCreate ? '选常用健身房模板或自定义名称' : '改名后历史走势依然连续保留',
      label: busy ? '正在保存…' : '保存动作',
      error: error,
      save: busy ? null : () => save(),
      fields: [
        if (isCreate) ...[
          if (ctrl.pendingExerciseDraft != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: tokens.honeySoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '上次提交待确认，保存时将核对原动作。',
                style: TextStyle(fontSize: 12, color: tokens.inkPrimary),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Text(
              '快捷模板',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tokens.inkMuted,
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: name,
            builder: (_, val, _) => Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final p in workoutExerciseTemplates)
                  BodyTraceSoftChip(
                    label: p.$1,
                    selected: val.text.trim() == p.$1,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    fontSize: 12,
                    onTap: busy
                        ? null
                        : () {
                            name.text = p.$1;
                            note.text = p.$2;
                            remember();
                          },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        BodyTraceLabeledField(
          label: '动作名称',
          controller: name,
          enabled: !busy,
          maxLength: 100,
          hintText: '例如：杠铃平板卧推',
          onChanged: (_) => remember(),
        ),
        const SizedBox(height: 12),
        BodyTraceLabeledField(
          label: '动作备注',
          controller: note,
          enabled: !busy,
          maxLength: 255,
          hintText: '例如：杠铃总重、单只哑铃、固定器械、自重',
          onChanged: (_) => remember(),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 7),
          child: Text(
            '训练分化（用于快速筛选，本机保存）',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tokens.inkMuted,
            ),
          ),
        ),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            BodyTraceSoftChip(
              label: '自动',
              selected: selectedSplit == null,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              fontSize: 12,
              onTap: busy ? null : () => setState(() => selectedSplit = null),
            ),
            for (final split in WorkoutSplitFilter.assignable)
              BodyTraceSoftChip(
                label: split.label,
                selected: selectedSplit == split,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                fontSize: 12,
                onTap: busy
                    ? null
                    : () => setState(() => selectedSplit = split),
              ),
          ],
        ),
        if (!isCreate) ...[
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: busy ? null : () => save(delete: true),
              style: TextButton.styleFrom(
                foregroundColor: tokens.coral,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
              child: const Text(
                '删除动作',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
