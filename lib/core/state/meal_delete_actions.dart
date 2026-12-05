part of 'app_state.dart';

/// Snapshot of a single meal entry currently sitting in the delayed-delete undo
/// window before `DELETE /api/v1/meals/:id` is dispatched.
class PendingMealDeletion {
  const PendingMealDeletion({
    required this.entry,
    required this.index,
    required this.date,
    required this.token,
    required this.stagedRevision,
    this.previousGroupVersion,
  });

  final MealEntry entry;
  final int index;
  final String date;
  final int token;
  final int stagedRevision;
  final String? previousGroupVersion;
}

/// Lightweight one-shot feedback emitted from async meal background commits
/// (e.g., rollback notice when a delayed DELETE fails).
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

/// Raised when `DELETE /api/v1/meals` returns HTTP 409 because entries, grams,
/// or photos in the meal changed after `GET /api/v1/summary`.
class MealClearConflictException extends ApiException {
  const MealClearConflictException({
    required super.message,
    this.refreshedGroup,
  }) : super(statusCode: 409);

  final MealGroup? refreshedGroup;
}

String _demoMealVersion(List<MealEntry> entries, List<MealPhoto> photos) {
  final entrySig = entries
      .map((e) => '${e.id}:${NutritionMath.formatNumber(e.grams)}')
      .join(',');
  final photoSig = photos.map((p) => p.id).join(',');
  return 'demo-v1|$entrySig|$photoSig';
}

extension MealDeleteActions on BodyTraceController {
  bool get hasPendingMealDeletion =>
      _pendingMealDelete != null || _pendingMealDeleteFlush != null;

  void _cancelPendingMealDeleteLocal() {
    _pendingMealDeleteTimer?.cancel();
    _pendingMealDeleteTimer = null;
    _pendingMealDelete = null;
  }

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

  /// Optimistically removes a single meal entry and opens the undo window.
  ///
  /// No network call is sent until the undo window expires or another action
  /// flushes the pending deletion, so tapping Undo restores the entry losslessly
  /// with its original ID, ordering, and server nutrition basis.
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

  /// Cancels the pending delayed deletion and restores the entry in place with
  /// zero network requests.
  void undoPendingMealDeletion() {
    final pending = _pendingMealDelete;
    if (pending == null) return;
    _cancelPendingMealDeleteLocal();
    _data = _data.copyWith(pendingMealDeletion: null);
    if (_data.summary?.date == pending.date) {
      _restoreDeletedMealEntry(pending);
    }
  }

  /// Immediately dispatches any staged single-entry deletion and waits for any
  /// in-flight delayed `DELETE /api/v1/meals/:id` to finish.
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

