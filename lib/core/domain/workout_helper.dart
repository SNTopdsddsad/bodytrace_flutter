import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import '../config/app_config.dart';
import '../models/workout_models.dart';

const workoutExerciseTemplates = <(String, String)>[
  ('杠铃平板卧推', '杠铃总重'),
  ('哑铃上斜卧推', '单只哑铃'),
  ('坐姿推胸机', '固定器械'),
  ('高位下拉', '固定器械'),
  ('坐姿划船', '固定器械'),
  ('杠铃划船', '杠铃总重'),
  ('杠铃深蹲', '杠铃总重'),
  ('倒蹬机', '固定器械'),
  ('罗马尼亚硬拉', '杠铃总重'),
  ('坐姿哑铃推举', '单只哑铃'),
  ('哑铃侧平举', '单只哑铃'),
  ('哑铃弯举', '单只哑铃'),
];

String? workoutNote(String? raw, int max) {
  final note = raw?.trim() ?? '';
  if (note.length > max) throw FormatException('备注最多 $max 字。');
  return note.isEmpty ? null : note;
}

class WorkoutExerciseCreatePayload {
  WorkoutExerciseCreatePayload(String name, String? note)
    : name = name.trim(),
      note = workoutNote(note, 255) {
    if (this.name.isEmpty || this.name.length > 100) {
      throw const FormatException('动作名称须为 1–100 字。');
    }
  }
  final String name;
  final String? note;
  WorkoutJson toJson(String requestId) => {
    'requestId': requestId,
    'name': name,
    'note': note,
  };
}

class WorkoutExercisePatchPayload {
  WorkoutExercisePatchPayload(WorkoutJson fields)
    : fields = Map.unmodifiable(fields) {
    if (fields.isEmpty ||
        fields.keys.any(
          (key) => !const {'name', 'note', 'status', 'sortOrder'}.contains(key),
        )) {
      throw const FormatException('请选择要更新的动作字段。');
    }
    if (fields.containsKey('name')) {
      WorkoutExerciseCreatePayload(fields['name'] as String, null);
    }
    if (fields.containsKey('note')) workoutNote(fields['note'] as String?, 255);
    if (fields.containsKey('status') &&
        !const ['active', 'archived'].contains(fields['status'])) {
      throw const FormatException('动作状态无效。');
    }
    if (fields.containsKey('sortOrder') &&
        (fields['sortOrder'] is! int ||
            (fields['sortOrder'] as int) < 0 ||
            (fields['sortOrder'] as int) > 10000)) {
      throw const FormatException('动作排序无效。');
    }
  }
  final WorkoutJson fields;
}

class WorkoutLogUpdatePayload {
  WorkoutLogUpdatePayload(List<WorkoutSet> sets, String? note)
    : sets = List.unmodifiable(sets),
      note = workoutNote(note, 300) {
    if (sets.isEmpty || sets.length > 30) {
      throw const FormatException('每次训练须记录 1–30 组。');
    }
    for (final s in sets) {
      final w = s.weightKg;
      if (!w.isFinite || w < 0.01 || w > 1000 || w != (w * 100).round() / 100) {
        throw const FormatException('重量须为 0.01–1000 kg，最多两位小数。');
      }
      if (s.reps < 1 || s.reps > 200) {
        throw const FormatException('次数须为 1–200 的整数。');
      }
    }
  }
  final List<WorkoutSet> sets;
  final String? note;
  bool matches(WorkoutLogUpdatePayload other) =>
      listEquals(sets, other.sets) && note == other.note;
  factory WorkoutLogUpdatePayload.fromEntry(WorkoutLogEntry e) =>
      WorkoutLogUpdatePayload(e.sets, e.note);
  WorkoutJson toJson() => {
    'sets': [for (final s in sets) s.toJson()],
    'note': note,
  };
}

