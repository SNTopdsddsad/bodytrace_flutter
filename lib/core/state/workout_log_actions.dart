/// 训练组数打卡记录的新增、幂等重试三路归并（Sets / Note 独立合并）、409 冲突核对与删除动作。
///
/// 针对弱网丢包后的打卡重试，分别对 `sets` 与 `note` 做独立三路比较：
/// 若远端其他设备仅修改了备注而本地修改了组数，可自动无损合并；真冲突时抛出 [WorkoutLogConflict]。
part of 'app_state.dart';

/// 单日单动作未确认打卡草稿及上次未知 PATCH 的版本与载荷记录。
class _PendingWorkoutLog {
  _PendingWorkoutLog(this.id, this.original) : draft = original;

  final String id;
  final WorkoutLogUpdatePayload original;
  WorkoutLogUpdatePayload draft;
  ({int version, WorkoutLogUpdatePayload sent, WorkoutLogUpdatePayload draft})?
  lastPatch;
  String? rejection;
}

/// 训练打卡遭遇同日已存在记录或乐观锁 `version` 冲突（HTTP 409/404）时抛出的对账异常。
class WorkoutLogConflict extends ApiException {
  WorkoutLogConflict(String message, this.current)
    : super(statusCode: 409, message: message);

  /// 从服务端拉取到的最新打卡记录（若记录已被删除则为 `null`）。
  final WorkoutLogEntry? current;
}

/// 判断训练 API 异常是否属于网络超时、断连或 5xx 等服务端执行结果未知的错误。
bool _unknownWorkoutResult(ApiException e) =>
    e.statusCode == null || e.statusCode == 408 || e.statusCode! >= 500;

/// 训练组数打卡草稿记忆、创建合并、冲突更新与删除扩展动作。
extension WorkoutLogActions on BodyTraceController {
  /// 读取指定 `(动作ID, 日期)` 挂起的未确认打卡草稿。
  WorkoutLogUpdatePayload? pendingWorkoutDraft(
    String exerciseId,
    String date,
  ) => _pendingWorkoutLogs[(exerciseId, date)]?.draft;

  /// 更新指定 `(动作ID, 日期)` 挂起的打卡草稿内容，并在内容变化时递增 `workoutDraftRevision`。
  void rememberWorkoutDraft(
    String exerciseId,
    String date,
    WorkoutLogUpdatePayload value,
  ) {
    final pending = _pendingWorkoutLogs[(exerciseId, date)];
    if (pending == null || pending.draft.matches(value)) return;
    pending.draft = value;
    _data = _data.copyWith(
      workoutDraftRevision: _data.workoutDraftRevision + 1,
    );
  }

  /// 放弃本地未确认的训练打卡草稿并递增 `workoutDraftRevision` 触发监听者立即消退「核对」态。
  void discardWorkoutDraft(String exerciseId, String date) {
    _pendingWorkoutLogs.remove((exerciseId, date));
    _data = _data.copyWith(
      workoutDraftRevision: _data.workoutDraftRevision + 1,
    );
  }

  /// 携带当前 `version` 向服务端或演示仓储提交训练打卡修改。
  Future<WorkoutLogEntry> _patchWorkout(
    WorkoutLogEntry entry,
    WorkoutLogUpdatePayload value,
  ) async => _data.isDemo
      ? _demoWorkouts.patchLog(entry.id, entry.version, value)
      : _repo.patchWorkoutLog(entry.id, entry.version, value);

  /// 拉取指定日期的训练面板并按 `logId` 或 `exerciseId` 查找服务端最新打卡记录。
  Future<WorkoutLogEntry?> _findWorkout(
    String date, {
    String? exerciseId,
    String? logId,
  }) async {
    final day = await loadWorkoutDashboard(date, getWeekRange(date).start);
    return day.dayLogs
        .where(
          (e) => logId != null ? e.id == logId : e.exerciseId == exerciseId,
        )
        .firstOrNull;
  }

