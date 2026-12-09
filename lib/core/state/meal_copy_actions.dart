/// 近 14 天历史餐次整餐原子复制（`POST /api/v1/meals/copy`）、局部子集挑拣复用与结果未知核对动作。
///
/// 整餐复制携带幂等 `requestId`，若遭遇超时或 5xx 则将请求固化为 [UncertainMealCopy]，
/// 支持用户先刷新目标餐卡核对入账情况，或使用原 `requestId` 无重复重试。
part of 'app_state.dart';

/// 整餐原子复制遭遇超时或 5xx 响应结果未知时保存的幂等重试与核对上下文。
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

  /// 用户是否已执行过一次目标日期摘要拉取核对。
  final bool summaryChecked;
}

/// 历史餐次整餐复制、局部挑拣复制与不确定结果恢复扩展动作。
extension MealCopyActions on BodyTraceController {
  /// 将近 14 天内的历史餐次 [source] 整餐原子复制到当前选中日期的 [targetMealType]。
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

  /// 将用户在历史餐次中局部挑拣的子集 [items] 逐条以营养快照方式复用到当前日期的 [targetMealType]。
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
          // 部分成功时先将已确认写入的条目应用至面板并刷新，再明确报告已完成比例与失败项。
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

  /// 使用挂起的原幂等 `requestId` 重试上次结果未知的整餐复制。
  Future<bool> retryUncertainMealCopy() async {
    final attempt = _data.uncertainMealCopy;
    if (attempt == null || _data.mealCopyBusy || _clearingRecords) return false;
    if (_data.selectedDate != attempt.targetDate) {
      throw const ApiException(message: '请先回到原日期核对复用记录。');
    }
    return _submitMealCopy(attempt);
  }

  /// 执行整餐原子复制请求：明确 4xx 时清除挂起态，超时/5xx 时保留 `uncertainMealCopy` 待核对。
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
        // 用户已切走又切回原日期时重新触发 selectDate，避免早期当日加载漏掉本次复制。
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

  /// 刷新目标日期摘要并将 `uncertainMealCopy` 标记为已拉取核对态（`summaryChecked: true`）。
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

  /// 用户核对确认目标餐次已入账后，关闭待确认提醒并补刷最近餐次与常吃食物。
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