  /// Ensures any staged single deletion is flushed and returns the freshest
  /// `MealGroup` (including its server `version`) before asking the user to
  /// confirm clearing the meal.
  Future<MealGroup?> prepareMealForClear(MealType mealType) async {
    if (!_data.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    final date = _data.selectedDate;
    if (BizDate.isFuture(date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能清空未来日期的餐次。');
    }
    if (_clearingRecords || _data.mealClearBusy) {
      throw const ApiException(message: '请等待当前操作完成后再清空。');
    }
    if (_data.photosBusyFor(date, mealType)) {
      throw const ApiException(message: '该餐照片正在同步，请稍后再清空。');
    }
    if (_data.pendingPhotosFor(date, mealType).isNotEmpty) {
      throw const ApiException(message: '请先核对或放弃该餐待上传餐照后再清空。');
    }

    final session = _sessionEpoch;
    final day = _dateEpoch;
    await flushPendingMealDeletion();
    if (!_currentDay(session, day)) return null;

    MealGroup? lookupGroup() => _data.summary?.date == date
        ? _data.summary!.byMeal
              .where((g) => g.mealType == mealType)
              .firstOrNull
        : null;

    var group = lookupGroup();
    if (_data.isDemo) {
      if (group == null) return null;
      return MealGroup(
        mealType: group.mealType,
        label: group.label,
        entries: group.entries,
        photos: group.photos,
        version: group.version ?? _demoMealVersion(group.entries, group.photos),
      );
    }

    if (group == null || group.version == null || group.version!.isEmpty) {
      final revision = _mealWriteRevision;
      final fresh = await _repo.getSummary(date);
      if (!_currentDay(session, day) ||
          revision != _mealWriteRevision ||
          _pendingMealDelete != null) {
        return null;
      }
      _mealWriteRevision++;
      _data = _data.copyWith(summary: fresh);
      group = lookupGroup();
    }
    return group;
  }

  /// Clears all food entries and active photos for `(date, mealType)` using the
  /// exact `version` confirmed by the user (`DELETE /api/v1/meals`).
  ///
  /// On HTTP 409, refreshes the day's summary and throws
  /// [MealClearConflictException] so the caller can ask the user to re-confirm
  /// with updated counts rather than retrying blindly.
  Future<ClearedMealResult> clearMeal({
    required String date,
    required MealType mealType,
    required String version,
  }) async {
    if (!_data.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (BizDate.isFuture(date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能清空未来日期的餐次。');
    }
    if (_clearingRecords || _data.mealClearBusy) {
      throw const ApiException(message: '请等待当前操作完成后再清空。');
    }
    if (_data.photosBusyFor(date, mealType)) {
      throw const ApiException(message: '该餐照片正在同步，请稍后再清空。');
    }
    if (_data.pendingPhotosFor(date, mealType).isNotEmpty) {
      throw const ApiException(message: '请先核对或放弃该餐待上传餐照后再清空。');
    }
    final trimmedVersion = version.trim();
    if (trimmedVersion.isEmpty) {
      throw const ApiException(message: '餐次版本已失效，请刷新后重试。');
    }

    final session = _sessionEpoch;
    final day = _dateEpoch;
    final owner = photoOwner;
    await flushPendingMealDeletion();
    if (!_currentDay(session, day)) {
      throw const ApiException(message: '当前日期已切换，已取消清空。');
    }

    _data = _data.copyWith(mealClearBusy: true);
    try {
      final currentSummary = _data.summary;
      final priorPhotos = currentSummary?.date == date
          ? (currentSummary!.byMeal
                    .where((g) => g.mealType == mealType)
                    .firstOrNull
                    ?.photos ??
                const <MealPhoto>[])
          : const <MealPhoto>[];
      final priorPhotoIds = [for (final photo in priorPhotos) photo.id];

      if (_data.isDemo) {
        final summary =
            _demoDays[date] ??
            (currentSummary?.date == date ? currentSummary : null);
        final group = summary?.byMeal
            .where((g) => g.mealType == mealType)
            .firstOrNull;
        final expectedVersion = group == null
            ? _demoMealVersion(const [], const [])
            : (group.version ?? _demoMealVersion(group.entries, group.photos));
        if (expectedVersion != trimmedVersion) {
          throw MealClearConflictException(
            message: '该餐记录或餐照刚有变化，已为你刷新最新内容，请再次确认。',
            refreshedGroup: group,
          );
        }
        final result = ClearedMealResult(
          mealEntries: group?.entries.length ?? 0,
          mealPhotos: group?.photos.length ?? 0,
        );
        _applyClearedMealLocally(date, mealType);
        if (priorPhotoIds.isNotEmpty) {
          final nextDemoPhotos = {..._data.demoPhotoBytes};
          for (final id in priorPhotoIds) {
            nextDemoPhotos.remove(id);
          }
          _data = _data.copyWith(demoPhotoBytes: nextDemoPhotos);
          await _cleanupClearedMealStickers(owner, priorPhotoIds, session, day);
        }
        return result;
      }

      final ClearedMealResult result;
      try {
        result = await _repo.clearMeal(
          date: date,
          mealType: mealType,
          version: trimmedVersion,
        );
      } catch (error) {
        if (error is ApiException && error.isConflict) {
          MealGroup? refreshedGroup;
          if (_currentDay(session, day)) {
            final revision = _mealWriteRevision;
            try {
              final fresh = await _repo.getSummary(date);
              if (_currentDay(session, day) &&
                  revision == _mealWriteRevision &&
                  _pendingMealDelete == null) {
                _mealWriteRevision++;
                _data = _data.copyWith(summary: fresh);
                refreshedGroup = fresh.byMeal
                    .where((g) => g.mealType == mealType)
                    .firstOrNull;
              }
            } catch (_) {
              // Keep conflict flow even if refresh fails.
            }
          }
          throw MealClearConflictException(
            message: '该餐记录或餐照刚有变化，已为你刷新最新内容，请确认后再清空。',
            refreshedGroup: refreshedGroup,
          );
        }

        final status = error is ApiException ? error.statusCode : null;
        final definiteClientRejection =
            error is ApiException &&
            status != null &&
            status < 500 &&
            status != 408;
        if (definiteClientRejection) rethrow;

        if (_currentSession(session)) {
          _invalidateTrends();
          if (_currentDay(session, day)) {
            final revision = _mealWriteRevision;
            try {
              final fresh = await _repo.getSummary(date);
              if (_currentDay(session, day) &&
                  revision == _mealWriteRevision &&
                  _pendingMealDelete == null) {
                _mealWriteRevision++;
                _data = _data.copyWith(summary: fresh);
              }
            } catch (_) {
              // Still surface uncertain outcome even if reconciliation fails.
            }
            if (_currentDay(session, day)) {
              unawaited(loadRecentMeals());
            }
          }
        }
        throw const ApiException(message: '清空结果待核对，已刷新该餐最新记录。');
      }

      if (!_currentSession(session)) return result;
      _invalidateTrends();
      if (_currentDay(session, day)) {
        _applyClearedMealLocally(date, mealType);
      }
      if (priorPhotoIds.isNotEmpty) {
        await _cleanupClearedMealStickers(owner, priorPhotoIds, session, day);
      }
      if (_currentDay(session, day)) {
        await Future.wait([
          _refreshAfterMealWrite(date, session, day, '餐次已清空'),
          loadRecentMeals(),
          if (_data.foodsLoaded)
            _readRecentFoods(session).catchError((Object _) {}),
        ]);
      }
      return result;
    } finally {
      if (_currentSession(session)) {
        _data = _data.copyWith(mealClearBusy: false);
      }
    }
  }

  Future<void> _cleanupClearedMealStickers(
    String? owner,
    List<String> photoIds,
    int session,
    int day,
  ) async {
    if (owner == null || photoIds.isEmpty) return;
    try {
      await Future.wait([
        for (final id in photoIds)
          _queuePhotoCache(() => _stickerCache.deleteSticker(owner, id)),
      ]);
    } catch (_) {
      if (_currentDay(session, day)) {
        _emitMealNotice('餐次已清空，本地贴纸缓存清理失败。', isError: true);
      }
    }
  }

  void _applyClearedMealLocally(String date, MealType mealType) {
    _mealWriteRevision++;
    if (_data.isDemo) _invalidateTrends();
    final current = _data.summary;
    if (current == null || current.date != date) return;
    final nextGroups = <MealGroup>[
      for (final group in current.byMeal)
        if (group.mealType != mealType)
          group
        else
          MealGroup(
            mealType: group.mealType,
            label: group.label,
            entries: const [],
            photos: const [],
            version: _data.isDemo ? _demoMealVersion(const [], const []) : null,
          ),
    ];
    _commitSummaryGroups(current, nextGroups);
  }

  void _commitSummaryGroups(
    DailySummary current,
    List<MealGroup> nextGroups, {
    String? loggedFoodId,
  }) {
    double cal = 0, pro = 0, carb = 0, fat = 0;
    for (final g in nextGroups) {
      for (final e in g.entries) {
        cal += e.calories;
        pro += e.protein;
        carb += e.carbs;
        fat += e.fat;
      }
    }
    final nextSummary = DailySummary(
      date: current.date,
      byMeal: nextGroups,
      totals: MacroTotals(
        calories: NutritionMath.round1(cal),
        protein: NutritionMath.round1(pro),
        carbs: NutritionMath.round1(carb),
        fat: NutritionMath.round1(fat),
      ),
      goals: current.goals,
      goalSource: current.goalSource,
    );
    _data = _data.copyWith(summary: nextSummary);
    if (_data.isDemo) {
      _demoDays[current.date] = nextSummary;
      final loggedFood = loggedFoodId == null
          ? null
          : _data.foods.where((item) => item.id == loggedFoodId).firstOrNull;
      _data = _data.copyWith(
        recentMeals: _demoMealHistory(current.date, _demoDays, _data.foods),
        recentMealsDate: current.date,
        recentFoods: loggedFood == null
            ? _data.recentFoods
            : [
                loggedFood,
                ..._data.recentFoods.where((food) => food.id != loggedFood.id),
              ].take(12).toList(),
      );
    }
  }
}
