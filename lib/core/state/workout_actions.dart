part of 'app_state.dart';

const _workoutSplitPrefPrefix = 'bodytrace.workout.splits.v1.';

final _workoutPrefScopeProvider = Provider<String>((ref) {
  final ctrl = ref.watch(bodyTraceControllerProvider.notifier);
  final scope = ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (s.mode, s.user?.id, s.baseUrl, ctrl.sessionGeneration),
    ),
  );
  if (scope.$1 == AppSessionMode.demo) return 'demo';
  return '${scope.$3}|${scope.$2 ?? 'anon'}';
});

class WorkoutSplitOverridesNotifier
    extends StateNotifier<Map<String, WorkoutSplitFilter>> {
  WorkoutSplitOverridesNotifier(this._ctrl, this._scope)
    : super(_ctrl._readWorkoutSplitsSync(_scope));

  final BodyTraceController _ctrl;
  final String _scope;

  Future<void> setSplit(String exerciseId, WorkoutSplitFilter? split) async {
    final normalized = split == WorkoutSplitFilter.all ? null : split;
    if (state[exerciseId] == normalized) return;
    final next = Map<String, WorkoutSplitFilter>.of(state);
    if (normalized == null) {
      next.remove(exerciseId);
    } else {
      next[exerciseId] = normalized;
    }
    state = Map.unmodifiable(next);
    unawaited(_ctrl._writeWorkoutSplits(_scope, next));
  }

  Future<void> removeExercise(String exerciseId) async {
    if (!state.containsKey(exerciseId)) return;
    await setSplit(exerciseId, null);
  }
}

final workoutSplitOverridesProvider =
    StateNotifierProvider<
      WorkoutSplitOverridesNotifier,
      Map<String, WorkoutSplitFilter>
    >((ref) {
      final ctrl = ref.watch(bodyTraceControllerProvider.notifier);
      final scope = ref.watch(_workoutPrefScopeProvider);
      return WorkoutSplitOverridesNotifier(ctrl, scope);
    });

final _workoutReadScope = Provider((ref) {
  final ctrl = ref.watch(bodyTraceControllerProvider.notifier);
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (
        s.mode,
        s.user?.id,
        s.baseUrl,
        ctrl.sessionGeneration,
        s.workoutRevision,
        s.photoClearing,
        s.today,
      ),
    ),
  );
});
final workoutDashboardProvider = FutureProvider.autoDispose
    .family<WorkoutDashboard, (String, String)>((ref, q) {
      ref.watch(_workoutReadScope);
      return ref
          .read(bodyTraceControllerProvider.notifier)
          .loadWorkoutDashboard(q.$1, q.$2);
    });
final workoutDetailProvider = FutureProvider.autoDispose
    .family<WorkoutExerciseDetail, String>((ref, id) {
      ref.watch(_workoutReadScope);
      return ref
          .read(bodyTraceControllerProvider.notifier)
          .loadWorkoutDetail(id);
    });
final workoutExercisesProvider =
    FutureProvider.autoDispose<List<WorkoutExercise>>((ref) {
      ref.watch(_workoutReadScope);
      final ctrl = ref.read(bodyTraceControllerProvider.notifier);
      ctrl._checkWorkoutAccess();
      return ctrl._data.isDemo
          ? ctrl._demoWorkouts.ordered
          : ctrl._repo.getWorkoutExercises();
    });

class _PendingExercise {
  _PendingExercise(this.id, this.original) : draft = original;
  final String id;
  final WorkoutExerciseCreatePayload original;
  WorkoutExerciseCreatePayload draft;
}

class _PendingWorkoutLog {
  _PendingWorkoutLog(this.id, this.original) : draft = original;
  final String id;
  final WorkoutLogUpdatePayload original;
  WorkoutLogUpdatePayload draft;
  ({int version, WorkoutLogUpdatePayload sent, WorkoutLogUpdatePayload draft})?
  lastPatch;
  String? rejection;
}

class WorkoutLogConflict extends ApiException {
  WorkoutLogConflict(String message, this.current)
    : super(statusCode: 409, message: message);
  final WorkoutLogEntry? current;
}

