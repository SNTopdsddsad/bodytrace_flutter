import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';

String workoutError(Object error) => switch (error) {
  ApiException e => e.message,
  FormatException e => e.message,
  _ => '训练数据加载或保存失败，请重试。',
};

/// Remove only this route when its owner's session (or log generation) ends.
class WorkoutRouteGuard extends ConsumerStatefulWidget {
  const WorkoutRouteGuard({super.key, required this.child, this.log = false});
  final Widget child;
  final bool log;
  @override
  ConsumerState<WorkoutRouteGuard> createState() => _GuardState();
}

class _GuardState extends ConsumerState<WorkoutRouteGuard> {
  late final int owner, generation;
  @override
  void initState() {
    super.initState();
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    owner = ctrl.sessionGeneration;
    generation = ctrl.workoutLogGeneration;
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final valid = ref.watch(
      bodyTraceControllerProvider.select(
        (s) =>
            s.isAuthenticated &&
            owner == ctrl.sessionGeneration &&
            (!widget.log || generation == ctrl.workoutLogGeneration),
      ),
    );
    if (valid) return widget.child;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
    return const SizedBox.shrink();
  }
}

Future<bool> confirmWorkout(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action, style: TextStyle(color: c.tokens.coral)),
          ),
        ],
      ),
    ) ??
    false;

class WorkoutSheetFrame extends StatelessWidget {
  const WorkoutSheetFrame({
    super.key,
    required this.title,
    required this.fields,
    required this.save,
    required this.label,
    this.error,
  });
  final String title, label;
  final List<Widget> fields;
  final String? error;
  final VoidCallback? save;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(
      heightFactor: .9,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.zero,
                  children: fields,
                ),
              ),
              if (error != null)
                Text(error!, style: TextStyle(color: context.tokens.coral)),
              FilledButton(onPressed: save, child: Text(label)),
            ],
          ),
        ),
      ),
    ),
  );
}

class WorkoutStats extends StatelessWidget {
  const WorkoutStats(this.stats, {super.key});
  final List<(String, String, String?)> stats;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (label, value, change) in stats)
        Expanded(
          child: Column(
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall,
              ),
              Text(
                value,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (change != null)
                Text(
                  change,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.tokens.inkMuted,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}

class WorkoutEntryCard extends StatelessWidget {
  const WorkoutEntryCard(
    this.entry, {
    super.key,
    required this.edit,
    required this.remove,
    this.detail,
  });
  final WorkoutLogEntry entry;
  final VoidCallback? edit, remove, detail;
  @override
  Widget build(BuildContext context) {
    final e = entry, c = e.comparison, t = context.tokens;
    return AiryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e.exerciseName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (detail != null)
                TextButton(onPressed: detail, child: const Text('走势 →')),
            ],
          ),
          if (e.exerciseId == null || e.exerciseArchived)
            Text(
              e.exerciseId == null ? '已删快照' : '已归档',
              style: TextStyle(color: t.inkMuted),
            ),
          Text('${e.date} · ${formatSetsCompact(e.sets)}'),
          if (e.note != null) Text(e.note!),
          Text(
            '总容量 ${formatKg(e.totalVolumeKg)} kg · 最大 ${formatKg(e.maxWeightKg)} kg',
          ),
          Text(
            c.isFirstRecord
                ? '首次基准'
                : '较上次容量 ${formatSignedKg(c.volumeDeltaKg ?? 0)}${c.volumeDeltaPct == null ? '' : ' (${c.volumeDeltaPct! > 0 ? '+' : ''}${formatKg(c.volumeDeltaPct!)}%)'} · 重量 ${formatSignedKg(c.maxWeightDeltaKg ?? 0)}',
            style: TextStyle(color: t.inkSecondary),
          ),
          Wrap(
            spacing: 8,
            children: [
              if (c.isVolumePr)
                Chip(
                  label: const Text('容量新高'),
                  backgroundColor: t.honey.withValues(alpha: .2),
                  side: BorderSide.none,
                ),
              if (c.isMaxWeightPr)
                Chip(
                  label: const Text('重量新高'),
                  backgroundColor: t.sageSoft,
                  side: BorderSide.none,
                ),
            ],
          ),
          Row(
            children: [
              TextButton(onPressed: edit, child: const Text('编辑')),
              TextButton(
                onPressed: remove,
                child: Text('撤销', style: TextStyle(color: t.coral)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> undoWorkout(
  BuildContext context,
  BodyTraceController ctrl,
  WorkoutLogEntry e,
) async {
  final epoch = ctrl.sessionGeneration, generation = ctrl.workoutLogGeneration;
  if (!await confirmWorkout(
    context,
    '撤销打卡？',
    '${e.date} 的「${e.exerciseName}」将从训练历史中移除。',
    '撤销打卡',
  )) {
    return;
  }
  if (!context.mounted ||
      ctrl.sessionGeneration != epoch ||
      ctrl.workoutLogGeneration != generation) {
    return;
  }
  try {
    await ctrl.deleteWorkoutLog(e);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(workoutError(error))));
    }
  }
}
