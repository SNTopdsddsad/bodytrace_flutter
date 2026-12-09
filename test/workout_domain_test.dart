import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/features/workouts/workout_rest_timer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('逐组容量与两位小数、上下限和报文', () {
    const sets = [
      WorkoutSet(weightKg: 62.5, reps: 8),
      WorkoutSet(weightKg: 62.5, reps: 8),
      WorkoutSet(weightKg: 60, reps: 8),
    ];
    expect(computeWorkoutMetrics(sets), (
      setCount: 3,
      totalReps: 24,
      maxWeightKg: 62.5,
      totalVolumeKg: 1480.0,
    ));
    expect(formatKg(1480.25), '1,480.25');
    expect(WorkoutLogUpdatePayload(sets, '  ').toJson(), {
      'sets': sets.map((s) => s.toJson()).toList(),
      'note': null,
    });
    for (final w in [-0.01, -1.0, 1000.01, 1.234, double.nan, double.infinity]) {
      expect(
        () => WorkoutLogUpdatePayload([WorkoutSet(weightKg: w, reps: 1)], null),
        throwsFormatException,
      );
    }
    expect(
      WorkoutLogUpdatePayload([
        const WorkoutSet(weightKg: 0, reps: 10),
      ], null).sets.single.weightKg,
      0.0,
    );
    expect(
      WorkoutLogUpdatePayload([
        const WorkoutSet(weightKg: -0.0, reps: 10),
      ], null).sets.single.weightKg.isNegative,
      isFalse,
    );
    for (final r in [0, 201]) {
      expect(
        () => WorkoutLogUpdatePayload([WorkoutSet(weightKg: 1, reps: r)], null),
        throwsFormatException,
      );
    }
    expect(() => WorkoutLogUpdatePayload([], null), throwsFormatException);
    expect(
      () => WorkoutLogUpdatePayload(List.filled(31, sets.first), null),
      throwsFormatException,
    );
    expect(
      WorkoutLogUpdatePayload(
        List.filled(30, const WorkoutSet(weightKg: 1000, reps: 200)),
        null,
      ).sets.length,
      30,
    );
    expect(workoutExerciseTemplates.map((p) => p.$1).toSet().length, 16);
    expect(
      workoutExerciseTemplates.any((p) => p.$1 == '引体向上' && p.$2 == '自重'),
      isTrue,
    );
  });
  test('0 kg 自重格式化、纯自重对比防除零与肌群分化推导', () {
    const bwSets = [
      WorkoutSet(weightKg: 0, reps: 10),
      WorkoutSet(weightKg: 0, reps: 12),
      WorkoutSet(weightKg: 0, reps: 8),
    ];
    expect(formatSetsCompact(bwSets), '自重×10 · 自重×12 · 自重×8');
    expect(
      formatSetsCompact(const [
        WorkoutSet(weightKg: 0, reps: 12),
        WorkoutSet(weightKg: 10, reps: 8),
      ]),
      '自重×12 · 10×8',
    );
    expect(isPureBodyweightSets(bwSets), isTrue);
    expect(maxSetReps(bwSets), 12);

    final prevMetrics = computeWorkoutMetrics(const [
      WorkoutSet(weightKg: 0, reps: 8),
      WorkoutSet(weightKg: 0, reps: 8),
    ]);
    final currMetrics = computeWorkoutMetrics(bwSets);
    final cmp = computeExerciseComparison(
      currMetrics,
      prevMetrics,
      '2026-12-01',
      0,
      0,
    );
    expect(cmp.volumeDeltaKg, 0.0);
    expect(cmp.volumeDeltaPct, isNull);
    expect(cmp.repsDelta, 14);
    expect(cmp.isVolumePr, isFalse);
    expect(cmp.isMaxWeightPr, isFalse);

    WorkoutExercise ex(String name, [String? note]) => WorkoutExercise(
      id: name,
      name: name,
      note: note,
      status: 'active',
      sortOrder: 0,
      createdAt: '2026-12-01T00:00:00Z',
      updatedAt: '2026-12-01T00:00:00Z',
    );

    expect(inferWorkoutSplits(ex('杠铃平板卧推', '杠铃总重')), contains(WorkoutSplitFilter.push));
    expect(inferWorkoutSplits(ex('高位下拉', '固定器械')), contains(WorkoutSplitFilter.pull));
    expect(inferWorkoutSplits(ex('罗马尼亚硬拉', '杠铃总重')), {WorkoutSplitFilter.legs});
    expect(
      inferWorkoutSplits(ex('引体向上', '自重')),
      containsAll([WorkoutSplitFilter.pull, WorkoutSplitFilter.bodyweight]),
    );
    expect(inferWorkoutSplits(ex('悬垂举腿', '自重')), {
      WorkoutSplitFilter.core,
      WorkoutSplitFilter.bodyweight,
    });
    expect(inferWorkoutSplits(ex('坐姿腿弯举', '固定器械')), {
      WorkoutSplitFilter.legs,
    });
    expect(inferWorkoutSplits(ex('反向飞鸟', '固定器械')), {
      WorkoutSplitFilter.pull,
    });
    expect(inferWorkoutSplits(ex('绳索三头下压', '固定器械')), {
      WorkoutSplitFilter.push,
    });
    expect(inferWorkoutSplits(ex('Weighted Abs', null)), {
      WorkoutSplitFilter.core,
    });

    final encoded = encodeWorkoutSplits(const {'e1': WorkoutSplitFilter.legs});
    expect(decodeWorkoutSplits(encoded), {'e1': WorkoutSplitFilter.legs});
    expect(
      matchesWorkoutSplit(
        ex('自定义动作'),
        WorkoutSplitFilter.legs,
        customSplit: WorkoutSplitFilter.legs,
      ),
      isTrue,
    );
  });
  test('组间休息计时器支持启动、暂停、+15s、归零回调与重置', () {
    var now = DateTime(2026, 12, 9, 10, 0, 0);
    var finishedCount = 0;
    final timer = WorkoutRestTimerNotifier(
      now: () => now,
      onFinished: () => finishedCount++,
    );
    addTearDown(timer.dispose);

    timer.selectPreset(60);
    expect(timer.state.running, isTrue);
    expect(timer.state.remainingSeconds, 60);
    expect(formatRestCountdown(timer.state.remainingSeconds), '01:00');

    now = now.add(const Duration(seconds: 20));
    timer.sync();
    expect(timer.state.remainingSeconds, 40);

    timer.addSeconds(15);
    expect(timer.state.remainingSeconds, 55);

    timer.pause();
    expect(timer.state.running, isFalse);
    now = now.add(const Duration(seconds: 30));
    timer.sync();
    expect(timer.state.remainingSeconds, 55);

    timer.resume();
    now = now.add(const Duration(seconds: 56));
    timer.sync();
    expect(timer.state.running, isFalse);
    expect(timer.state.finished, isTrue);
    expect(timer.state.remainingSeconds, 0);
    expect(finishedCount, 1);

    timer.reset(hidePanel: true);
    expect(timer.state.isActive, isFalse);
    expect(timer.state.panelVisible, isFalse);
  });
  test('跨年自然周、窗口外峰值与平纪录', () {
    expect(getWeekRange('2026-01-01'), (
      start: '2025-12-29',
      end: '2026-01-04',
    ));
    expect(
      formatWeekRangeCn('2025-12-29', '2026-01-04'),
      '2025年12月29日 – 2026年1月4日',
    );
    final current = computeWorkoutMetrics([
          const WorkoutSet(weightKg: 55, reps: 8),
        ]),
        previous = computeWorkoutMetrics([
          const WorkoutSet(weightKg: 50, reps: 8),
        ]);
    final first = computeExerciseComparison(previous, null, null, 0, 0);
    expect(first.isFirstRecord, true);
    expect(first.isVolumePr, false);
    final c = computeExerciseComparison(
      current,
      previous,
      '2026-01-01',
      440,
      50,
    );
    expect(
      (c.volumeDeltaKg, c.volumeDeltaPct, c.isVolumePr, c.isMaxWeightPr),
      (40.0, 10.0, false, true),
    );
    expect(() => WorkoutExercisePatchPayload({}), throwsFormatException);
  });
}
