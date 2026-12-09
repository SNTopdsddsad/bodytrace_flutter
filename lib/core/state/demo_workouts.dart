part of 'app_state.dart';

class _DemoWorkoutLog {
  _DemoWorkoutLog(
    this.id,
    this.series,
    this.snapshotName,
    this.date,
    this.value,
    this.created,
  );
  final String id, series, snapshotName, date, created;
  WorkoutLogUpdatePayload value;
  int version = 1;
  bool deleted = false;
}

class _DemoWorkouts {
  final exercises = <String, WorkoutExercise>{};
  final logs = <String, _DemoWorkoutLog>{};
  void seed(String today) {
    exercises.clear();
    logs.clear();
    for (final (name, note) in workoutExerciseTemplates.take(5)) {
      final id = 'demo-ex-${exercises.length}';
      createExercise(id, WorkoutExerciseCreatePayload(name, note));
    }
    createExercise('demo-ex-5', WorkoutExerciseCreatePayload('引体向上', '自重'));
    final monday = getWeekRange(today).start;
    for (final (offset, index, weight) in [
      (-7, 0, 50.0),
      (-6, 1, 20.0),
      (-5, 2, 30.0),
      (-3, 0, 55.0),
      (-2, 3, 25.0),
      (0, 0, 60.0),
      (0, 1, 22.5),
    ]) {
      final day = BizDate.shift(monday, offset);
      createLog(
        'demo-log-${logs.length}',
        WorkoutLogCreatePayload(
          'demo-ex-$index',
          day,
          WorkoutLogUpdatePayload([
            WorkoutSet(weightKg: weight, reps: 8),
          ], null),
        ),
      );
    }
  }

  List<WorkoutExercise> get ordered => exercises.values.toList()
    ..sort((a, b) {
      final status = a.status.compareTo(b.status);
      return status == 0 ? a.sortOrder.compareTo(b.sortOrder) : status;
    });
  WorkoutExercise createExercise(String id, WorkoutExerciseCreatePayload p) {
    final now = DateTime.now().toUtc().toIso8601String();
    return exercises[id] = WorkoutExercise(
      id: id,
      name: p.name,
      note: p.note,
      status: 'active',
      sortOrder:
          exercises.values.fold(
            -1,
            (int a, e) => a > e.sortOrder ? a : e.sortOrder,
          ) +
          1,
      createdAt: now,
      updatedAt: now,
    );
  }

