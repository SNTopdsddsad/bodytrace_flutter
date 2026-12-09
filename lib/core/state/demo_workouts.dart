/// 演示模式（Demo Mode）内存训练仓储：模拟动作库排序/归档、打卡乐观锁 `version` 与周容量复盘对比。
///
/// 完整对齐后端 `POST/PATCH/DELETE /api/v1/workouts/**` 的同日去重（409）、版本号校验与历史最佳纪录统计。
part of 'app_state.dart';

/// 演示模式下单条训练打卡的内部可变存储行（带乐观锁 `version` 与软删除标记）。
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

/// 离线演示模式下的内存训练动作库与打卡日志模拟器。
class _DemoWorkouts {
  final exercises = <String, WorkoutExercise>{};
  final logs = <String, _DemoWorkoutLog>{};

  /// 基于业务今日 [today] 播种预设训练动作与跨周进步曲线样例日志。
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

  /// 按启用状态优先、其次按自定义 `sortOrder` 返回有序训练动作列表。
  List<WorkoutExercise> get ordered => exercises.values.toList()
    ..sort((a, b) {
      final status = a.status.compareTo(b.status);
      return status == 0 ? a.sortOrder.compareTo(b.sortOrder) : status;
    });

  /// 在内存动作库中新建单个训练动作并分配递增排序号。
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

  /// 更新指定训练动作的名称、备注、归档状态或排序号。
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

  /// 按传入的动作 ID 顺序重排 `sortOrder`，未包含的动作追加在末尾。
  void reorder(List<String> ids) {
    final all = [
      ...ids,
      ...ordered.map((e) => e.id).where((id) => !ids.contains(id)),
    ];
    for (final (i, id) in all.indexed) {
      patchExercise(id, {'sortOrder': i});
    }
  }

  /// 创建单日动作打卡记录；若同动作同日已存在有效记录则抛出 409 冲突。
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

  /// 校验指定打卡记录存在且 `version` 一致，否则抛出 404 或 409 乐观锁异常。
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

  /// 修改打卡组数与备注并递增 `version`（支持完全相同载荷的幂等重放）。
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

  /// 软删除指定版本的训练打卡记录（支持重复删除同一紧邻版本的幂等重放）。
  void deleteLog(String id, int version) {
    final previous = logs[id];
    if (previous != null &&
        previous.deleted &&
        previous.version == version + 1) {
      return;
    }
    final row = _atVersion(id, version);
    row.deleted = true;
    row.version++;
  }

  /// 按时间升序遍历全部有效打卡并逐条计算同动作上次表现对比与个人最佳突破（PR）。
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

  /// 构建指定日期与周起始日的演示训练仪表盘（含上次组数提示、近 15 天热力与周环比复盘）。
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

  /// 构建单个训练动作的历史训练总览、单次最佳容量/最大重量及倒序历史日志。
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
