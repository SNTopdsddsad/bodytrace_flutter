/// 单条餐食记录延迟删除撤销窗口（Undo）、异步冲刷派发与失败原位回滚动作。
///
/// 乐观移除期间不发起网络请求，点击撤销可按原索引位置、原始 ID 与餐次版本号无损还原。
part of 'app_state.dart';

/// 处于延迟删除撤销窗口内的单条餐食记录快照。
class PendingMealDeletion {
  const PendingMealDeletion({
    required this.entry,
    required this.index,
    required this.date,
    required this.token,
    required this.stagedRevision,
    this.previousGroupVersion,
  });

  /// 待删除的餐食条目。
  final MealEntry entry;

  /// 条目在原餐次列表中的位置索引，用于撤销或失败回滚时原位插回。
  final int index;

  /// 条目所属业务日期。
  final String date;

  /// 单调递增令牌。
  final int token;

  /// 暂存删除瞬间的本地餐食修订号，用于判断是否仍可安全恢复原餐次 `version`。
  final int stagedRevision;

  /// 暂存删除前该餐次的服务端版本号。
  final String? previousGroupVersion;
}

/// 餐食后台异步删除回滚或贴纸清理异常发出的一次性轻量提示。
class MealNotice {
  const MealNotice({
    required this.id,
    required this.message,
    this.isError = false,
  });

  final int id;
  final String message;
  final bool isError;
}

/// 单条餐食延迟删除、撤销还原与后台队列冲刷扩展动作。
extension MealDeleteActions on BodyTraceController {
  /// 当前是否存在尚未提交或正在后台冲刷的单条餐食删除任务。
  bool get hasPendingMealDeletion =>
      _pendingMealDelete != null || _pendingMealDeleteFlush != null;

  /// 仅在本地取消未到期的餐食延迟删除定时器与暂存快照。
  void _cancelPendingMealDeleteLocal() {
    _pendingMealDeleteTimer?.cancel();
    _pendingMealDeleteTimer = null;
    _pendingMealDelete = null;
  }

