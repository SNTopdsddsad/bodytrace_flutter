import 'dart:convert';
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
  ('引体向上', '自重'),
  ('俯卧撑', '自重'),
  ('双杠臂屈伸', '自重'),
  ('悬垂举腿', '自重'),
];

enum WorkoutSplitFilter {
  all('全部'),
  push('推'),
  pull('拉'),
  legs('腿'),
  core('核心'),
  bodyweight('自重');

  const WorkoutSplitFilter(this.label);

  final String label;

  String get key => name;

  static const List<WorkoutSplitFilter> assignable = [
    push,
    pull,
    legs,
    core,
    bodyweight,
  ];
}

WorkoutSplitFilter? workoutSplitFromKey(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  for (final split in WorkoutSplitFilter.assignable) {
    if (split.key == raw) return split;
  }
  return null;
}

bool _containsAny(String source, List<String> keywords) {
  for (final keyword in keywords) {
    if (source.contains(keyword)) return true;
  }
  return false;
}

/// Automatically infers training split tags from exercise name and note so
/// users get immediate Push / Pull / Legs / Core / Bodyweight filtering without
/// requiring backend schema changes.
Set<WorkoutSplitFilter> inferWorkoutSplits(WorkoutExercise exercise) {
  final text = '${exercise.name} ${exercise.note ?? ''}'.toLowerCase();
  final result = <WorkoutSplitFilter>{};

  final isRdlOrStiffLeg = _containsAny(text, const [
    '罗马尼亚硬拉',
    '直腿硬拉',
    'rdl',
    'romanian',
  ]);
  final isLegRaise = _containsAny(text, const [
    '举腿',
    '抬腿',
    'leg raise',
  ]);
  final isLegCurl = _containsAny(text, const [
    '腿弯举',
    '勾腿',
    'leg curl',
  ]);
  final isReverseFly = _containsAny(text, const [
    '反向飞鸟',
    '俯身飞鸟',
    '后束飞鸟',
    '蝴蝶机反向',
    'reverse fly',
    'rear delt',
  ]);

  if (isRdlOrStiffLeg ||
      isLegCurl ||
      _containsAny(text, const [
        '深蹲',
        '倒蹬',
        '腿举',
        '腿屈伸',
        '箭步蹲',
        '保加利亚',
        '臀推',
        '提踵',
        '大腿',
        '小腿',
        '臀',
        'squat',
        'lunge',
        'leg press',
        'leg extension',
        'hip thrust',
        'calf',
      ]) ||
      (!isLegRaise && _containsAny(text, const ['腿', 'leg ']))) {
    result.add(WorkoutSplitFilter.legs);
  }
  if (_containsAny(text, const [
        '卧推',
        '推胸',
        '夹胸',
        '推举',
        '侧平举',
        '前平举',
        '三头',
        '臂屈伸',
        '下压',
        '双杠',
        '俯卧撑',
        '胸',
        '肩',
        'bench',
        'press',
        'push',
        'dip',
        'tricep',
      ]) ||
      (!isReverseFly && _containsAny(text, const ['飞鸟', 'fly']))) {
    result.add(WorkoutSplitFilter.push);
  }
  if (isReverseFly ||
      _containsAny(text, const [
        '下拉',
        '划船',
        '引体',
        '面拉',
        '二头',
        '耸肩',
        '背',
        '斜方',
        'pull',
        'row',
        'lat',
        'chin',
      ]) ||
      (!isLegCurl && _containsAny(text, const ['弯举', 'curl'])) ||
      (!isRdlOrStiffLeg && _containsAny(text, const ['硬拉', 'deadlift']))) {
    result.add(WorkoutSplitFilter.pull);
  }
  if (isLegRaise ||
      _containsAny(text, const [
        '卷腹',
        '平板支撑',
        '健腹轮',
        '转体',
        '死虫',
        '核心',
        '腹',
        'plank',
        'crunch',
        'core',
        'abs',
      ]) ||
      RegExp(r'\bab\b').hasMatch(text)) {
    result.add(WorkoutSplitFilter.core);
  }
  if (_containsAny(text, const [
    '自重',
    '徒手',
    '引体',
    '俯卧撑',
    '双杠臂屈伸',
    '卷腹',
    '平板支撑',
    '悬垂举腿',
    '波比',
    '深蹲跳',
    'bodyweight',
    'pull-up',
    'pullup',
    'push-up',
    'pushup',
    'plank',
  ])) {
    result.add(WorkoutSplitFilter.bodyweight);
  }
  return result;
}

bool isBodyweightExerciseHint(WorkoutExercise exercise) =>
    inferWorkoutSplits(exercise).contains(WorkoutSplitFilter.bodyweight);

bool matchesWorkoutSplit(
  WorkoutExercise exercise,
  WorkoutSplitFilter filter, {
  WorkoutSplitFilter? customSplit,
}) {
  if (filter == WorkoutSplitFilter.all) return true;
  if (customSplit != null) {
    if (customSplit == filter) return true;
    if (filter == WorkoutSplitFilter.bodyweight &&
        isBodyweightExerciseHint(exercise)) {
      return true;
    }
    return false;
  }
  return inferWorkoutSplits(exercise).contains(filter);
}

Map<String, WorkoutSplitFilter> decodeWorkoutSplits(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final map = <String, WorkoutSplitFilter>{};
    for (final entry in decoded.entries) {
      final split = workoutSplitFromKey(entry.value?.toString());
      if (entry.key is String && split != null) {
        map[entry.key as String] = split;
      }
    }
    return Map.unmodifiable(map);
  } catch (_) {
    return const {};
  }
}

String encodeWorkoutSplits(Map<String, WorkoutSplitFilter> map) => jsonEncode({
  for (final entry in map.entries) entry.key: entry.value.key,
});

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
    : sets = List.unmodifiable([
        for (final s in sets)
          WorkoutSet(weightKg: s.weightKg == 0 ? 0.0 : s.weightKg, reps: s.reps),
      ]),
      note = workoutNote(note, 300) {
    if (sets.isEmpty || sets.length > 30) {
      throw const FormatException('每次训练须记录 1–30 组。');
    }
    for (final s in this.sets) {
      final w = s.weightKg;
      if (!w.isFinite || w < 0 || w > 1000 || w != (w * 100).round() / 100) {
        throw const FormatException('重量须为 0–1000 kg，最多两位小数。');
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
bool isBodyweightSet(WorkoutSet set) => set.weightKg == 0;

bool isPureBodyweightSets(Iterable<WorkoutSet> sets) {
  var any = false;
  for (final s in sets) {
    any = true;
    if (s.weightKg > 0) return false;
  }
  return any;
}

bool isPureBodyweightEntry(WorkoutLogEntry entry) =>
    entry.totalVolumeKg == 0 && entry.maxWeightKg == 0;

bool isPureBodyweightHistory(Iterable<WorkoutLogEntry> history) {
  var any = false;
  for (final entry in history) {
    any = true;
    if (!isPureBodyweightEntry(entry)) return false;
  }
  return any;
}

int maxSetReps(Iterable<WorkoutSet> sets) {
  var peak = 0;
  for (final s in sets) {
    if (s.reps > peak) peak = s.reps;
  }
  return peak;
}

String formatSetLabel(WorkoutSet set) =>
    set.weightKg == 0 ? '自重×${set.reps}' : '${formatKg(set.weightKg)}×${set.reps}';

String formatSetsCompact(List<WorkoutSet> sets) =>
    sets.map(formatSetLabel).join(' · ');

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
