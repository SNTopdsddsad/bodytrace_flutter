part of 'app_state.dart';

extension FoodLibraryActions on BodyTraceController {
  Future<void> loadFoods({bool persistToDisk = true}) async {
    if (!mounted || !_data.isAuthenticated || _data.isDemo) return;
    final session = _sessionEpoch;
    final load = ++_catalogLoad;
    final recent = ++_recentsLoad;
    final lists = await Future.wait([
      _repo.searchFoods(),
      _repo.getRecentFoods(),
    ]);
    if (!mounted || !_currentSession(session) || load != _catalogLoad) return;
    _data = _data.copyWith(
      foods: lists[0],
      foodsLoaded: true,
      recentFoods: recent == _recentsLoad
          ? lists[1].take(12).toList()
          : _data.recentFoods,
    );
    if (persistToDisk) {
      unawaited(_persistSnapshot());
    } else {
      _updateMemorySnapshotFoods();
    }
  }

  Future<List<ReferenceFoodItem>> searchReferenceFoods(String query) async {
    final term = query.trim();
    if (term.isEmpty || !_data.isAuthenticated) return const [];
    if (_data.isDemo) {
      return _demoReferenceFoods
          .where((food) => food.name.contains(term))
          .toList();
    }
    final session = _sessionEpoch;
    final foods = await _repo.searchReferenceFoods(term);
    return _currentSession(session) ? foods : const [];
  }

  Future<T> _foodWrite<T>(Future<T> Function(int session) action) async {
    if (!_data.isAuthenticated || _data.foodWriteBusy || _clearingRecords) {
      throw const ApiException(message: '当前无法提交，请等待本次操作完成。');
    }
    final session = _sessionEpoch;
    _data = _data.copyWith(foodWriteBusy: true);
    try {
      return await action(session);
    } finally {
      if (_currentSession(session)) {
        _data = _data.copyWith(foodWriteBusy: false);
      }
    }
  }

  void _rememberFood(FoodItem food) {
    _catalogLoad++;
    _recentsLoad++;
    final foods = [..._data.foods.where((item) => item.id != food.id), food]
      ..sort(_compareFoods);
    _data = _data.copyWith(
      foods: foods,
      recentFoods: [
        for (final item in _data.recentFoods) item.id == food.id ? food : item,
      ],
    );
    unawaited(_persistSnapshot());
  }

  Future<FoodItem> _createLibraryFood(
    FoodCreatePayload payload,
    int session,
  ) async {
    final json = payload.toJson();
    final food = _data.isDemo
        ? FoodItem.fromJson({...json, 'id': _uuid.v4()})
        : await _repo.createFood(payload);
    if (!_currentSession(session)) throw const ApiException(message: '账号已切换。');
    _rememberFood(food);
    return food;
  }

  Future<FoodItem> createFood(FoodCreatePayload payload) =>
      _foodWrite((session) => _createLibraryFood(payload, session));

  Future<FoodItem> updateFood(String id, FoodPatchPayload patch) => _foodWrite((
    session,
  ) async {
    final json = patch.toJson();
    final FoodItem saved;
    if (_data.isDemo) {
      final current = _data.foods.firstWhere((food) => food.id == id);
      saved = FoodItem.fromJson({
        'id': id,
        'name': current.name,
        'brand': current.brand,
        'calories': current.calories,
        'protein': current.protein,
        'carbs': current.carbs,
        'fat': current.fat,
        'servingGrams': current.servingGrams,
        'isFavorite': current.isFavorite,
        ...json,
      });
    } else {
      saved = await _repo.updateFood(id, patch);
    }
    if (!_currentSession(session)) throw const ApiException(message: '账号已切换。');
    _rememberFood(saved);
    return saved;
  });

  Future<void> deleteFood(String id) => _foodWrite((session) async {
    if (!_data.isDemo) await _repo.deleteFood(id);
    if (!_currentSession(session)) return;
    _catalogLoad++;
    _recentsLoad++;
    _data = _data.copyWith(
      foods: _data.foods.where((item) => item.id != id).toList(),
      recentFoods: _data.recentFoods.where((item) => item.id != id).toList(),
    );
    if (_data.isDemo) {
      await loadRecentMeals();
    } else {
      unawaited(_persistSnapshot());
    }
  });

  void _checkMealPortion(double grams) {
    if (BizDate.isFuture(_data.selectedDate, referenceToday: _data.today)) {
      throw const ApiException(message: '不能记录未来日期的饮食。');
    }
    if (!grams.isFinite || grams < 1 || grams > 5000) {
      throw const ApiException(message: '请填写 1–5000 之间的克数。');
    }
  }

  Future<void> logMealFromFood({
    required FoodItem food,
    required MealType mealType,
    required double grams,
  }) => _foodWrite((session) async {
    _checkMealPortion(grams);
    await _logLibraryFood(food, mealType, grams, session);
  });