extension WorkoutActions on BodyTraceController {
  Map<String, WorkoutSplitFilter> _readWorkoutSplitsSync(String scope) =>
      decodeWorkoutSplits(_prefs?.getString('$_workoutSplitPrefPrefix$scope'));

  Future<void> _writeWorkoutSplits(
    String scope,
    Map<String, WorkoutSplitFilter> map,
  ) async {
    try {
      _prefs ??= await AppPreferences.create();
      final key = '$_workoutSplitPrefPrefix$scope';
      if (map.isEmpty) {
        await _prefs!.remove(key);
      } else {
        await _prefs!.setString(key, encodeWorkoutSplits(map));
      }
    } catch (_) {
      // Local split preferences are best-effort and never block training.
    }
  }

  WorkoutExerciseCreatePayload? get pendingExerciseDraft =>
      _pendingWorkoutExercise?.draft;
  WorkoutLogUpdatePayload? pendingWorkoutDraft(
    String exerciseId,
    String date,
  ) => _pendingWorkoutLogs[(exerciseId, date)]?.draft;
  void rememberExerciseDraft(WorkoutExerciseCreatePayload draft) {
    _pendingWorkoutExercise?.draft = draft;
  }

  void rememberWorkoutDraft(
    String exerciseId,
    String date,
    WorkoutLogUpdatePayload value,
  ) {
    _pendingWorkoutLogs[(exerciseId, date)]?.draft = value;
  }

  void discardWorkoutDraft(String exerciseId, String date) {
    _pendingWorkoutLogs.remove((exerciseId, date));
    _data = _data.copyWith();
  }

  void _resetWorkoutSession() {
    _pendingWorkoutExercise = null;
    _uncertainExerciseFields.clear();
    _pendingWorkoutLogs.clear();
    _workoutLogGeneration++;
    _demoWorkouts.exercises.clear();
    _demoWorkouts.logs.clear();
  }

  void _discardWorkoutHistory() {
    _pendingWorkoutLogs.clear();
    _workoutLogGeneration++;
    _data = _data.copyWith(workoutRevision: _data.workoutRevision + 1);
  }

  void _checkWorkoutAccess() {
    if (!_data.isAuthenticated || _clearingRecords) {
      throw const ApiException(message: '训练记录暂不可用。');
    }
  }

  void _checkWorkoutSession(int epoch) {
    if (!_currentSession(epoch)) throw const ApiException(message: '账号已切换。');
  }

  Future<T> _readWorkout<T>(Future<T> result) async {
    final epoch = _sessionEpoch, generation = _workoutLogGeneration;
    final value = await result;
    _checkWorkoutSession(epoch);
    if (generation != _workoutLogGeneration || _clearingRecords) {
      throw const ApiException(message: '训练历史已刷新。');
    }
    return value;
  }

  Future<WorkoutDashboard> loadWorkoutDashboard(
    String date,
    String week,
  ) async {
    _checkWorkoutAccess();
    final today = BizDate.today();
    if (BizDate.isFuture(date, referenceToday: today) ||
        getWeekRange(week).start.compareTo(getWeekRange(today).start) > 0) {
      throw const FormatException('请选择今天或更早的训练日期。');
    }
    return _data.isDemo
        ? _demoWorkouts.dashboard(date, week, today)
        : _readWorkout(_repo.getWorkoutDashboard(date, week));
  }

  Future<WorkoutExerciseDetail> loadWorkoutDetail(String id) async {
    _checkWorkoutAccess();
    return _data.isDemo
        ? _demoWorkouts.detail(id)
        : _readWorkout(_repo.getWorkoutDetail(id));
  }

  Future<T> _workoutWrite<T>(Future<T> Function(int) run) async {
    _checkWorkoutAccess();
    if (_data.workoutWriteBusy) {
      throw const ApiException(message: '请等待当前训练操作完成。');
    }
    final epoch = _sessionEpoch;
    _data = _data.copyWith(workoutWriteBusy: true);
    try {
      final result = await run(epoch);
      _checkWorkoutSession(epoch);
      return result;
    } finally {
      if (_currentSession(epoch)) {
        _data = _data.copyWith(
          workoutWriteBusy: false,
          workoutRevision: _data.workoutRevision + 1,
        );
      }
    }
  }

