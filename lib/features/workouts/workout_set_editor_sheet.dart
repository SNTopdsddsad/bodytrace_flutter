import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import 'workout_rest_timer.dart';
import 'workout_widgets.dart';

Future<void> showWorkoutSetEditor(
  BuildContext context, {
  required String date,
  WorkoutExercise? exercise,
  WorkoutLogEntry? entry,
  WorkoutPreviousHint? hint,
  bool appendNewSet = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => WorkoutRouteGuard(
    log: true,
    child: WorkoutSetEditorSheet(
      date: date,
      exercise: exercise,
      entry: entry,
      hint: hint,
      appendNewSet: appendNewSet,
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
    this.appendNewSet = false,
  }) : assert(exercise != null || entry != null);

  final String date;
  final WorkoutExercise? exercise;
  final WorkoutLogEntry? entry;
  final WorkoutPreviousHint? hint;
  final bool appendNewSet;

  @override
  ConsumerState<WorkoutSetEditorSheet> createState() => _Editor();
}

String _formatInputKg(double value) => formatKg(value).replaceAll(',', '');

class _RowFields {
  _RowFields([String? w, String? r])
    : weight = TextEditingController(text: w),
      reps = TextEditingController(text: r),
      weightFocus = FocusNode(),
      repsFocus = FocusNode();

  final TextEditingController weight;
  final TextEditingController reps;
  final FocusNode weightFocus;
  final FocusNode repsFocus;

  void dispose() {
    weight.dispose();
    reps.dispose();
    weightFocus.dispose();
    repsFocus.dispose();
  }

  WorkoutSet read() => WorkoutSet(
    weightKg: double.tryParse(weight.text.trim()) ?? double.nan,
    reps: int.tryParse(reps.text.trim()) ?? 0,
  );
}

class _Editor extends ConsumerState<WorkoutSetEditorSheet> {
  final rows = <_RowFields>[];
  final note = TextEditingController();
  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  late final int owner;
  late final int generation;
  bool busy = false;
  int activeRow = 0;
  String? error;
  WorkoutLogConflict? conflict;

  bool get valid =>
      mounted &&
      ctrl.sessionGeneration == owner &&
      ctrl.workoutLogGeneration == generation;

  String? get exerciseId => widget.exercise?.id ?? widget.entry?.exerciseId;

  bool get _isTodaySession =>
      widget.date == ref.read(bodyTraceControllerProvider).today;

  bool _isExerciseBodyweightHint() {
    final ex = widget.exercise;
    if (ex == null) return false;
    final customSplit = ref.read(workoutSplitOverridesProvider)[ex.id];
    if (customSplit != null) {
      return customSplit == WorkoutSplitFilter.bodyweight ||
          isBodyweightExerciseHint(ex);
    }
    return isBodyweightExerciseHint(ex);
  }

  @override
  void initState() {
    super.initState();
    owner = ctrl.sessionGeneration;
    generation = ctrl.workoutLogGeneration;
    final entry = widget.entry;
    final draft = entry == null && exerciseId != null
        ? ctrl.pendingWorkoutDraft(exerciseId!, widget.date)
        : null;
    final initialSets = [...(draft?.sets ?? entry?.sets ?? const <WorkoutSet>[])];
    if (widget.appendNewSet && initialSets.isNotEmpty && initialSets.length < 30) {
      initialSets.add(initialSets.last);
    }
    fill(initialSets);
    final initialHint = widget.hint;
    final preferBodyweight = initialHint != null
        ? isPureBodyweightSets(initialHint.sets)
        : _isExerciseBodyweightHint();
    if (initialSets.isEmpty && preferBodyweight) {
      rows.first.weight.text = '0';
    }
    activeRow = rows.isEmpty ? 0 : rows.length - 1;
    note.text = draft?.note ?? entry?.note ?? '';
    if (widget.appendNewSet && _isTodaySession) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(workoutRestTimerProvider.notifier).startIfAutoOnAddSet();
        }
      });
    }
  }

  void _attachFocus(_RowFields row) {
    void onFocus() {
      if (!row.weightFocus.hasFocus && !row.repsFocus.hasFocus) return;
      final idx = rows.indexOf(row);
      if (idx >= 0 && idx != activeRow && mounted) {
        setState(() => activeRow = idx);
      }
    }

    row.weightFocus.addListener(onFocus);
    row.repsFocus.addListener(onFocus);
  }

  void fill(List<WorkoutSet> sets) {
    for (final row in rows) {
      row.dispose();
    }
    rows.clear();
    for (final set in sets) {
      final row = _RowFields(_formatInputKg(set.weightKg), '${set.reps}');
      _attachFocus(row);
      rows.add(row);
    }
    if (rows.isEmpty) {
      final row = _RowFields();
      _attachFocus(row);
      rows.add(row);
    }
    activeRow = rows.length - 1;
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
    setState(() {
      if (conflict == null) error = null;
    });
    if (widget.entry == null && valid) {
      try {
        ctrl.rememberWorkoutDraft(exerciseId!, widget.date, value());
      } on FormatException {
        return;
      }
    }
  }

  void _stepWeight(double delta, WorkoutPreviousHint? hint) {
    if (busy || rows.isEmpty) return;
    final idx = activeRow.clamp(0, rows.length - 1);
    final row = rows[idx];
    final current = double.tryParse(row.weight.text.trim());
    final fallback = (hint != null && hint.sets.isNotEmpty)
        ? hint.sets.first.weightKg
        : _isExerciseBodyweightHint()
        ? 0.0
        : 20.0;
    final base = current != null && current.isFinite ? current : fallback;
    final next = ((base + delta) * 100).round() / 100;
    final clamped = next.clamp(0.0, 1000.0);
    row.weight.text = _formatInputKg(clamped);
    row.weight.selection = TextSelection.collapsed(
      offset: row.weight.text.length,
    );
    HapticFeedback.selectionClick();
    changed();
  }

  void _toggleBodyweight(WorkoutPreviousHint? hint) {
    if (busy || rows.isEmpty) return;
    final idx = activeRow.clamp(0, rows.length - 1);
    final row = rows[idx];
    final current = double.tryParse(row.weight.text.trim());
    if (current != null && current == 0) {
      final restored = (hint != null && hint.sets.isNotEmpty && hint.sets.first.weightKg > 0)
          ? _formatInputKg(hint.sets.first.weightKg)
          : '';
      row.weight.text = restored;
    } else {
      row.weight.text = '0';
    }
    row.weight.selection = TextSelection.collapsed(
      offset: row.weight.text.length,
    );
    HapticFeedback.selectionClick();
    changed();
  }

  void _stepReps(int delta, WorkoutPreviousHint? hint) {
    if (busy || rows.isEmpty) return;
    final idx = activeRow.clamp(0, rows.length - 1);
    final row = rows[idx];
    final current = int.tryParse(row.reps.text.trim());
    final fallback = (hint != null && hint.sets.isNotEmpty)
        ? hint.sets.first.reps
        : 8;
    final base = current ?? fallback;
    final clamped = (base + delta).clamp(1, 200);
    row.reps.text = '$clamped';
    row.reps.selection = TextSelection.collapsed(offset: row.reps.text.length);
    HapticFeedback.selectionClick();
    changed();
  }

  Future<void> save({WorkoutLogEntry? reviewed, bool restart = false}) async {
    if (busy || !valid) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final desired = value();
      final e = widget.entry;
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
        HapticFeedback.lightImpact();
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
    final tokens = context.tokens;
    final draft = rows
        .map((r) => r.read())
        .where(
          (s) =>
              s.weightKg.isFinite &&
              s.weightKg >= 0 &&
              s.weightKg <= 1000 &&
              s.reps > 0 &&
              s.reps <= 200,
        )
        .toList();
    final m = computeWorkoutMetrics(draft);
    final pureBodyweight = draft.isNotEmpty && isPureBodyweightSets(draft);
    final peakReps = maxSetReps(draft);
    final remote = conflict?.current;
    final hint =
        widget.hint ??
        (widget.entry == null && exerciseId != null
            ? ref
                  .watch(
                    workoutDashboardProvider((
                      widget.date,
                      getWeekRange(widget.date).start,
                    )),
                  )
                  .asData
                  ?.value
                  .previousByExercise[exerciseId]
            : null);
    final pending =
        widget.entry == null &&
        exerciseId != null &&
        ctrl.pendingWorkoutDraft(exerciseId!, widget.date) != null;

    final safeActiveRow = rows.isEmpty ? 0 : activeRow.clamp(0, rows.length - 1);
    final activeWeight = rows.isEmpty
        ? null
        : double.tryParse(rows[safeActiveRow].weight.text.trim());
    final activeIsBodyweight = activeWeight != null && activeWeight == 0;
    final exerciseTitle = widget.entry?.exerciseName ?? widget.exercise!.name;
    final modeSubtitle = widget.appendNewSet
        ? '${BizDate.displayHeader(widget.date)} · 已为你追加一组'
        : '${BizDate.displayHeader(widget.date)} · ${widget.entry == null ? '逐组打卡' : '编辑打卡'}';

    return WorkoutSheetFrame(
      title: exerciseTitle,
      subtitle: modeSubtitle,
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
        if (hint != null) ...[
          Container(
            padding: EdgeInsets.fromLTRB(
              12,
              8,
              widget.entry == null ? 8 : 12,
              8,
            ),
            decoration: BoxDecoration(
              color: widget.entry == null ? tokens.sageSoft : tokens.canvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '上次 ${BizDate.displayMonthDay(hint.date)} · ${formatSetsCompact(hint.sets)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: widget.entry == null
                          ? tokens.sage
                          : tokens.inkSecondary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
                if (widget.entry == null) ...[
                  const SizedBox(width: 8),
                  BodyTraceSoftChip(
                    label: '带入上次（${hint.sets.length} 组）',
                    selected: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5.5,
                    ),
                    fontSize: 11.5,
                    onTap: busy
                        ? null
                        : () {
                            fill(hint.sets);
                            changed();
                          },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Proposal B signature: one-handed quick weight/reps stepper bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: tokens.canvas,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Text(
                '第 ${safeActiveRow + 1} 组快调',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _QuickStepPill(
                        label: '自重',
                        selected: activeIsBodyweight,
                        onTap: busy ? null : () => _toggleBodyweight(hint),
                      ),
                      const SizedBox(width: 5),
                      _QuickStepPill(
                        label: '-2.5kg',
                        onTap: busy ? null : () => _stepWeight(-2.5, hint),
                      ),
                      const SizedBox(width: 5),
                      _QuickStepPill(
                        label: '+2.5kg',
                        onTap: busy ? null : () => _stepWeight(2.5, hint),
                      ),
                      const SizedBox(width: 5),
                      _QuickStepPill(
                        label: '-1次',
                        onTap: busy ? null : () => _stepReps(-1, hint),
                      ),
                      const SizedBox(width: 5),
                      _QuickStepPill(
                        label: '+1次',
                        onTap: busy ? null : () => _stepReps(1, hint),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Column micro-labels
        Padding(
          padding: const EdgeInsets.fromLTRB(36, 0, 38, 5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '重量 kg',
                  style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                ),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Text(
                  '次数',
                  style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                ),
              ),
            ],
          ),
        ),

        for (final (i, row) in rows.indexed)
          Padding(
            key: ObjectKey(row),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => activeRow = i),
                  child: SizedBox(
                    width: 32,
                    height: 36,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: i == safeActiveRow
                              ? tokens.charcoal
                              : tokens.pill,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: i == safeActiveRow
                                ? tokens.inkOnDark
                                : tokens.inkSecondary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _CompactSetInput(
                    controller: row.weight,
                    focusNode: row.weightFocus,
                    enabled: !busy,
                    semanticLabel: '重量 kg',
                    hintText: '0',
                    suffixText:
                        (double.tryParse(row.weight.text.trim()) == 0)
                        ? '自重'
                        : 'kg',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onTap: () => setState(() => activeRow = i),
                    onChanged: (_) => changed(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Text(
                    '×',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
                Expanded(
                  child: _CompactSetInput(
                    controller: row.reps,
                    focusNode: row.repsFocus,
                    enabled: !busy,
                    semanticLabel: '次数',
                    hintText: '0',
                    suffixText: '次',
                    keyboardType: TextInputType.number,
                    onTap: () => setState(() => activeRow = i),
                    onChanged: (_) => changed(),
                  ),
                ),
                SizedBox(
                  width: 34,
                  height: 34,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    tooltip: '删除第 ${i + 1} 组',
                    onPressed: busy || rows.length == 1
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            rows.removeAt(i).dispose();
                            activeRow = activeRow.clamp(0, rows.length - 1);
                            changed();
                          },
                    icon: Icon(
                      Icons.remove_circle_outline_rounded,
                      size: 19,
                      color: busy || rows.length == 1
                          ? tokens.pillMuted
                          : tokens.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Full-width borderless copy-last-set pill
        Material(
          color: busy || rows.length >= 30 ? tokens.pillMuted : tokens.pill,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: busy || rows.length >= 30
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    final last = rows.last;
                    final next = _RowFields(last.weight.text, last.reps.text);
                    _attachFocus(next);
                    rows.add(next);
                    activeRow = rows.length - 1;
                    if (_isTodaySession) {
                      ref
                          .read(workoutRestTimerProvider.notifier)
                          .startIfAutoOnAddSet();
                    }
                    changed();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Center(
                child: Text(
                  '+ 复制上一组',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: busy || rows.length >= 30
                        ? tokens.inkMuted
                        : tokens.inkPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const WorkoutRestTimerInlineBar(),
        const SizedBox(height: 10),

        // Borderless 4-column open-air live metrics summary strip
        Semantics(
          label: pureBodyweight
              ? '共 ${rows.length} 组 · ${m.totalReps} 次 · 单组最高 $peakReps 次 · 自重训练'
              : '共 ${rows.length} 组 · ${m.totalReps} 次 · 最大 ${formatKg(m.maxWeightKg)} kg · 总容量 ${formatKg(m.totalVolumeKg)} kg',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: pureBodyweight
                  ? [
                      _LiveMetricCell(label: '组数', value: '${m.setCount}'),
                      _LiveMetricCell(label: '总次数', value: '${m.totalReps}'),
                      _LiveMetricCell(label: '单组最高', value: '$peakReps 次'),
                      const _LiveMetricCell(
                        label: '模式',
                        value: '自重',
                        highlight: true,
                      ),
                    ]
                  : [
                      _LiveMetricCell(label: '组数', value: '${m.setCount}'),
                      _LiveMetricCell(label: '总次数', value: '${m.totalReps}'),
                      _LiveMetricCell(
                        label: '最大 kg',
                        value: formatKg(m.maxWeightKg),
                      ),
                      _LiveMetricCell(
                        label: '总容量 kg',
                        value: formatKg(m.totalVolumeKg),
                        highlight: true,
                      ),
                    ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        BodyTraceLabeledField(
          label: '训练备注（可选）',
          controller: note,
          enabled: !busy,
          maxLength: 300,
          compact: true,
          hintText: '记录发力感、组间状态…',
          onChanged: (_) => changed(),
        ),

        if (conflict != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.honeySoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  remote == null
                      ? '服务端当前没有可编辑的记录。'
                      : '服务端 v${remote.version}：${formatSetsCompact(remote.sets)} · ${remote.note ?? '无备注'}',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (remote != null)
                      BodyTraceSoftChip(
                        label: '用当前草稿更新这条记录',
                        selected: true,
                        onTap: busy ? null : () => save(reviewed: remote),
                      ),
                    if (remote == null && widget.entry == null)
                      BodyTraceSoftChip(
                        label: '用当前草稿重新打卡',
                        selected: true,
                        onTap: busy ? null : () => save(restart: true),
                      ),
                    BodyTraceSoftChip(
                      label: '保留服务端结果',
                      backgroundColor: tokens.card,
                      onTap: busy
                          ? null
                          : () {
                              if (exerciseId != null) {
                                ctrl.discardWorkoutDraft(
                                  exerciseId!,
                                  widget.date,
                                );
                              }
                              Navigator.pop(context);
                            },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickStepPill extends StatelessWidget {
  const _QuickStepPill({
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bg = onTap == null
        ? tokens.pillMuted
        : selected
        ? tokens.charcoal
        : tokens.card;
    final fg = onTap == null
        ? tokens.inkMuted
        : selected
        ? tokens.inkOnDark
        : tokens.inkPrimary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        boxShadow: onTap == null || selected
            ? null
            : BodyTraceTokens.activePillShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactSetInput extends StatelessWidget {
  const _CompactSetInput({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.semanticLabel,
    required this.hintText,
    required this.suffixText,
    required this.keyboardType,
    required this.onTap,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final String semanticLabel;
  final String hintText;
  final String suffixText;
  final TextInputType keyboardType;
  final VoidCallback onTap;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      label: semanticLabel,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        keyboardType: keyboardType,
        onTap: onTap,
        onChanged: onChanged,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: enabled ? tokens.inkPrimary : tokens.inkMuted,
          fontFeatures: AppTheme.tabularNums,
        ),
        decoration: InputDecoration(
          hintText: hintText,
          suffixText: suffixText,
          suffixStyle: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
          isDense: true,
          filled: true,
          fillColor: tokens.pill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10.5,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: tokens.charcoal.withValues(alpha: 0.24),
              width: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveMetricCell extends StatelessWidget {
  const _LiveMetricCell({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: tokens.inkMuted),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: highlight ? tokens.sage : tokens.inkPrimary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
