part of 'app_state.dart';

class UncertainMealCopy {
  const UncertainMealCopy({
    required this.requestId,
    required this.targetDate,
    required this.targetMealType,
    required this.source,
    this.message = '复用结果待确认。请刷新查看餐卡，或用原编号重试。',
    this.summaryChecked = false,
  });

  final String requestId;
  final String targetDate;
  final MealType targetMealType;
  final RecentMealSummary source;
  final String message;
  final bool summaryChecked;
}

extension MealCopyActions on BodyTraceController {
  Future<bool> copyMeal({
    required RecentMealSummary source,
    required MealType targetMealType,
  }) async {
    if (_data.mealCopyBusy ||
        _data.mealClearBusy ||
        _data.uncertainMealCopy != null ||
        _clearingRecords) {
      return false;
    }
    final date = _data.selectedDate;
    if (!_data.isAuthenticated) throw const ApiException(message: '请先登录。');
    if (BizDate.isFuture(date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能复用到未来日期。');
    }
    if (source.date == date && source.mealType == targetMealType) {
      throw const ApiException(message: '不能将同一天同一餐次复制到自己。');
    }
    if (source.date.compareTo(date) > 0 ||
        source.date.compareTo(BizDate.shift(date, -13)) < 0) {
      throw const ApiException(message: '请选择近 14 天的历史餐次。');
    }
    return _submitMealCopy(
      UncertainMealCopy(
        requestId: _uuid.v4(),
        targetDate: date,
        targetMealType: targetMealType,
        source: source,
      ),
    );
  }

  /// Copies a user-selected subset of items from a historical meal as snapshot
  /// entries (`POST /api/v1/meals` mode 2) into [targetMealType] on the
  /// currently selected date. Use [copyMeal] when copying all items atomically.
  Future<bool> copyMealItems({
    required RecentMealSummary source,
    required MealType targetMealType,
    required List<RecentMealItem> items,
  }) async {
    if (_data.mealCopyBusy ||
        _data.mealClearBusy ||
        _data.uncertainMealCopy != null ||
        _clearingRecords) {
      return false;
    }
    final date = _data.selectedDate;
    if (!_data.isAuthenticated) throw const ApiException(message: '请先登录。');
    if (BizDate.isFuture(date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能复用到未来日期。');
    }
    if (items.isEmpty) {
      throw const ApiException(message: '请至少选择 1 项食物。');
    }
    if (source.date == date && source.mealType == targetMealType) {
      throw const ApiException(message: '不能将同一天同一餐次复制到自己。');
    }

    final session = _sessionEpoch;
    final day = _dateEpoch;
    _data = _data.copyWith(mealCopyBusy: true);
    final written = <MealEntry>[];
    try {
      if (hasPendingMealDeletion) {
        await flushPendingMealDeletion();
        if (!_currentSession(session)) return false;
      }
      for (final item in items) {
        if (!_currentDay(session, day)) break;
        try {
          final MealEntry entry;
          if (_data.isDemo) {
            entry = MealEntry(
              id: _uuid.v4(),
              date: date,
              mealType: targetMealType,
              foodId: null,
              name: item.name,
              grams: item.grams,
              calories: item.calories,
              protein: item.protein,
              carbs: item.carbs,
              fat: item.fat,
            );
          } else {
            entry = await _repo.createMealSnapshot(
              date: date,
              mealType: targetMealType,
              name: item.name,
              grams: item.grams,
              caloriesPer100g: NutritionMath.per100gFromTotal(
                item.calories,
                item.grams,
                max: 2000,
              ),
              proteinPer100g: NutritionMath.per100gFromTotal(
                item.protein,
                item.grams,
                max: 200,
              ),
              carbsPer100g: NutritionMath.per100gFromTotal(
                item.carbs,
                item.grams,
                max: 200,
              ),
              fatPer100g: NutritionMath.per100gFromTotal(
                item.fat,
                item.grams,
                max: 200,
              ),
            );
          }
          if (!_currentSession(session)) return false;
          written.add(entry);
        } catch (error) {
          if (!_currentSession(session)) return false;
          if (written.isNotEmpty) {
            _invalidateTrends();
            if (_currentDay(session, day)) {
              for (final entry in written) {
                _applyMealChange(entry.id, entry);
              }
              await _refreshAfterLibraryMeal(date, session, day);
            }
            throw ApiException(
              message:
                  '已复用 ${written.length}/${items.length} 项，「${item.name}」写入失败：${_err(error)}。',
            );
          }
          rethrow;
        }
      }
      if (!_currentSession(session)) return false;
      if (written.isNotEmpty) _invalidateTrends();
      if (!_currentDay(session, day)) {
        if (written.isNotEmpty && _data.selectedDate == date) {
          await selectDate(date);
        }
        return false;
      }
      for (final entry in written) {
        _applyMealChange(entry.id, entry);
      }
      await _refreshAfterLibraryMeal(date, session, day);
      return _currentDay(session, day);
    } finally {
      if (_currentSession(session)) _data = _data.copyWith(mealCopyBusy: false);
    }
  }

  Future<bool> retryUncertainMealCopy() async {
    final attempt = _data.uncertainMealCopy;
    if (attempt == null || _data.mealCopyBusy || _clearingRecords) return false;
    if (_data.selectedDate != attempt.targetDate) {
      throw const ApiException(message: '请先回到原日期核对复用记录。');
    }
    return _submitMealCopy(attempt);
  }

  Future<bool> _submitMealCopy(UncertainMealCopy attempt) async {
    final session = _sessionEpoch;
    final day = _dateEpoch;
    _data = _data.copyWith(mealCopyBusy: true);
    try {
      if (hasPendingMealDeletion) {
        await flushPendingMealDeletion();
        if (!_currentSession(session)) return false;
      }
      final List<MealEntry> entries;
      try {
        if (_data.isDemo) {
          entries = [
            for (final item in attempt.source.items)
              MealEntry(
                id: _uuid.v4(),
                date: attempt.targetDate,
                mealType: attempt.targetMealType,
                foodId: item.foodId,
                name: item.name,
                grams: item.grams,
                calories: item.calories,
                protein: item.protein,
                carbs: item.carbs,
                fat: item.fat,
              ),
          ];
        } else {
          entries = await _repo.copyMeal(
            requestId: attempt.requestId,
            date: attempt.targetDate,
            mealType: attempt.targetMealType,
            sourceDate: attempt.source.date,
            sourceMealType: attempt.source.mealType,
          );
        }
        if (entries.isEmpty) throw const ApiException(message: '复用结果待确认。');
      } catch (error) {
        if (!_currentSession(session)) return false;
        final status = error is ApiException ? error.statusCode : null;
        if (status != null && status >= 400 && status < 500 && status != 408) {
          if (status == 404 || status == 409) {
            _data = _data.copyWith(uncertainMealCopy: null);
            if (_data.selectedDate == attempt.targetDate) {
              await selectDate(attempt.targetDate);
            }
          }
          if (_currentDay(session, day)) rethrow;
        } else {
          _data = _data.copyWith(uncertainMealCopy: attempt);
        }
        return false;
      }
      if (!_currentSession(session)) return false;
      _invalidateTrends();
      _data = _data.copyWith(uncertainMealCopy: null);
      if (!_currentDay(session, day)) {
        // 用户已切走又切回。新发读取，避免较早的当日加载漏掉这次复制。
        if (_data.selectedDate == attempt.targetDate) {
          await selectDate(attempt.targetDate);
        }
        return false;
      }
      for (final entry in entries) {
        _applyMealChange(entry.id, entry);
      }
      await _refreshAfterLibraryMeal(attempt.targetDate, session, day);
      return _currentDay(session, day);
    } finally {
      if (_currentSession(session)) _data = _data.copyWith(mealCopyBusy: false);
    }
  }

  Future<void> verifyUncertainMealCopy() async {
    final attempt = _data.uncertainMealCopy;
    if (attempt == null ||
        attempt.targetDate != _data.selectedDate ||
        _data.mealCopyBusy ||
        _clearingRecords) {
      return;
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    final revision = _mealWriteRevision;
    _data = _data.copyWith(mealCopyBusy: true);
    try {
      final summary = await _repo.getSummary(attempt.targetDate);
      if (!_currentDay(session, day) || revision != _mealWriteRevision) return;
      _data = _data.copyWith(
        summary: summary,
        uncertainMealCopy: UncertainMealCopy(
          requestId: attempt.requestId,
          targetDate: attempt.targetDate,
          targetMealType: attempt.targetMealType,
          source: attempt.source,
          message: '请核对目标餐次。已入账可关闭提醒，尚未入账可用原编号重试。',
          summaryChecked: true,
        ),
      );
      unawaited(_persistSnapshot(summaryOverride: summary));
    } catch (_) {
      if (_currentDay(session, day)) rethrow;
    } finally {
      if (_currentSession(session)) _data = _data.copyWith(mealCopyBusy: false);
    }
  }

  Future<void> confirmUncertainMealCopy() async {
    final attempt = _data.uncertainMealCopy;
    if (attempt != null &&
        attempt.summaryChecked &&
        !_data.mealCopyBusy &&
        !_clearingRecords &&
        attempt.targetDate == _data.selectedDate &&
        _data.summary?.byMeal.any(
              (group) =>
                  group.mealType == attempt.targetMealType &&
                  group.entries.isNotEmpty,
            ) ==
            true) {
      final session = _sessionEpoch;
      final day = _dateEpoch;
      _data = _data.copyWith(uncertainMealCopy: null, mealCopyBusy: true);
      try {
        await Future.wait([
          loadRecentMeals(),
          if (!_data.isDemo) _readRecentFoods(session),
        ]);
      } catch (_) {
        if (_currentDay(session, day)) {
          _data = _data.copyWith(errorMessage: '餐食已确认入账，最近食物刷新失败。');
        }
      } finally {
        if (_currentSession(session)) {
          _data = _data.copyWith(mealCopyBusy: false);
        }
      }
    }
  }
}