  Future<void> logReferenceFood({
    required ReferenceFoodItem reference,
    required MealType mealType,
    required double grams,
  }) => _foodWrite((session) async {
    _checkMealPortion(grams);
    final day = _dateEpoch;
    final candidates = _data.isDemo
        ? _data.foods
        : await _repo.searchFoods(query: reference.name);
    if (!_currentDay(session, day)) {
      throw const ApiException(message: '账号或记餐日期已切换。');
    }
    var food = findReferenceCopy(candidates, reference);
    if (food == null) {
      food = await _createLibraryFood(referenceFoodValues(reference), session);
    } else if (!_data.isDemo) {
      _rememberFood(food);
    }
    try {
      if (!_currentDay(session, day)) {
        throw const ApiException(message: '记餐日期已切换。');
      }
      await _logLibraryFood(food, mealType, grams, session);
    } on MealSaveUnconfirmed {
      rethrow;
    } catch (error) {
      if (!_currentSession(session)) rethrow;
      throw ApiException(message: '已转存至食物库，记餐未完成：${_err(error)}。可从个人库核对后重试。');
    }
  });

  Future<MealEntry> _logLibraryFood(
    FoodItem food,
    MealType mealType,
    double grams,
    int session,
  ) async {
    final date = _data.selectedDate;
    if (hasPendingMealDeletion) {
      await flushPendingMealDeletion();
      if (!_currentSession(session)) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }
    }
    final entry = _data.isDemo
        ? MealEntry(
            id: _uuid.v4(),
            date: date,
            mealType: mealType,
            foodId: food.id,
            name: food.name,
            grams: grams,
            calories: NutritionMath.scaleFromPer100g(food.calories, grams),
            protein: NutritionMath.scaleFromPer100g(food.protein, grams),
            carbs: NutritionMath.scaleFromPer100g(food.carbs, grams),
            fat: NutritionMath.scaleFromPer100g(food.fat, grams),
          )
        : await _submitMealEntry(
            date,
            mealType,
            _repo.createMealFromFood(
              date: date,
              mealType: mealType,
              foodId: food.id,
              grams: grams,
            ),
          );
    if (!_currentSession(session)) return entry;
    // "Recently eaten" is ordered by recording time, even when backfilling yesterday.
    _recentsLoad++;
    _data = _data.copyWith(
      recentFoods: [
        food,
        ..._data.recentFoods.where((it) => it.id != food.id),
      ].take(12).toList(),
    );
    final selectedDate = _data.selectedDate;
    if (selectedDate == date) {
      _applyMealChange(entry.id, entry);
      await _refreshAfterLibraryMeal(date, session, _dateEpoch);
    } else if (date.compareTo(selectedDate) < 0 &&
        date.compareTo(BizDate.shift(selectedDate, -13)) >= 0) {
      await loadRecentMeals();
    }
    return entry;
  }

  Future<void> loadRecentMeals() async {
    if (!_data.isAuthenticated) return;
    final load = ++_historyLoad;
    final session = _sessionEpoch;
    final day = _dateEpoch;
    final date = _data.selectedDate;
    try {
      final meals = _data.isDemo
          ? _demoMealHistory(date, _demoDays, _data.foods)
          : await _repo.getRecentMeals(date: date, days: 14);
      if (_currentDay(session, day) && load == _historyLoad) {
        _data = _data.copyWith(
          recentMeals: meals,
          recentMealsDate: date,
          recentMealsError: null,
        );
      }
    } catch (error) {
      if (_currentDay(session, day) && load == _historyLoad) {
        _data = _data.copyWith(recentMealsError: _err(error));
      }
    }
  }

  Future<void> _readRecentFoods(int session) async {
    final load = ++_recentsLoad;
    final foods = await _repo.getRecentFoods();
    if (_currentSession(session) && load == _recentsLoad) {
      _data = _data.copyWith(recentFoods: foods.take(12).toList());
    }
  }

  Future<void> _refreshAfterLibraryMeal(
    String date,
    int session,
    int day,
  ) async {
    if (!_currentDay(session, day)) return;
    if (_data.isDemo) {
      await loadRecentMeals();
      return;
    }
    // An acknowledged write is never reported as a failed POST if a read fails.
    try {
      await Future.wait([
        _refreshAfterMealWrite(date, session, day, '餐食已保存'),
        _readRecentFoods(session),
        loadRecentMeals(),
      ]);
    } catch (_) {
      if (_currentDay(session, day)) {
        _data = _data.copyWith(errorMessage: '餐食已保存，最近食物刷新失败，请刷新核对。');
      }
    }
  }
}

int _compareFoods(FoodItem a, FoodItem b) {
  if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
  return a.name.compareTo(b.name);
}
