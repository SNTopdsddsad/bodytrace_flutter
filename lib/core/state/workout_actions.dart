/// 训练模块部位分化偏好（Split Overrides）、面板/动作详情查询 Provider 与训练动作库增删改排序。
///
/// 分化偏好按 `baseUrl|userId`（演示模式为 `demo`）隔离存储，训练面板与详情 Provider
/// 监听 `sessionEpoch` 与 `workoutRevision` 实现切号自动失效与写后精准刷新。
part of 'app_state.dart';

const _workoutSplitPrefPrefix = 'bodytrace.workout.splits.v1.';

/// 计算当前会话对应的本机训练分化筛选偏好存储作用域。
final _workoutPrefScopeProvider = Provider<String>((ref) {
  final scope = ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (s.mode, s.user?.id, s.baseUrl, s.sessionEpoch),
    ),
  );
  if (scope.$1 == AppSessionMode.demo) return 'demo';
  return '${scope.$3}|${scope.$2 ?? 'anon'}';
});

/// 管理每个训练动作在本机覆盖的部位分化标签（胸/背/腿/肩臂等）。
class WorkoutSplitOverridesNotifier
    extends StateNotifier<Map<String, WorkoutSplitFilter>> {
  WorkoutSplitOverridesNotifier(this._ctrl, this._scope)
    : super(_ctrl._readWorkoutSplitsSync(_scope));

  final BodyTraceController _ctrl;
  final String _scope;

  /// 设置或清除指定动作 [exerciseId] 的部位分化标签，并异步持久化至本机偏好。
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

  /// 当动作被删除时移除其对应的本机部位分化覆盖项。
  Future<void> removeExercise(String exerciseId) async {
    if (!state.containsKey(exerciseId)) return;
    await setSplit(exerciseId, null);
  }
}

/// 当前账号作用域下的训练部位分化标签覆盖 Provider。
final workoutSplitOverridesProvider =
    StateNotifierProvider<
      WorkoutSplitOverridesNotifier,
      Map<String, WorkoutSplitFilter>
    >((ref) {
      final ctrl = ref.watch(bodyTraceControllerProvider.notifier);
      final scope = ref.watch(_workoutPrefScopeProvider);
      return WorkoutSplitOverridesNotifier(ctrl, scope);
    });

/// 训练数据读取依赖的窄状态指纹：仅在账号会话变更、训练写入或清空记录时触发重新拉取。
final _workoutReadScope = Provider((ref) {
  return ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (
        s.mode,
        s.user?.id,
        s.baseUrl,
        s.sessionEpoch,
        s.workoutRevision,
        s.photoClearing,
        s.today,
      ),
    ),
  );
});

/// 按 `(选中日期, 所在周起始日)` 拉取训练周复盘与当日打卡仪表盘。
final workoutDashboardProvider = FutureProvider.autoDispose
    .family<WorkoutDashboard, (String, String)>((ref, q) {
      ref.watch(_workoutReadScope);
      return ref
          .read(bodyTraceControllerProvider.notifier)
          .loadWorkoutDashboard(q.$1, q.$2);
    });

/// 按动作 ID 拉取该动作的历史训练详情与最佳容量/最大重量纪录。
final workoutDetailProvider = FutureProvider.autoDispose
    .family<WorkoutExerciseDetail, String>((ref, id) {
      ref.watch(_workoutReadScope);
      return ref
          .read(bodyTraceControllerProvider.notifier)
          .loadWorkoutDetail(id);
    });

/// 拉取当前账号下的全部训练动作列表（含有序活跃与归档动作）。
final workoutExercisesProvider =
    FutureProvider.autoDispose<List<WorkoutExercise>>((ref) {
      ref.watch(_workoutReadScope);
      final ctrl = ref.read(bodyTraceControllerProvider.notifier);
      ctrl._checkWorkoutAccess();
      return ctrl._data.isDemo
          ? ctrl._demoWorkouts.ordered
          : ctrl._repo.getWorkoutExercises();
    });

/// 新建动作遇弱网结果未知时暂存的幂等请求编号与最新编辑草稿。
class _PendingExercise {
  _PendingExercise(this.id, this.original) : draft = original;

  final String id;
  final WorkoutExerciseCreatePayload original;
  WorkoutExerciseCreatePayload draft;
}

/// 训练面板读取、动作库 CRUD 与拖拽排序扩展动作。
extension WorkoutActions on BodyTraceController {
  /// 同步读取指定账号作用域下已缓存的部位分化映射。
  Map<String, WorkoutSplitFilter> _readWorkoutSplitsSync(String scope) =>
      decodeWorkoutSplits(_prefs?.getString('$_workoutSplitPrefPrefix$scope'));