  WorkoutExercise patchExercise(String id, WorkoutJson p) {
    final e = exercises[id];
    if (e == null) throw const ApiException(statusCode: 404, message: '动作不存在。');
    return exercises[id] = WorkoutExercise(
      id: id,
      name: p['name'] ?? e.name,
      note: p.containsKey('note') ? p['note'] : e.note,
      status: p['status'] ?? e.status,
      sortOrder: p['sortOrder'] ?? e.sortOrder,
      createdAt: e.createdAt,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
  }

  void reorder(List<String> ids) {
    final all = [
      ...ids,
      ...ordered.map((e) => e.id).where((id) => !ids.contains(id)),
    ];
    for (final (i, id) in all.indexed) {
      patchExercise(id, {'sortOrder': i});
    }
  }

  WorkoutLogEntry createLog(String id, WorkoutLogCreatePayload p) {
    final ex = exercises[p.exerciseId];
    if (ex == null) {
      throw const ApiException(statusCode: 404, message: '动作不存在。');
    }
    if (logs.values.any(
      (l) => !l.deleted && l.series == ex.id && l.date == p.date,
    )) {
      throw const ApiException(statusCode: 409, message: '该动作当天已打卡，请直接编辑当天记录。');
    }
    logs[id] = _DemoWorkoutLog(
      id,
      ex.id,
      ex.name,
      p.date,
      p.log,
      DateTime.now().toUtc().toIso8601String(),
    );
    return entries().firstWhere((e) => e.id == id);
  }

  _DemoWorkoutLog _atVersion(String id, int version) {
    final row = logs[id];
    if (row == null || row.deleted) {
      throw const ApiException(statusCode: 404, message: '记录已删除。');
    }
    if (row.version != version) {
      throw const ApiException(statusCode: 409, message: '这条记录已在别处更新。');
    }
    return row;
  }

  WorkoutLogEntry patchLog(
    String id,
    int version,
    WorkoutLogUpdatePayload value,
  ) {
    final previous = logs[id];
    if (previous != null &&
        !previous.deleted &&
        previous.version == version + 1 &&
        previous.value.matches(value)) {
      return entries().firstWhere((e) => e.id == id);
    }
    final row = _atVersion(id, version);
    row.value = value;
    row.version++;
    return entries().firstWhere((e) => e.id == id);
  }

  void deleteLog(String id, int version) {
    final previous = logs[id];
    if (previous != null && previous.deleted && previous.version == version + 1) {
      return;
    }
    final row = _atVersion(id, version);
    row.deleted = true;
    row.version++;
  }

  List<WorkoutLogEntry> entries() {
    final rows = logs.values.where((row) => !row.deleted).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final previous =
        <
          String,
          ({
            String date,
            WorkoutMetrics metrics,
            double bestVol,
            double bestWeight,
          })
        >{};
    final result = <WorkoutLogEntry>[];
    for (final row in rows) {
      final metrics = computeWorkoutMetrics(row.value.sets),
          prev = previous[row.series],
          ex = exercises[row.series];
      final cmp = computeExerciseComparison(
        metrics,
        prev?.metrics,
        prev?.date,
        prev?.bestVol ?? 0,
        prev?.bestWeight ?? 0,
      );
      previous[row.series] = (
        date: row.date,
        metrics: metrics,
        bestVol: math.max(prev?.bestVol ?? 0, metrics.totalVolumeKg),
        bestWeight: math.max(prev?.bestWeight ?? 0, metrics.maxWeightKg),
      );
      result.add(
        WorkoutLogEntry(
          id: row.id,
          exerciseId: ex?.id,
          exerciseName: ex?.name ?? row.snapshotName,
          exerciseArchived: ex?.status == 'archived',
          date: row.date,
          timeZone: 'Asia/Shanghai',
          sets: row.value.sets,
          setCount: metrics.setCount,
          totalReps: metrics.totalReps,
          maxWeightKg: metrics.maxWeightKg,
          totalVolumeKg: metrics.totalVolumeKg,
          note: row.value.note,
          version: row.version,
          createdAt: row.created,
          updatedAt: row.created,
          comparison: cmp,
        ),
      );
    }
    return result;
  }

  WorkoutDashboard dashboard(String date, String week, String today) {
    final all = entries(),
        start = getWeekRange(week).start,
        prior = BizDate.shift(start, -7);
    final items = ordered, rank = {for (final (i, e) in items.indexed) e.id: i};
    List<WorkoutLogEntry> between(String first, String last) {
      final result = all
          .where(
            (e) => e.date.compareTo(first) >= 0 && e.date.compareTo(last) <= 0,
          )
          .toList();
      result.sort((a, b) {
        final day = b.date.compareTo(a.date);
        return day != 0
            ? day
            : (rank[a.exerciseId] ?? 99999).compareTo(
                rank[b.exerciseId] ?? 99999,
              );
      });
      return result;
    }

    final selected = between(start, BizDate.shift(start, 6));
    final hints = <String, WorkoutPreviousHint>{};
    for (final e in all) {
      if (e.exerciseId != null && e.date.compareTo(date) < 0) {
        hints[e.exerciseId!] = WorkoutPreviousHint(
          logId: e.id,
          date: e.date,
          sets: e.sets,
          setCount: e.setCount,
          totalReps: e.totalReps,
          maxWeightKg: e.maxWeightKg,
          totalVolumeKg: e.totalVolumeKg,
        );
      }
    }
    final recent = <WorkoutRecentDay>[];
    for (final d in windowDates(today, 15)) {
      final day = summarizeWorkoutWeek(d, between(d, d));
      recent.add(
        WorkoutRecentDay(
          date: d,
          exerciseCount: day.exerciseCheckins,
          totalSets: day.totalSets,
          totalVolumeKg: day.totalVolumeKg,
        ),
      );
    }
    return WorkoutDashboard(
      date: date,
      today: today,
      timeZone: 'Asia/Shanghai',
      exercises: items,
      dayLogs: between(date, date),
      previousByExercise: hints,
      recentDays: recent,
      weekReview: WorkoutWeekReview(
        weekStart: start,
        weekEnd: BizDate.shift(start, 6),
        previousWeekStart: prior,
        previousWeekEnd: BizDate.shift(start, -1),
        current: summarizeWorkoutWeek(start, selected),
        previous: summarizeWorkoutWeek(
          prior,
          between(prior, BizDate.shift(start, -1)),
        ),
        entries: selected,
      ),
    );
  }

  WorkoutExerciseDetail detail(String id) {
    final ex = exercises[id];
    if (ex == null) {
      throw const ApiException(statusCode: 404, message: '动作已删除。');
    }
    final all = entries().where((e) => e.exerciseId == id).toList();
    WorkoutBestRecord? best(double Function(WorkoutLogEntry) metric) {
      WorkoutBestRecord? record;
      for (final e in all) {
        final value = metric(e);
        if (record == null || value > record.valueKg) {
          record = WorkoutBestRecord(valueKg: value, date: e.date, logId: e.id);
        }
      }
      return record;
    }

    return WorkoutExerciseDetail(
      exercise: ex,
      summary: WorkoutDetailSummary(
        totalSessions: all.length,
        totalSets: all.fold(0, (n, e) => n + e.setCount),
        bestVolume: best((e) => e.totalVolumeKg),
        bestMaxWeight: best((e) => e.maxWeightKg),
        latestComparison: all.lastOrNull?.comparison,
      ),
      history: all.reversed.toList(),
    );
  }
}