  /// 创建当日训练打卡记录：支持幂等 `requestId` 重试、组数与备注独立三路合并及冲突核对后覆盖。
  Future<WorkoutLogEntry> createWorkoutLog(
    String exerciseId,
    String date,
    WorkoutLogUpdatePayload desired, {
    WorkoutLogEntry? reviewed,
  }) => _workoutWrite((epoch) async {
    final key = (exerciseId, date);
    if (reviewed != null &&
        (!_pendingWorkoutLogs.containsKey(key) ||
            reviewed.date != date ||
            (reviewed.exerciseId != null &&
                reviewed.exerciseId != exerciseId))) {
      throw const ApiException(message: '请重新打开当前打卡记录核对。');
    }
    final p = _pendingWorkoutLogs[key] ??= _PendingWorkoutLog(
      _repo.newRequestId(),
      desired,
    );
    p.draft = desired;
    if (p.rejection != null && reviewed == null) {
      throw WorkoutLogConflict(
        p.rejection!,
        await _findWorkout(date, exerciseId: exerciseId),
      );
    }
    final payload = WorkoutLogCreatePayload(exerciseId, date, p.original);
    late WorkoutLogEntry row;
    try {
      row =
          reviewed ??
          (_data.isDemo
              ? _demoWorkouts.createLog(p.id, payload)
              : await _repo.createWorkoutLog(payload, p.id));
    } on ApiException catch (e) {
      _checkWorkoutSession(epoch);
      if (e.statusCode == 409) {
        p.rejection = e.message;
        throw WorkoutLogConflict(
          e.message,
          await _findWorkout(date, exerciseId: exerciseId),
        );
      }
      if (!_unknownWorkoutResult(e)) _pendingWorkoutLogs.remove(key);
      rethrow;
    }
    _checkWorkoutSession(epoch);
    final last = p.lastPatch;
    final current = WorkoutLogUpdatePayload.fromEntry(row);

    // 独立比对组数与备注字段：即使上次 PATCH 响应丢失，只要未与远端改动冲突即可安全合入。
    T merge<T>(
      T original,
      T draft,
      T remote,
      T priorDraft,
      T priorSent,
      bool Function(T, T) equal,
    ) {
      if (equal(draft, original) && equal(draft, priorDraft)) return remote;
      final matchesPriorWrite =
          last != null &&
          row.version > last.version &&
          equal(remote, priorSent);
      if (reviewed != null ||
          equal(remote, original) ||
          equal(remote, draft) ||
          matchesPriorWrite) {
        return draft;
      }
      throw WorkoutLogConflict('记录和草稿都修改了相同内容，请核对。', row);
    }

    final merged = WorkoutLogUpdatePayload(
      merge(
        // 同日异源 POST 409 冲突属于不同记录：保留用户新填组数，未触碰的空备注则保留远端值。
        p.rejection == null ? p.original.sets : const <WorkoutSet>[],
        desired.sets,
        current.sets,
        last?.draft.sets ?? p.original.sets,
        last?.sent.sets ?? p.original.sets,
        listEquals,
      ),
      merge<String?>(
        p.rejection == null ? p.original.note : null,
        desired.note,
        current.note,
        last == null ? p.original.note : last.draft.note,
        last == null ? p.original.note : last.sent.note,
        (a, b) => a == b,
      ),
    );
    if (reviewed != null || !merged.matches(current)) {
      try {
        row = await _updateWorkoutOrConflict(epoch, row, merged);
      } on ApiException catch (e) {
        if (_unknownWorkoutResult(e)) {
          p.lastPatch = (version: row.version, sent: merged, draft: desired);
        }
        rethrow;
      }
    }
    if (_currentSession(epoch)) _pendingWorkoutLogs.remove(key);
    return row;
  });

  /// 提交打卡更新；若遭遇 409 版本冲突或 404 已删除，拉取最新记录包装为 [WorkoutLogConflict]。
  Future<WorkoutLogEntry> _updateWorkoutOrConflict(
    int epoch,
    WorkoutLogEntry row,
    WorkoutLogUpdatePayload desired,
  ) async {
    try {
      return await _patchWorkout(row, desired);
    } on ApiException catch (e) {
      _checkWorkoutSession(epoch);
      if (e.statusCode == 409 || e.statusCode == 404) {
        throw WorkoutLogConflict(
          e.message,
          await _findWorkout(row.date, logId: row.id),
        );
      }
      rethrow;
    }
  }

  /// 更新已有训练打卡记录；冲突核对后仅覆盖用户实际改动的字段，保留远端另一字段的未冲突更新。
  Future<WorkoutLogEntry> updateWorkoutLog(
    WorkoutLogEntry original,
    WorkoutLogUpdatePayload desired, {
    WorkoutLogEntry? reviewed,
  }) => _workoutWrite((epoch) async {
    if (reviewed != null && reviewed.id != original.id) {
      throw const ApiException(message: '请重新打开当前打卡记录核对。');
    }
    final row = reviewed ?? original;
    final changes = reviewed == null
        ? desired
        : WorkoutLogUpdatePayload(
            listEquals(original.sets, desired.sets)
                ? reviewed.sets
                : desired.sets,
            original.note == desired.note ? reviewed.note : desired.note,
          );
    final saved = await _updateWorkoutOrConflict(epoch, row, changes);
    if (_currentSession(epoch)) {
      _pendingWorkoutLogs.remove((row.exerciseId, row.date));
    }
    return saved;
  });

  /// 携带 `version` 删除指定训练打卡记录，并清理同动作同日的未决草稿。
  Future<void> deleteWorkoutLog(WorkoutLogEntry entry) =>
      _workoutWrite((epoch) async {
        if (_data.isDemo) {
          _demoWorkouts.deleteLog(entry.id, entry.version);
        } else {
          await _repo.deleteWorkoutLog(entry.id, entry.version);
        }
        if (_currentSession(epoch)) {
          _pendingWorkoutLogs.remove((entry.exerciseId, entry.date));
        }
      });
}