class WorkoutLogCreatePayload {
  WorkoutLogCreatePayload(this.exerciseId, this.date, this.log) {
    if (BizDate.shift(date, 0) != date || BizDate.isFuture(date)) {
      throw const FormatException('请选择有效的非未来业务日期。');
    }
  }
  final String exerciseId, date;
  final WorkoutLogUpdatePayload log;
  WorkoutJson toJson(String requestId) => {
    'requestId': requestId,
    'log': {'exerciseId': exerciseId, 'date': date, ...log.toJson()},
  };
}

typedef WorkoutMetrics = ({
  int setCount,
  int totalReps,
  double maxWeightKg,
  double totalVolumeKg,
});
WorkoutMetrics computeWorkoutMetrics(Iterable<WorkoutSet> sets) {
  var count = 0, reps = 0, volumeCents = 0, maxCents = 0;
  for (final set in sets) {
    final cents = (set.weightKg * 100).round();
    count++;
    reps += set.reps;
    volumeCents += cents * set.reps;
    maxCents = math.max(maxCents, cents);
  }
  return (
    setCount: count,
    totalReps: reps,
    maxWeightKg: maxCents / 100,
    totalVolumeKg: volumeCents / 100,
  );
}

({String start, String end}) getWeekRange(String date) {
  final start = BizDate.shift(date, -BizDate.weekdayMonday0(date));
  return (start: start, end: BizDate.shift(start, 6));
}

String formatWeekRangeCn(String start, String end) {
  final cross = start.substring(0, 4) != end.substring(0, 4);
  String label(String date) =>
      '${cross ? '${date.substring(0, 4)}年' : ''}${BizDate.displayMonthDay(date)}';
  return '${label(start)} – ${label(end)}';
}

String formatKg(num kg) {
  final parts = kg.toStringAsFixed(2).split('.');
  final digits = parts.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  final fraction = parts.last.replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? digits : '$digits.$fraction';
}

String formatSignedKg(double value) =>
    value == 0 ? '持平' : '${value > 0 ? '+' : ''}${formatKg(value)} kg';
String formatSignedInt(int value, String unit) =>
    value == 0 ? '持平' : '${value > 0 ? '+' : ''}$value $unit';
String formatSetsCompact(List<WorkoutSet> sets) =>
    sets.map((s) => '${formatKg(s.weightKg)}×${s.reps}').join(' · ');

WorkoutComparison computeExerciseComparison(
  WorkoutMetrics current,
  WorkoutMetrics? previous,
  String? previousDate,
  double bestVolume,
  double bestWeight,
) {
  if (previous == null) return WorkoutComparison.first;
  final delta =
      ((current.totalVolumeKg - previous.totalVolumeKg) * 100).round() / 100;
  return WorkoutComparison(
    isFirstRecord: false,
    previousDate: previousDate,
    previousVolumeKg: previous.totalVolumeKg,
    previousMaxWeightKg: previous.maxWeightKg,
    previousTotalReps: previous.totalReps,
    previousSetCount: previous.setCount,
    volumeDeltaKg: delta,
    volumeDeltaPct: previous.totalVolumeKg == 0
        ? null
        : (delta / previous.totalVolumeKg * 1000 + 0.5).floor() / 10,
    maxWeightDeltaKg:
        ((current.maxWeightKg - previous.maxWeightKg) * 100).round() / 100,
    repsDelta: current.totalReps - previous.totalReps,
    setCountDelta: current.setCount - previous.setCount,
    isVolumePr: current.totalVolumeKg > bestVolume,
    isMaxWeightPr: current.maxWeightKg > bestWeight,
  );
}

WorkoutWeekSummary summarizeWorkoutWeek(
  String start,
  List<WorkoutLogEntry> entries,
) => WorkoutWeekSummary(
  weekStart: start,
  weekEnd: BizDate.shift(start, 6),
  trainingDays: entries.map((e) => e.date).toSet().length,
  exerciseCheckins: entries.length,
  totalSets: entries.fold(0, (v, e) => v + e.setCount),
  totalVolumeKg:
      entries.fold<int>(0, (v, e) => v + (e.totalVolumeKg * 100).round()) / 100,
  prCount: entries
      .where((e) => e.comparison.isVolumePr || e.comparison.isMaxWeightPr)
      .length,
);