  /// 发射一次性餐食操作提示通知。
  void _emitMealNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    _data = _data.copyWith(
      mealNotice: MealNotice(
        id: ++_mealNoticeId,
        message: message,
        isError: isError,
      ),
    );
  }

  /// 乐观移除单条餐食并开启撤销窗口；到期或遇到后续写操作时再派发 `DELETE /api/v1/meals/:id`。
  bool stageDeleteMealEntry(MealEntry entry) {
    if (!_data.isAuthenticated || _clearingRecords || _data.mealClearBusy) {
      return false;
    }
    final summary = _data.summary;
    if (summary == null || summary.date != entry.date) return false;

    final group = summary.byMeal
        .where((g) => g.mealType == entry.mealType)
        .firstOrNull;
    if (group == null) return false;
    final index = group.entries.indexWhere((item) => item.id == entry.id);
    if (index < 0) return false;

    if (_pendingMealDelete != null) {
      unawaited(flushPendingMealDeletion());
    }

    final previousVersion = group.version;
    _applyMealChange(entry.id, null);
    final stagedRevision = _mealWriteRevision;
    final pending = PendingMealDeletion(
      entry: entry,
      index: index,
      date: entry.date,
      token: ++_pendingMealDeleteToken,
      stagedRevision: stagedRevision,
      previousGroupVersion: previousVersion,
    );
    _pendingMealDelete = pending;
    _data = _data.copyWith(pendingMealDeletion: pending);
    _pendingMealDeleteTimer?.cancel();
    _pendingMealDeleteTimer = Timer(mealDeleteUndoWindow, () {
      unawaited(flushPendingMealDeletion());
    });
    return true;
  }

  /// 取消待提交的延迟删除并在原索引位置无损恢复餐食条目（零网络请求）。
  void undoPendingMealDeletion() {
    final pending = _pendingMealDelete;
    if (pending == null) return;
    _cancelPendingMealDeleteLocal();
    _data = _data.copyWith(pendingMealDeletion: null);
    if (_data.summary?.date == pending.date) {
      _restoreDeletedMealEntry(pending);
    }
  }

  /// 立即派发当前暂存的餐食删除请求，并等待所有在途延迟删除执行完毕。
  Future<void> flushPendingMealDeletion() {
    final pending = _pendingMealDelete;
    if (pending != null) {
      _cancelPendingMealDeleteLocal();
      if (mounted) {
        _data = _data.copyWith(pendingMealDeletion: null);
      }
      if (!_data.isDemo) {
        final session = _sessionEpoch;
        final previous = _pendingMealDeleteFlush ?? Future<void>.value();
        final next = previous
            .catchError((Object _) {})
            .then((_) => _commitPendingMealDeletion(pending, session));
        _pendingMealDeleteFlush = next;
        unawaited(
          next.whenComplete(() {
            if (identical(_pendingMealDeleteFlush, next)) {
              _pendingMealDeleteFlush = null;
            }
          }),
        );
        return next;
      }
    }
    return _pendingMealDeleteFlush ?? Future<void>.value();
  }

  /// 向服务端提交单条餐食删除请求；404 视为幂等已删，失败则回滚恢复并提示用户。
  Future<void> _commitPendingMealDeletion(
    PendingMealDeletion pending,
    int session,
  ) async {
    if (!_currentSession(session)) return;
    try {
      await _repo.deleteMeal(pending.entry.id);
    } on ApiException catch (error) {
      if (!error.isNotFound) {
        _rollbackFailedMealDeletion(pending, session);
        return;
      }
    } catch (_) {
      _rollbackFailedMealDeletion(pending, session);
      return;
    }

    if (!_currentSession(session)) return;
    _invalidateTrends();
    if (_data.selectedDate == pending.date && _pendingMealDelete == null) {
      await Future.wait([
        _refreshAfterMealWrite(pending.date, session, _dateEpoch, '餐食已删除'),
        loadRecentMeals(),
        if (_data.foodsLoaded)
          _readRecentFoods(session).catchError((Object _) {}),
      ]);
    } else if (_data.selectedDate == pending.date) {
      unawaited(loadRecentMeals());
    }
  }

  /// 远端删除失败时回滚条目（若用户仍在原日期）并发出错误通知。
  void _rollbackFailedMealDeletion(PendingMealDeletion pending, int session) {
    if (!_currentSession(session)) return;
    if (_data.summary?.date == pending.date) {
      _restoreDeletedMealEntry(pending);
      _emitMealNotice('删除「${pending.entry.name}」失败，已为你恢复。', isError: true);
    } else {
      _emitMealNotice(
        '删除「${pending.entry.name}」失败，请切回 ${pending.date} 重试。',
        isError: true,
      );
    }
  }

  /// 将被乐观移除的餐食条目按原顺序插回当日摘要并重算总营养素。
  void _restoreDeletedMealEntry(PendingMealDeletion pending) {
    final current = _data.summary;
    if (current == null || current.date != pending.date) return;

    final canRestoreVersion = _mealWriteRevision == pending.stagedRevision;
    _mealWriteRevision++;
    if (_data.isDemo) _invalidateTrends();

    final nextGroups = <MealGroup>[];
    var inserted = false;
    for (final group in current.byMeal) {
      if (group.mealType != pending.entry.mealType) {
        nextGroups.add(group);
        continue;
      }
      final entries = [...group.entries];
      if (!entries.any((e) => e.id == pending.entry.id)) {
        final targetIndex = pending.index.clamp(0, entries.length);
        entries.insert(targetIndex, pending.entry);
      }
      inserted = true;
      nextGroups.add(
        MealGroup(
          mealType: group.mealType,
          label: group.label,
          entries: entries,
          photos: group.photos,
          version: _data.isDemo
              ? _demoMealVersion(entries, group.photos)
              : (canRestoreVersion ? pending.previousGroupVersion : null),
        ),
      );
    }
    if (!inserted) {
      nextGroups.add(
        MealGroup(
          mealType: pending.entry.mealType,
          label: pending.entry.mealType.label,
          entries: [pending.entry],
          photos: const [],
          version: _data.isDemo
              ? _demoMealVersion([pending.entry], const [])
              : (canRestoreVersion ? pending.previousGroupVersion : null),
        ),
      );
    }
    _commitSummaryGroups(current, nextGroups);
  }
}