  Future<WorkoutExercise> _patchExercise(String id, WorkoutJson changes) async {
    final patch = WorkoutExercisePatchPayload(changes);
    return _data.isDemo
        ? _demoWorkouts.patchExercise(id, patch.fields)
        : _repo.patchWorkoutExercise(id, patch);
  }

  Future<WorkoutExercise> _saveExerciseFields(
    int epoch,
    WorkoutExercise current,
    WorkoutExerciseCreatePayload base,
    WorkoutExerciseCreatePayload desired,
  ) async {
    final pending = _uncertainExerciseFields[current.id] ?? {};
    final changes = <String, dynamic>{
      if ((desired.name != base.name || pending.contains('name')) &&
          desired.name != current.name)
        'name': desired.name,
      if ((desired.note != base.note || pending.contains('note')) &&
          desired.note != current.note)
        'note': desired.note,
    };
    try {
      final saved = changes.isEmpty
          ? current
          : await _patchExercise(current.id, changes);
      if (_currentSession(epoch)) _uncertainExerciseFields.remove(current.id);
      return saved;
    } on ApiException catch (e) {
      if (_currentSession(epoch) && _unknownWorkoutResult(e)) {
        (_uncertainExerciseFields[current.id] ??= {}).addAll(changes.keys);
      }
      rethrow;
    }
  }

  Future<WorkoutExercise> createWorkoutExercise(
    WorkoutExerciseCreatePayload desired,
  ) => _workoutWrite((epoch) async {
    final p = _pendingWorkoutExercise ??= _PendingExercise(
      _repo.newRequestId(),
      desired,
    );
    p.draft = desired;
    late WorkoutExercise saved;
    try {
      saved = _data.isDemo
          ? _demoWorkouts.createExercise(p.id, p.original)
          : await _repo.createWorkoutExercise(p.original, p.id);
    } on ApiException catch (e) {
      if (_currentSession(epoch) && !_unknownWorkoutResult(e)) {
        _pendingWorkoutExercise = null;
      }
      rethrow;
    }
    _checkWorkoutSession(epoch);
    final result = await _saveExerciseFields(epoch, saved, p.original, desired);
    if (_currentSession(epoch)) _pendingWorkoutExercise = null;
    return result;
  });
  Future<WorkoutExercise> updateWorkoutExercise(
    WorkoutExercise item,
    WorkoutExerciseCreatePayload desired,
  ) => _workoutWrite((epoch) async {
    final current = _uncertainExerciseFields.containsKey(item.id)
        ? (await loadWorkoutDetail(item.id)).exercise
        : item;
    _checkWorkoutSession(epoch);
    return _saveExerciseFields(
      epoch,
      current,
      WorkoutExerciseCreatePayload(item.name, item.note),
      desired,
    );
  });
  Future<WorkoutExercise> setWorkoutArchived(String id, bool archived) =>
      _workoutWrite(
        (_) => _patchExercise(id, {'status': archived ? 'archived' : 'active'}),
      );
  Future<void> deleteWorkoutExercise(String id) => _workoutWrite((epoch) async {
    if (_data.isDemo) {
      _demoWorkouts.exercises.remove(id);
    } else {
      await _repo.deleteWorkoutExercise(id);
    }
    if (_currentSession(epoch)) _uncertainExerciseFields.remove(id);
  });
  Future<void> reorderWorkoutExercises(List<String> ids) =>
      _workoutWrite((_) async {
        if (_data.isDemo) {
          _demoWorkouts.reorder(ids);
        } else {
          await _repo.reorderWorkoutExercises(ids);
        }
      });

  Future<WorkoutLogEntry> _patchWorkout(
    WorkoutLogEntry entry,
    WorkoutLogUpdatePayload value,
  ) async => _data.isDemo
      ? _demoWorkouts.patchLog(entry.id, entry.version, value)
      : _repo.patchWorkoutLog(entry.id, entry.version, value);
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
    // Compare each field independently: a later remote note can coexist with
    // our previously acknowledged sets even when the PATCH response was lost.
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
        // A same-day POST conflict is a different record. The user's sets
        // were entered from scratch and an untouched blank note stays remote.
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

bool _unknownWorkoutResult(ApiException e) =>
    e.statusCode == null || e.statusCode == 408 || e.statusCode! >= 500;
