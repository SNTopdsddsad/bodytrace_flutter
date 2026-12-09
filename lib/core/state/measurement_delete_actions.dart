/// 身体指标延迟删除撤销窗口（Undo）、异步冲刷提交、失败无损回滚与直接删除动作。
///
/// 乐观隐藏期间不立即发网络请求，用户点击撤销可零网络开销无损还原；
/// 后台 `DELETE /api/v1/measurements/:id` 携带 `version` 并在失败时仅合并恢复该失败项。
part of 'app_state.dart';

/// 处于延迟删除撤销窗口内的身体指标条目快照（尚未派发远端 `DELETE` 请求）。
class PendingMeasurementDeletion {
  const PendingMeasurementDeletion({
    required this.entry,
    required this.token,
    this.previousLatest,
    this.previousPrevious,
  });

  /// 待删除的原始指标记录（含服务端 `version`）。
  final MeasurementEntry entry;

  /// 单调递增令牌，用于区分连续多次延迟删除。
  final int token;

  /// 删除前该指标类型的 `latest` 候选（用于短周期窗口内无损回滚）。
  final MeasurementEntry? previousLatest;

  /// 删除前该指标类型的 `previous` 候选（用于短周期窗口内无损回滚）。
  final MeasurementEntry? previousPrevious;
}

/// 身体指标后台异步提交或写后刷新对账发出的一次性轻量提示。
class MeasurementNotice {
  const MeasurementNotice({
    required this.id,
    required this.message,
    this.isError = false,
  });

  final int id;
  final String message;
  final bool isError;
}

/// 身体指标延迟删除、撤销还原、队列冲刷与直接删除扩展动作。
extension MeasurementDeleteActions on BodyTraceController {
  /// 当前是否存在尚未提交或正在后台冲刷的身体指标删除操作。
  bool get hasPendingMeasurementDeletion =>
      _pendingMeasurementDelete != null ||
      _pendingMeasurementDeleteFlush != null;

  /// 仅在本地取消未到期的身体指标延迟删除定时器与挂起幂等创建记录。
  void _cancelPendingMeasurementDeleteLocal() {
    _pendingMeasurementDeleteTimer?.cancel();
    _pendingMeasurementDeleteTimer = null;
    _pendingMeasurementDelete = null;
    _pendingMeasurementCreate = null;
  }

