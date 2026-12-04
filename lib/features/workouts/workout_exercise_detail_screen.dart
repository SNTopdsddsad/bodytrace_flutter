import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import 'workout_exercise_chart.dart';
import 'workout_set_editor_sheet.dart';
import 'workout_exercise_editor_sheet.dart';
import 'workout_widgets.dart';

class WorkoutExerciseDetailScreen extends ConsumerWidget {
  const WorkoutExerciseDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = workoutDetailProvider(id),
        ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final busy = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => s.workoutWriteBusy || s.photoClearing,
      ),
    );
    return AmbientScaffold(
      wash: AmbientWash.sage,
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              const BackButton(),
              Text('动作走势', style: Theme.of(context).textTheme.headlineMedium),
            ],
          ),
          ref
              .watch(provider)
              .when(
                skipLoadingOnRefresh: false,
                skipLoadingOnReload: false,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) {
                  if (e is ApiException && e.isNotFound) {
                    return PopScope<void>(
                      onPopInvokedWithResult: (popped, _) {
                        if (!popped) return;
                        ref.invalidate(workoutExercisesProvider);
                        ref.invalidate(workoutDashboardProvider);
                      },
                      child: TextButton(
                        onPressed: () => Navigator.maybePop(context),
                        child: const Text('动作已删除，返回训练页'),
                      ),
                    );
                  }
                  return TextButton(
                    onPressed: () => ref.invalidate(provider),
                    child: Text('${workoutError(e)} 点击重试'),
                  );
                },
                data: (detail) {
                  final ex = detail.exercise, s = detail.summary;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          ex.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        subtitle: ex.note == null ? null : Text(ex.note!),
                        trailing: TextButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  final deleted =
                                      await showWorkoutExerciseEditor(
                                        context,
                                        exercise: ex,
                                      );
                                  if (deleted == true &&
                                      context.mounted &&
                                      ModalRoute.of(context)?.isCurrent ==
                                          true) {
                                    Navigator.pop(context);
                                  }
                                },
                          child: const Text('编辑动作'),
                        ),
                      ),
                      WorkoutStats([
                        ('累计训练', '${s.totalSessions} 次', null),
                        ('累计组数', '${s.totalSets}', null),
                      ]),
                      const SizedBox(height: 10),
                      WorkoutStats([
                        (
                          '最高容量',
                          s.bestVolume == null
                              ? '—'
                              : '${formatKg(s.bestVolume!.valueKg)} kg',
                          s.bestVolume?.date,
                        ),
                        (
                          '最大重量',
                          s.bestMaxWeight == null
                              ? '—'
                              : '${formatKg(s.bestMaxWeight!.valueKg)} kg',
                          s.bestMaxWeight?.date,
                        ),
                      ]),
                      const SizedBox(height: 16),
                      WorkoutExerciseChart(history: detail.history),
                      for (final e in detail.history)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: WorkoutEntryCard(
                            e,
                            edit: busy
                                ? null
                                : () => showWorkoutSetEditor(
                                    context,
                                    date: e.date,
                                    entry: e,
                                  ),
                            remove: busy
                                ? null
                                : () => undoWorkout(context, ctrl, e),
                          ),
                        ),
                    ],
                  );
                },
              ),
        ],
      ),
    );
  }
}