  /// 异步将部位分化映射写入本机 `AppPreferences`。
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
      // 本机筛选偏好持久化失败不阻塞核心训练流程。
    }
  }

  /// 当前未确认新建动作的最新草稿（供编辑器重新打开时回填）。
  WorkoutExerciseCreatePayload? get pendingExerciseDraft =>
      _pendingWorkoutExercise?.draft;

  /// 更新未确认新建动作的草稿内容，并在内容变化时递增 `workoutDraftRevision`。
  void rememberExerciseDraft(WorkoutExerciseCreatePayload draft) {
    final pending = _pendingWorkoutExercise;
    if (pending == null) return;
    if (pending.draft.name == draft.name && pending.draft.note == draft.note) {
      return;
    }
    pending.draft = draft;
    _data = _data.copyWith(
      workoutDraftRevision: _data.workoutDraftRevision + 1,
    );
  }

  /// 会话重置时清空所有在途训练草稿、未决字段集合与演示数据。
  void _resetWorkoutSession() {
    _pendingWorkoutExercise = null;
    _uncertainExerciseFields.clear();
    _pendingWorkoutLogs.clear();
    _workoutLogGeneration++;
    _demoWorkouts.exercises.clear();
    _demoWorkouts.logs.clear();
  }

  /// 清空记录后丢弃训练打卡草稿并推进 `workoutRevision` 与 `workoutDraftRevision` 触发刷新。
  void _discardWorkoutHistory() {
    _pendingWorkoutLogs.clear();
    _workoutLogGeneration++;
    _data = _data.copyWith(
      workoutRevision: _data.workoutRevision + 1,
      workoutDraftRevision: _data.workoutDraftRevision + 1,
    );
  }

  /// 校验当前会话是否允许读取或修改训练数据。
  void _checkWorkoutAccess() {
    if (!_data.isAuthenticated || _clearingRecords) {
      throw const ApiException(message: '训练记录暂不可用。');
    }
  }

  /// 校验异步训练操作返回时账号会话是否未发生切换。
  void _checkWorkoutSession(int epoch) {
    if (!_currentSession(epoch)) throw const ApiException(message: '账号已切换。');
  }

  /// 包裹训练只读查询，校验会话代数与清空历史代数一致性。
  Future<T> _readWorkout<T>(Future<T> result) async {
    final epoch = _sessionEpoch, generation = _workoutLogGeneration;
    final value = await result;
    _checkWorkoutSession(epoch);
    if (generation != _workoutLogGeneration || _clearingRecords) {
      throw const ApiException(message: '训练历史已刷新。');
    }
    return value;
  }

  /// 加载指定日期与周起始日的训练仪表盘（拒绝未来日期与未来周）。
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

  /// 加载单个训练动作的完整历史统计详情。
  Future<WorkoutExerciseDetail> loadWorkoutDetail(String id) async {
    _checkWorkoutAccess();
    return _data.isDemo
        ? _demoWorkouts.detail(id)
        : _readWorkout(_repo.getWorkoutDetail(id));
  }

  /// 互斥执行训练写入操作，并在结束时递增 `workoutRevision` 刷新训练读取 Provider。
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
          workoutDraftRevision: _data.workoutDraftRevision + 1,
        );
      }
    }
  }

  /// 提交训练动作局部字段变更（PATCH）。
  Future<WorkoutExercise> _patchExercise(String id, WorkoutJson changes) async {
    final patch = WorkoutExercisePatchPayload(changes);
    return _data.isDemo
        ? _demoWorkouts.patchExercise(id, patch.fields)
        : _repo.patchWorkoutExercise(id, patch);
  }

  /// 对比基准载荷与期望载荷（合并上次未知结果的挂起字段）增量补发动作字段修改。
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

  /// 创建自定义训练动作（弱网超时后重试自动复用原 `requestId` 并在必要时补发后续编辑字段）。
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

  /// 修改已有训练动作的名称或备注（若上次 PATCH 结果未知则先拉取详情对齐远端基准）。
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

  /// 切换训练动作的归档或启用状态。
  Future<WorkoutExercise> setWorkoutArchived(String id, bool archived) =>
      _workoutWrite(
        (_) => _patchExercise(id, {'status': archived ? 'archived' : 'active'}),
      );

  /// 删除指定训练动作（历史打卡记录由后端保留快照名称）。
  Future<void> deleteWorkoutExercise(String id) => _workoutWrite((epoch) async {
    if (_data.isDemo) {
      _demoWorkouts.exercises.remove(id);
    } else {
      await _repo.deleteWorkoutExercise(id);
    }
    if (_currentSession(epoch)) _uncertainExerciseFields.remove(id);
  });

  /// 保存训练动作列表的最新排序顺序。
  Future<void> reorderWorkoutExercises(List<String> ids) =>
      _workoutWrite((_) async {
        if (_data.isDemo) {
          _demoWorkouts.reorder(ids);
        } else {
          await _repo.reorderWorkoutExercises(ids);
        }
      });
}
