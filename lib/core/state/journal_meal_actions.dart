/// 食光日记核心餐食动作：快捷营养快照记餐、修改克数、跨餐次安全迁移与直接删除条目。
///
/// 对超时/5xx 写入结果统一转为 [MealSaveUnconfirmed] 并刷新当日摘要，避免用户误判失败后重复记餐；
/// 跨餐次移动严格采用「先创建目标快照、确认成功后再删原条目」的两阶段策略防止丢数据。
part of 'app_state.dart';

/// 食光日记餐食增删改与跨餐次迁移内部实现扩展。
extension JournalMealActions on BodyTraceController {
  /// 提交单条记餐请求：若遭遇超时（408）、断连或 5xx，先刷新当日摘要并抛出 [MealSaveUnconfirmed]。
  Future<MealEntry> _submitMealEntry(
    String date,
    MealType mealType,
    Future<MealEntry> request,
  ) async {
    final session = _sessionEpoch;
    try {
      final entry = await request;
      if (_currentSession(session)) _invalidateTrends();
      return entry;
    } on ApiException catch (error) {
      final status = error.statusCode;
      if (!_currentSession(session) ||
          (status != null && status != 408 && status < 500)) {
        rethrow;
      }
      _invalidateTrends();
      if (_data.selectedDate == date) {
        _mealWriteRevision++;
        await _refreshAfterMealWrite(date, session, _dateEpoch, '记餐结果待确认');
      }
      throw MealSaveUnconfirmed(date, mealType);
    }
  }

