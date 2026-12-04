import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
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
    for (final w in [0.0, -1.0, 1000.01, 1.234, double.nan, double.infinity]) {
      expect(
        () => WorkoutLogUpdatePayload([WorkoutSet(weightKg: w, reps: 1)], null),
        throwsFormatException,
      );
    }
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
    expect(workoutExerciseTemplates.map((p) => p.$1).toSet().length, 12);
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
