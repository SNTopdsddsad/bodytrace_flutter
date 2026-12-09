/// 个人食物库加载、标准食物参考库检索、食物 CRUD、从食物库记餐及近 14 天历史餐次拉取。
///
/// 标准参考食物首次记餐时先检索个人库是否已有同源副本，未存在则自动转存至个人库后再记餐；
/// 「最近常吃」按实际记餐动作时间前置更新，即使补记昨日饮食也立刻置顶方便连续记录。
part of 'app_state.dart';

/// 个人食物库管理、标准库转存记餐与近期餐次读取扩展动作。
extension FoodLibraryActions on BodyTraceController {
  /// 拉取个人食物目录与最近常吃食物列表，可选同步持久化至离线快照。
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

  /// 按关键词搜索权威标准食物参考成分库。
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

  /// 互斥执行食物库写入或基于食物库的记餐动作，维护 `foodWriteBusy` 锁状态。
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

  /// 将新增或更新后的 [food] 合入本地有序食物列表与最近食物缓存，并异步更新离线快照。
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

  /// 在个人食物库创建新食物并写入本地缓存。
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

  /// 公开新建个人食物接口。
  Future<FoodItem> createFood(FoodCreatePayload payload) =>
      _foodWrite((session) => _createLibraryFood(payload, session));

  /// 更新个人食物库中指定 [id] 的食物属性或收藏状态。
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

  /// 从个人食物库删除指定 [id] 的食物，并同步移出最近常吃列表。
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

  /// 校验当前记餐日期非未来日期且克数处于 `1–5000g` 合法区间。
  void _checkMealPortion(double grams) {
    if (BizDate.isFuture(_data.selectedDate, referenceToday: _data.today)) {
      throw const ApiException(message: '不能记录未来日期的饮食。');
    }
    if (!grams.isFinite || grams < 1 || grams > 5000) {
      throw const ApiException(message: '请填写 1–5000 之间的克数。');
    }
  }

  /// 从个人食物库选择 [food] 按指定克数记入当日 [mealType]。
  Future<void> logMealFromFood({
    required FoodItem food,
    required MealType mealType,
    required double grams,
  }) => _foodWrite((session) async {
    _checkMealPortion(grams);
    await _logLibraryFood(food, mealType, grams, session);
  });

  /// 从标准参考库选择 [reference] 记餐：自动复用或转存个人库副本后再写入当日餐次。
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

  /// 基于个人库食物 ID 提交记餐（`POST /api/v1/meals` 模式 1），并将该食物置顶至最近常吃列表。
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
    // 「最近常吃」始终按本次记录时间置顶，即便当前正在补记过往日期。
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

  /// 拉取以当前选中日期为终点的近 14 天历史餐次列表（供快捷复用面板展示）。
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

  /// 从服务端刷新最近常吃的前 12 项个人食物。
  Future<void> _readRecentFoods(int session) async {
    final load = ++_recentsLoad;
    final foods = await _repo.getRecentFoods();
    if (_currentSession(session) && load == _recentsLoad) {
      _data = _data.copyWith(recentFoods: foods.take(12).toList());
    }
  }

  /// 从食物库记餐或整餐复用成功后的并发刷新对账（读异常绝不伪装为记餐 POST 失败）。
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

/// 个人食物默认排序规则：收藏项优先，其次按名称字典序排列。
int _compareFoods(FoodItem a, FoodItem b) {
  if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
  return a.name.compareTo(b.name);
}