  /// 以每 100g 营养快照模式直接记录单条饮食（`POST /api/v1/meals` 模式 2），拒绝未来日期。
  Future<void> _logQuickSnapshotMealImpl({
    required MealType mealType,
    required String name,
    required double grams,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double carbsPer100g,
    required double fatPer100g,
  }) async {
    if (!_data.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords) {
      throw const ApiException(message: '当前正在清空记录，请稍后再试。');
    }
    if (BizDate.isFuture(_data.selectedDate, referenceToday: _data.today)) {
      throw const ApiException(message: '不能记录未来日期的饮食。');
    }
    if (!grams.isFinite || grams < 1 || grams > 5000) {
      throw const ApiException(message: '请填写 1–5000 之间的克数。');
    }

    final date = _data.selectedDate;
    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '请先登录。');
      }
    }
    final MealEntry entry;
    if (_data.isDemo) {
      entry = MealEntry(
        id: _uuid.v4(),
        date: date,
        mealType: mealType,
        name: name.trim(),
        grams: grams,
        calories: NutritionMath.scaleFromPer100g(caloriesPer100g, grams),
        protein: NutritionMath.scaleFromPer100g(proteinPer100g, grams),
        carbs: NutritionMath.scaleFromPer100g(carbsPer100g, grams),
        fat: NutritionMath.scaleFromPer100g(fatPer100g, grams),
      );
    } else {
      entry = await _submitMealEntry(
        date,
        mealType,
        _repo.createMealSnapshot(
          date: date,
          mealType: mealType,
          name: name,
          grams: grams,
          caloriesPer100g: caloriesPer100g,
          proteinPer100g: proteinPer100g,
          carbsPer100g: carbsPer100g,
          fatPer100g: fatPer100g,
        ),
      );
      if (!_currentDay(session, day)) return;
    }
    _applyMealChange(entry.id, entry);
    if (_data.isDemo) {
      await loadRecentMeals();
    } else {
      await Future.wait([
        _refreshAfterMealWrite(date, session, day, '餐食已保存'),
        loadRecentMeals(),
      ]);
    }
  }

  /// 更新已记录餐食条目的克数并按原营养基准等比缩放宏量营养素。
  Future<MealEntry> _updateMealGramsImpl({
    required MealEntry entry,
    required double nextGrams,
  }) async {
    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }
    }
    final MealEntry updated;
    if (_data.isDemo) {
      updated = entry.copyWith(
        grams: nextGrams,
        calories: NutritionMath.scaleSnapshotValue(
          previousValue: entry.calories,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
        protein: NutritionMath.scaleSnapshotValue(
          previousValue: entry.protein,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
        carbs: NutritionMath.scaleSnapshotValue(
          previousValue: entry.carbs,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
        fat: NutritionMath.scaleSnapshotValue(
          previousValue: entry.fat,
          previousGrams: entry.grams,
          nextGrams: nextGrams,
        ),
      );
    } else {
      updated = await _repo.updateMealGrams(
        entryId: entry.id,
        grams: nextGrams,
      );
      if (_currentSession(session)) _invalidateTrends();
      if (!_currentDay(session, day) || entry.date != _data.selectedDate) {
        return updated;
      }
    }
    _applyMealChange(updated.id, updated);
    if (!_data.isDemo) {
      await Future.wait([
        _refreshAfterMealWrite(entry.date, session, day, '份量已更新'),
        loadRecentMeals(),
      ]);
    }
    return updated;
  }

  /// 将单条餐食记录迁移至目标餐次：先创建目标餐次快照，确认入账后再删除原条目。
  ///
  /// 若目标创建成功但原条目删除失败（非 404），抛出 [MealMovePartialException] 提醒手动移除原条目。
  Future<MealEntry> _moveMealEntryImpl({
    required MealEntry entry,
    required MealType targetMealType,
  }) async {
    if (entry.mealType == targetMealType) return entry;
    if (!_data.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords || _data.mealClearBusy) {
      throw const ApiException(message: '当前正在清空记录，请稍后再试。');
    }
    if (BizDate.isFuture(entry.date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能修改未来日期的饮食记录。');
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }
    }

    final MealEntry created;
    if (_data.isDemo) {
      created = MealEntry(
        id: _uuid.v4(),
        date: entry.date,
        mealType: targetMealType,
        foodId: entry.foodId,
        name: entry.name,
        grams: entry.grams,
        calories: entry.calories,
        protein: entry.protein,
        carbs: entry.carbs,
        fat: entry.fat,
        createdAt: entry.createdAt,
      );
      if (entry.date == _data.selectedDate) {
        _applyMealChange(entry.id, null);
        _applyMealChange(created.id, created);
        await loadRecentMeals();
      }
      return created;
    }

    final caloriesPer100g = NutritionMath.per100gFromTotal(
      entry.calories,
      entry.grams,
      max: 2000,
    );
    final proteinPer100g = NutritionMath.per100gFromTotal(
      entry.protein,
      entry.grams,
      max: 200,
    );
    final carbsPer100g = NutritionMath.per100gFromTotal(
      entry.carbs,
      entry.grams,
      max: 200,
    );
    final fatPer100g = NutritionMath.per100gFromTotal(
      entry.fat,
      entry.grams,
      max: 200,
    );

    try {
      created = await _repo.createMealSnapshot(
        date: entry.date,
        mealType: targetMealType,
        name: entry.name,
        grams: entry.grams,
        caloriesPer100g: caloriesPer100g,
        proteinPer100g: proteinPer100g,
        carbsPer100g: carbsPer100g,
        fatPer100g: fatPer100g,
      );
    } on ApiException catch (error) {
      final status = error.statusCode;
      if (_currentSession(session) &&
          (status == null || status == 408 || status >= 500)) {
        _invalidateTrends();
        if (_data.selectedDate == entry.date) {
          _mealWriteRevision++;
          await _refreshAfterMealWrite(
            entry.date,
            session,
            day,
            '移动餐次结果待确认',
          );
        }
        throw ApiException(
          message:
              '移至${targetMealType.label}结果待确认，原${entry.mealType.label}记录未删除，请先返回食光页核对。',
        );
      }
      rethrow;
    }

    if (!_currentSession(session)) {
      throw const ApiException(message: '会话已变更，请重新操作。');
    }
    _invalidateTrends();

    try {
      await _repo.deleteMeal(entry.id);
    } catch (error) {
      final alreadyRemoved = error is ApiException && error.statusCode == 404;
      if (!alreadyRemoved) {
        if (_currentDay(session, day) && entry.date == _data.selectedDate) {
          _applyMealChange(created.id, created);
          await Future.wait([
            _refreshAfterMealWrite(entry.date, session, day, '已写入目标餐次'),
            loadRecentMeals(),
          ]);
        }
        throw MealMovePartialException(
          createdEntry: created,
          message:
              '已写入${targetMealType.label}，但移除原${entry.mealType.label}记录失败，请返回食光页手动删除原条目避免重复。',
        );
      }
    }

    if (!_currentSession(session)) {
      throw const ApiException(message: '会话已变更，请重新操作。');
    }
    if (!_currentDay(session, day) || entry.date != _data.selectedDate) {
      return created;
    }
    _applyMealChange(entry.id, null);
    _applyMealChange(created.id, created);
    await Future.wait([
      _refreshAfterMealWrite(entry.date, session, day, '餐次已更新'),
      loadRecentMeals(),
    ]);
    return created;
  }

  /// 立即删除指定 ID 的餐食条目（若该条目正处于延迟撤销窗口则直接冲刷提交）。
  Future<void> _deleteMealEntryImpl(String entryId) async {
    if (_pendingMealDelete?.entry.id == entryId) {
      await flushPendingMealDeletion();
      return;
    }
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    final date = _data.selectedDate;
    if (!_data.isDemo) {
      await _repo.deleteMeal(entryId);
      if (_currentSession(session)) _invalidateTrends();
      if (!_currentDay(session, day)) return;
    }
    _applyMealChange(entryId, null);
    if (!_data.isDemo) {
      await Future.wait([
        _refreshAfterMealWrite(date, session, day, '餐食已删除'),
        loadRecentMeals(),
        if (_data.foodsLoaded)
          _readRecentFoods(session).catchError((Object _) {}),
      ]);
    }
  }

  /// 餐食写入完成后拉取服务端最新当日摘要对账（含最新餐次 `version` 与照片签名链接）。
  Future<void> _refreshAfterMealWrite(
    String date,
    int session,
    int day,
    String confirmation,
  ) async {
    final cached = _data.summary;
    final revision = _mealWriteRevision;
    bool stillCurrent() =>
        _currentDay(session, day) &&
        _mealWriteRevision == revision &&
        identical(_data.summary, cached);
    try {
      final fresh = await _repo.getSummary(date);
      if (stillCurrent()) {
        _data = _data.copyWith(summary: fresh);
        unawaited(_persistSnapshot(summaryOverride: fresh));
      }
    } catch (_) {
      if (stillCurrent()) {
        _data = _data.copyWith(errorMessage: '$confirmation，日记刷新失败，请重试刷新。');
      }
    }
  }

  /// 在本地当日摘要中立即应用单条餐食新增、修改或删除，并重算总热量与三大营养素。
  void _applyMealChange(String id, MealEntry? saved) {
    _mealWriteRevision++;
    if (_data.isDemo) _invalidateTrends();
    final current = _data.summary;
    if (current == null || current.date != _data.selectedDate) return;
    final nextGroups = <MealGroup>[];
    for (final group in current.byMeal) {
      final entries = [...group.entries];
      final index = entries.indexWhere((entry) => entry.id == id);
      var changed = false;
      if (index >= 0) {
        changed = true;
        if (saved == null) {
          entries.removeAt(index);
        } else {
          entries[index] = saved;
        }
      } else if (saved != null && saved.mealType == group.mealType) {
        changed = true;
        entries.add(saved);
      }
      if (!changed) {
        nextGroups.add(group);
      } else {
        nextGroups.add(
          MealGroup(
            mealType: group.mealType,
            label: group.label,
            entries: entries,
            photos: group.photos,
            version: _data.isDemo
                ? _demoMealVersion(entries, group.photos)
                : null,
          ),
        );
      }
    }
    if (saved != null && !nextGroups.any((g) => g.mealType == saved.mealType)) {
      nextGroups.add(
        MealGroup(
          mealType: saved.mealType,
          label: saved.mealType.label,
          entries: [saved],
          photos: const [],
          version: _data.isDemo ? _demoMealVersion([saved], const []) : null,
        ),
      );
    }
    _commitSummaryGroups(current, nextGroups, loggedFoodId: saved?.foodId);
  }
}
