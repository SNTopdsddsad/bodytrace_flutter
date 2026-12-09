/// 整餐原子清空动作（`DELETE /api/v1/meals` 携带餐次 `version`）、409 冲突刷新对账与摘要汇总提交。
///
/// 清空前先冲刷单条延迟删除并核实最新 `version`；若服务端返回 409 版本冲突，自动刷新当日摘要
/// 并抛出携带最新餐次快照的 [MealClearConflictException]，要求用户按最新条目/照片数重新确认。
part of 'app_state.dart';

/// 当 `DELETE /api/v1/meals` 因餐次内食物、克数或照片发生并发变动返回 HTTP 409 时抛出。
class MealClearConflictException extends ApiException {
  const MealClearConflictException({
    required super.message,
    this.refreshedGroup,
  }) : super(statusCode: 409);

  /// 刷新后拿到的最新餐次快照（供确认弹窗更新食物与照片计数）。
  final MealGroup? refreshedGroup;
}

/// 根据演示模式下的餐食条目及克数、照片列表生成确定性的本地餐次版本指纹。
String _demoMealVersion(List<MealEntry> entries, List<MealPhoto> photos) {
  final entrySig = entries
      .map((e) => '${e.id}:${NutritionMath.formatNumber(e.grams)}')
      .join(',');
  final photoSig = photos.map((p) => p.id).join(',');
  return 'demo-v1|$entrySig|$photoSig';
}

/// 整餐清空准备、带版本原子清空与当日摘要汇总提交扩展动作。
extension MealClearActions on BodyTraceController {
  /// 冲刷待提交的单条删除并返回含有效 `version` 的最新 [MealGroup]，供弹出清空确认框前调用。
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

    // 若本地刚完成乐观增删导致餐次 version 置空，先向服务端拉取最新摘要补齐 version。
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

  /// 携带用户已确认的餐次 [version] 原子清空指定日期与餐次下的全部食物记录及餐照。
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
              // 刷新异常时仍继续抛出冲突异常交由上层提示。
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
              // 对账失败时仍向用户暴露结果待核对提示。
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

  /// 批量删除被清空餐次所关联的本机白边贴纸缓存文件。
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

  /// 在本地当日摘要中立即将指定餐次的条目与照片清空并重算营养总计。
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
            version: _data.isDemo
                ? _demoMealVersion(const [], const [])
                : null,
          ),
    ];
    _commitSummaryGroups(current, nextGroups);
  }

  /// 根据更新后的四餐分组列表精确重算全日总热量与三大营养素，并在演示模式下同步历史与最近食物。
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