  /// 发射一次性身体指标提示通知（供 `BodyScreen` 通过 `ref.listen` 消费）。
  void _emitMeasurementNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    _data = _data.copyWith(
      measurementNotice: MeasurementNotice(
        id: ++_measurementNoticeId,
        message: message,
        isError: isError,
      ),
    );
  }

  /// 乐观移除单条身体指标并开启延迟撤销窗口，到期后再真正发送远端 `DELETE`。
  bool stageDeleteMeasurement(MeasurementEntry entry) {
    if (!_data.isAuthenticated ||
        _clearingRecords ||
        _data.measurementWriteBusy) {
      return false;
    }
    final current = _data.measurements;
    if (current == null || !current.entries.any((e) => e.id == entry.id)) {
      return false;
    }

    // 若已有上一条待删除项，立即异步冲刷上一条后再暂存新条目。
    if (_pendingMeasurementDelete != null) {
      unawaited(flushPendingMeasurementDeletion());
    }

    final snapshot = _data.measurements!;
    final previousLatest = snapshot.latestFor(entry.kind);
    final previousPrevious = snapshot.previousFor(entry.kind);

    final MeasurementDashboard nextDashboard;
    if (_data.isDemo) {
      _demoMeasurements.removeWhere((e) => e.id == entry.id);
      nextDashboard = _buildMeasurementDashboard(
        range: _data.measurementRange,
        today: snapshot.today.isNotEmpty ? snapshot.today : _data.today,
        allEntries: _demoMeasurements,
        targetWeightKg: _data.profile.targetWeightKg,
        legacyWeightKg: snapshot.legacyWeightKg,
        timeZone: snapshot.timeZone,
      );
    } else {
      nextDashboard = _mergeMeasurementRemove(snapshot, entry);
    }

    final nextProfile = entry.kind == MeasurementKind.weight
        ? _data.profile.copyWith(
            weightKg: nextDashboard.latestWeight?.numericValue,
          )
        : _data.profile;

    final pending = PendingMeasurementDeletion(
      entry: entry,
      token: ++_pendingMeasurementDeleteToken,
      previousLatest: previousLatest,
      previousPrevious: previousPrevious,
    );
    _pendingMeasurementDelete = pending;
    _data = _data.copyWith(
      measurements: nextDashboard,
      profile: nextProfile,
      pendingMeasurementDeletion: pending,
    );
    _pendingMeasurementDeleteTimer?.cancel();
    _pendingMeasurementDeleteTimer = Timer(mealDeleteUndoWindow, () {
      unawaited(flushPendingMeasurementDeletion());
    });
    return true;
  }

  /// 取消尚未发出的延迟删除并在本地无损恢复原身体指标记录（零网络请求）。
  void undoPendingMeasurementDeletion() {
    final pending = _pendingMeasurementDelete;
    if (pending == null) return;
    _cancelPendingMeasurementDeleteLocal();
    _restoreMeasurementLocally(pending);
    _data = _data.copyWith(pendingMeasurementDeletion: null);
  }

  /// 将暂存删除的条目增量合回当前面板，不覆盖期间发生的其他资料或指标变更。
  void _restoreMeasurementLocally(PendingMeasurementDeletion pending) {
    if (_data.isDemo) {
      if (!_demoMeasurements.any((e) => e.id == pending.entry.id)) {
        _demoMeasurements.add(pending.entry);
        _demoMeasurements.sort(_compareMeasurementDesc);
      }
      final current = _data.measurements;
      if (current == null) return;
      final rebuilt = _buildMeasurementDashboard(
        range: _data.measurementRange,
        today: current.today.isNotEmpty ? current.today : _data.today,
        allEntries: _demoMeasurements,
        targetWeightKg: _data.profile.targetWeightKg,
        legacyWeightKg: current.legacyWeightKg,
        timeZone: current.timeZone,
      );
      final nextProfile = pending.entry.kind == MeasurementKind.weight
          ? _data.profile.copyWith(weightKg: rebuilt.latestWeight?.numericValue)
          : _data.profile;
      _data = _data.copyWith(measurements: rebuilt, profile: nextProfile);
      return;
    }

    final current = _data.measurements;
    if (current == null) return;
    final merged = _mergeMeasurementUpsert(
      current,
      pending.entry,
      fallbackToday: _data.today,
      extraCandidateA: pending.previousLatest,
      extraCandidateB: pending.previousPrevious,
    );
    final nextProfile = pending.entry.kind == MeasurementKind.weight
        ? _data.profile.copyWith(weightKg: merged.latestWeight?.numericValue)
        : _data.profile;
    _data = _data.copyWith(measurements: merged, profile: nextProfile);
  }

  /// 立即将暂存的延迟删除派发至服务端，并等待所有在途删除冲刷完成。
  Future<void> flushPendingMeasurementDeletion() {
    final pending = _pendingMeasurementDelete;
    if (pending != null) {
      _cancelPendingMeasurementDeleteLocal();
      if (mounted) {
        _data = _data.copyWith(pendingMeasurementDeletion: null);
      }
      if (!_data.isDemo) {
        final session = _sessionEpoch;
        final previous = _pendingMeasurementDeleteFlush ?? Future<void>.value();
        final next = previous
            .catchError((Object _) {})
            .then((_) => _commitPendingMeasurementDeletion(pending, session));
        _pendingMeasurementDeleteFlush = next;
        unawaited(
          next.whenComplete(() {
            if (identical(_pendingMeasurementDeleteFlush, next)) {
              _pendingMeasurementDeleteFlush = null;
            }
          }),
        );
        return next;
      }
    }
    return _pendingMeasurementDeleteFlush ?? Future<void>.value();
  }

  /// 向服务端提交带 `version` 的指标删除请求；404 视为幂等已删，其余失败触发局部回滚。
  Future<void> _commitPendingMeasurementDeletion(
    PendingMeasurementDeletion pending,
    int session,
  ) async {
    if (!_currentSession(session)) return;
    try {
      await _repo.deleteMeasurement(
        id: pending.entry.id,
        version: pending.entry.version,
      );
    } on ApiException catch (error) {
      if (!error.isNotFound) {
        _rollbackFailedMeasurementDeletion(pending, session, error.message);
        return;
      }
    } catch (_) {
      _rollbackFailedMeasurementDeletion(pending, session, null);
      return;
    }

    if (!_currentSession(session)) return;
    if (_pendingMeasurementDelete == null) {
      try {
        final fresh = await _repo.getMeasurements(
          range: _data.measurementRange,
        );
        if (!_currentSession(session) || _pendingMeasurementDelete != null) {
          return;
        }
        final nextProfile = pending.entry.kind == MeasurementKind.weight
            ? await _repo.getProfile()
            : _data.profile;
        if (!_currentSession(session) || _pendingMeasurementDelete != null) {
          return;
        }
        _data = _data.copyWith(measurements: fresh, profile: nextProfile);
        unawaited(_persistSnapshot());
      } catch (_) {
        // 远端删除已成功提交，面板对账异常可留待下次常规刷新收敛。
      }
    }
  }

  /// 延迟删除提交失败时仅将该失败条目增量恢复至当前面板并发出错误提示。
  void _rollbackFailedMeasurementDeletion(
    PendingMeasurementDeletion pending,
    int session,
    String? detail,
  ) {
    if (!_currentSession(session)) return;
    _restoreMeasurementLocally(pending);
    _emitMeasurementNotice(
      detail != null && detail.isNotEmpty
          ? '删除失败：$detail'
          : '删除${pending.entry.kind.label}记录失败，已为你恢复。',
      isError: true,
    );
  }

  /// 不经过撤销窗口、立即向服务端同步删除单条身体指标记录。
  Future<void> deleteMeasurement(MeasurementEntry entry) async {
    if (!_data.isAuthenticated) return;
    if (_clearingRecords || _data.measurementWriteBusy) {
      throw const ApiException(message: '正在同步，请稍候再试。');
    }
    final session = _sessionEpoch;
    _data = _data.copyWith(measurementWriteBusy: true);
    try {
      await flushPendingMeasurementDeletion();
      if (!_currentSession(session) || _clearingRecords) return;

      if (_data.isDemo) {
        final current = _data.measurements;
        if (current == null) return;
        _demoMeasurements.removeWhere((e) => e.id == entry.id);
        final rebuilt = _buildMeasurementDashboard(
          range: _data.measurementRange,
          today: current.today.isNotEmpty ? current.today : _data.today,
          allEntries: _demoMeasurements,
          targetWeightKg: _data.profile.targetWeightKg,
          legacyWeightKg: current.legacyWeightKg,
          timeZone: current.timeZone,
        );
        final nextProfile = entry.kind == MeasurementKind.weight
            ? _data.profile.copyWith(
                weightKg: rebuilt.latestWeight?.numericValue,
              )
            : _data.profile;
        _data = _data.copyWith(measurements: rebuilt, profile: nextProfile);
        return;
      }

      await _repo.deleteMeasurement(id: entry.id, version: entry.version);
      if (!_currentSession(session)) return;
      final current = _data.measurements;
      if (current != null) {
        final removed = _mergeMeasurementRemove(current, entry);
        final nextProfile = entry.kind == MeasurementKind.weight
            ? _data.profile.copyWith(
                weightKg: removed.latestWeight?.numericValue,
              )
            : _data.profile;
        _data = _data.copyWith(measurements: removed, profile: nextProfile);
      }
      await _reconcileAfterMeasurementMutation(
        session: session,
        affectsWeightProfile: entry.kind == MeasurementKind.weight,
        failureNotice: '记录已删除，面板刷新失败，请下拉刷新。',
      );
    } finally {
      if (_currentSession(session)) {
        _data = _data.copyWith(measurementWriteBusy: false);
      }
    }
  }
}
