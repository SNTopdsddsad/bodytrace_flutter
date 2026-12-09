import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import 'workout_exercise_chart.dart';
import 'workout_exercise_editor_sheet.dart';
import 'workout_set_editor_sheet.dart';
import 'workout_widgets.dart';

class WorkoutExerciseDetailScreen extends ConsumerWidget {
  const WorkoutExerciseDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final provider = workoutDetailProvider(id);
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final busy = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => s.workoutWriteBusy || s.photoClearing,
      ),
    );
    final detailAsync = ref.watch(provider);
    final loadedExercise = detailAsync.asData?.value.exercise;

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
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  const WorkoutBackButton(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '动作走势',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  if (loadedExercise != null)
                    WorkoutTopActionPill(
                      label: '编辑动作',
                      filled: false,
                      onTap: busy
                          ? null
                          : () async {
                              final deleted = await showWorkoutExerciseEditor(
                                context,
                                exercise: loadedExercise,
                              );
                              if (deleted == true &&
                                  context.mounted &&
                                  ModalRoute.of(context)?.isCurrent == true) {
                                Navigator.pop(context);
                              }
                            },
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                RefreshIndicator(
                  color: tokens.charcoal,
                  onRefresh: () async {
                    ref.invalidate(provider);
                    await ref.read(provider.future);
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      BodyTraceTokens.pagePaddingH,
                      6,
                      BodyTraceTokens.pagePaddingH,
                      40,
                    ),
                    children: [
                      detailAsync.when(
                        skipLoadingOnRefresh: false,
                        skipLoadingOnReload: false,
                        loading: () => const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (e, _) {
                          if (e is ApiException && e.isNotFound) {
                            return PopScope<void>(
                              onPopInvokedWithResult: (popped, _) {
                                if (!popped) return;
                                ref.invalidate(workoutExercisesProvider);
                                ref.invalidate(workoutDashboardProvider);
                              },
                              child: AiryCard(
                                padding: const EdgeInsets.all(22),
                                child: Column(
                                  children: [
                                    Text(
                                      '该动作已删除',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.maybePop(context),
                                      child: const Text('动作已删除，返回训练页'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }
                          return AiryCard(
                            padding: const EdgeInsets.all(20),
                            child: Center(
                              child: TextButton(
                                onPressed: () => ref.invalidate(provider),
                                child: Text('${workoutError(e)} 点击重试'),
                              ),
                            ),
                          );
                        },
                        data: (detail) {
                          final ex = detail.exercise;
                          final s = detail.summary;
                          final todayYear = ref
                              .watch(
                                bodyTraceControllerProvider.select(
                                  (st) => st.today,
                                ),
                              )
                              .substring(0, 4);
                          String formatPeakDate(String d) =>
                              d.substring(0, 4) == todayYear
                              ? BizDate.displayMonthDay(d)
                              : '${d.substring(0, 4)}年${BizDate.displayMonthDay(d)}';
                          final noteText = ex.note?.trim() ?? '';
                          final shortNote =
                              noteText.isNotEmpty && noteText.length <= 18;
                          final bodyweightOnly = isPureBodyweightHistory(
                            detail.history,
                          );
                          ({int value, String date})? bestTotalReps;
                          ({int value, String date})? bestSingleSetReps;
                          if (bodyweightOnly) {
                            for (final e in detail.history.reversed) {
                              if (bestTotalReps == null ||
                                  e.totalReps > bestTotalReps.value) {
                                bestTotalReps = (
                                  value: e.totalReps,
                                  date: e.date,
                                );
                              }
                              final peak = maxSetReps(e.sets);
                              if (bestSingleSetReps == null ||
                                  peak > bestSingleSetReps.value) {
                                bestSingleSetReps = (value: peak, date: e.date);
                              }
                            }
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          ex.name,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleLarge,
                                        ),
                                        if (shortNote)
                                          WorkoutMicroTag(label: noteText),
                                        if (ex.status == 'archived')
                                          const WorkoutMicroTag(label: '已归档'),
                                      ],
                                    ),
                                    if (noteText.isNotEmpty && !shortNote) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        noteText,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.45,
                                          color: tokens.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              WorkoutStats(
                                [
                                  WorkoutStatItem(
                                    label: '累计训练',
                                    value: '${s.totalSessions}',
                                    suffix: ' 次',
                                  ),
                                  WorkoutStatItem(
                                    label: '累计组数',
                                    value: '${s.totalSets}',
                                    suffix: ' 组',
                                  ),
                                ],
                                align: CrossAxisAlignment.start,
                                valueFontSize: 20,
                              ),
                              const SizedBox(height: 12),
                              WorkoutStats(
                                bodyweightOnly
                                    ? [
                                        WorkoutStatItem(
                                          label: '历史最高总次数',
                                          value: bestTotalReps == null
                                              ? '—'
                                              : '${bestTotalReps.value} 次',
                                          change: bestTotalReps == null
                                              ? null
                                              : formatPeakDate(
                                                  bestTotalReps.date,
                                                ),
                                        ),
                                        WorkoutStatItem(
                                          label: '单组最多次数',
                                          value: bestSingleSetReps == null
                                              ? '—'
                                              : '${bestSingleSetReps.value} 次',
                                          change: bestSingleSetReps == null
                                              ? null
                                              : formatPeakDate(
                                                  bestSingleSetReps.date,
                                                ),
                                        ),
                                      ]
                                    : [
                                        WorkoutStatItem(
                                          label: '历史最高容量',
                                          value: s.bestVolume == null
                                              ? '—'
                                              : '${formatKg(s.bestVolume!.valueKg)} kg',
                                          change: s.bestVolume == null
                                              ? null
                                              : formatPeakDate(
                                                  s.bestVolume!.date,
                                                ),
                                        ),
                                        WorkoutStatItem(
                                          label: '历史最大重量',
                                          value: s.bestMaxWeight == null
                                              ? '—'
                                              : '${formatKg(s.bestMaxWeight!.valueKg)} kg',
                                          change: s.bestMaxWeight == null
                                              ? null
                                              : formatPeakDate(
                                                  s.bestMaxWeight!.date,
                                                ),
                                        ),
                                      ],
                                align: CrossAxisAlignment.start,
                                valueFontSize: 20,
                              ),
                              const SizedBox(height: 16),
                              WorkoutExerciseChart(history: detail.history),
                              if (detail.history.isNotEmpty) ...[
                                WorkoutSectionHeader(
                                  title: '历次记录',
                                  meta: '${detail.history.length} 次',
                                ),
                                for (final (i, e) in detail.history.indexed)
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: i == 0 ? 0 : 10,
                                    ),
                                    child: WorkoutEntryCard(
                                      e,
                                      showExerciseTitle: false,
                                      quickAddSet: busy || e.sets.length >= 30
                                          ? null
                                          : () => showWorkoutSetEditor(
                                              context,
                                              date: e.date,
                                              entry: e,
                                              appendNewSet: true,
                                            ),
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
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const WorkoutTopFadeOverlay(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
