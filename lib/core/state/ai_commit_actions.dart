/// AI 营养草稿批量入库/记餐提交、不确定状态（`foodUnknown` / `mealUnknown`）核对恢复与演示估算器。
///
/// 支持在提交中途发生切日或切餐次时暂停剩余批次并锁定 `pausedTarget`，防止草稿跨餐次误记；
/// 未来日期仅允许存入个人食物库，严格拦截未来日期饮食写入。
part of 'app_state.dart';

/// AI 营养草稿提交、未知结果对账恢复扩展动作。
extension AiCommitActions on BodyTraceController {
  /// 将用户勾选的 AI 营养草稿按序存入个人食物库并记录到指定餐次 [meal]。
  Future<void> commitAi(
    List<NutritionDraft> selected,
    MealType meal, {
    required bool Function() sameMeal,
  }) async {
    final chat = ai,
        epoch = _sessionEpoch,
        day = _dateEpoch,
        date = _data.selectedDate;
    if (chat.writing ||
        chat.generation != null ||
        !_data.isAuthenticated ||
        _clearingRecords) {
      return;
    }
    if (chat.pausedTarget != null && chat.pausedTarget != (date, meal)) {
      chat.error =
          '请回到 ${chat.pausedTarget!.$1} 的${chat.pausedTarget!.$2.label}继续本批提交。';
      notifyAi();
      return;
    }
    final future = BizDate.isFuture(date, referenceToday: _data.today);
    final targets = [
      for (final d in selected.toSet())
        if (chat.drafts.contains(d) &&
            d.editable &&
            d.validInput &&
            (!future || (d.personal == null && d.savedFood == null)))
          (
            draft: d,
            food: d.food,
            grams: d.grams,
            libraryId: (d.savedFood ?? d.personal)?.id,
            create:
                d.personal == null &&
                d.savedFood == null &&
                (future || d.saveToLibrary),
          ),
    ];
    if (targets.isEmpty) return;
    bool active() =>
        _currentDay(epoch, day) && identical(ai, chat) && sameMeal();
    chat.writing = true;
    chat.error = '';
    notifyAi();
    NutritionDraft? current;
    try {
      await _foodWrite((session) async {
        for (final item in targets) {
          // 若用户在异步等待期间切换了日期或目标餐次，暂停后续草稿并记录原目标。
          if (!active()) {
            chat.pausedTarget = (date, meal);
            break;
          }
          final d = item.draft;
          current = d;
          d.targetDate = date;
          d.targetMeal = meal;
          d.message = null;
          FoodItem? food;
          if (item.create) {
            try {
              d.savedFood = await _createLibraryFood(item.food, session);
              d.saveToLibrary = false;
              food = item.food.matchLibraryFood(d.savedFood);
            } on ApiException catch (e) {
              if (e.statusCode == null ||
                  e.statusCode == 408 ||
                  e.statusCode! >= 500) {
                d.status = DraftStatus.foodUnknown;
              }
              rethrow;
            }
            if (future) {
              d.status = DraftStatus.stored;
              d.message = '已存入我的食物库';
              continue;
            }
          } else if (item.libraryId != null) {
            final candidates = _data.isDemo
                ? _data.foods
                : await _repo.searchFoods(query: item.food.name);
            food = item.food.matchLibraryFood(
              candidates.where((f) => f.id == item.libraryId).firstOrNull,
            );
          }
          if (!active()) {
            chat.pausedTarget = (date, meal);
            break;
          }
          final double calories;
          try {
            if (food != null) {
              final entry = await _logLibraryFood(
                food,
                meal,
                item.grams,
                session,
              );
              calories = entry.calories;
            } else {
              await logQuickSnapshotMeal(
                mealType: meal,
                name: item.food.name,
                grams: item.grams,
                caloriesPer100g: item.food.calories,
                proteinPer100g: item.food.protein,
                carbsPer100g: item.food.carbs,
                fatPer100g: item.food.fat,
              );
              calories = NutritionMath.scaleFromPer100g(
                item.food.calories,
                item.grams,
              );
            }
          } on MealSaveUnconfirmed {
            d.status = DraftStatus.mealUnknown;
            rethrow;
          }
          d.status = DraftStatus.logged;
          d.selected = false;
          d.message =
              '已记入${meal.label} · ${NutritionMath.formatNumber(item.grams)}g · ${NutritionMath.formatNumber(calories)} kcal';
        }
      });
      if (active()) chat.pausedTarget = null;
    } catch (e) {
      if (_currentSession(epoch) && identical(ai, chat)) {
        chat.error = _aiMessage(e);
        chat.pausedTarget = (date, meal);
        final failed = current;
        if (failed != null && failed.editable) {
          failed.message = failed.savedFood == null
              ? chat.error
              : '已存入个人库，记餐失败：${chat.error}。修正后可直接重试。';
        }
      }
    } finally {
      if (_currentSession(epoch) && identical(chat, ai)) {
        chat.writing = false;
        notifyAi();
      }
    }
  }

  /// 拉取最新个人食物库供 `DraftStatus.foodUnknown` 状态下的用户核对是否已成功建库。
  Future<List<FoodItem>> aiReviewFoods() async {
    final epoch = _sessionEpoch;
    final foods = _data.isDemo ? _data.foods : await _repo.searchFoods();
    if (!_currentSession(epoch)) throw const AiError('账号已切换。');
    return foods;
  }

  /// 拉取草稿目标日期与餐次的最新饮食记录，供 `DraftStatus.mealUnknown` 状态下核对入账结果。
  Future<List<MealEntry>> aiReviewMeals(NutritionDraft d) async {
    final epoch = _sessionEpoch;
    final date = d.targetDate!;
    final summary = _data.isDemo
        ? _demoDays[date]
        : await _repo.getSummary(date);
    if (!_currentSession(epoch)) throw const AiError('账号已切换。');
    return summary?.byMeal
            .where((g) => g.mealType == d.targetMeal)
            .firstOrNull
            ?.entries ??
        [];
  }

  /// 根据用户核对结果将处于未知态的草稿收敛为已记餐、已入库或恢复为可重试待提交态。
  void reconcileAi(
    NutritionDraft d, {
    FoodItem? saved,
    bool mealFound = false,
  }) {
    if (!ai.drafts.contains(d) || ai.writing || ai.generation != null) return;
    if (d.status != DraftStatus.foodUnknown &&
        d.status != DraftStatus.mealUnknown) {
      return;
    }
    if (saved != null) {
      d.savedFood = saved;
      d.saveToLibrary = false;
    }
    d.status = mealFound
        ? DraftStatus.logged
        : saved != null &&
              BizDate.isFuture(d.targetDate!, referenceToday: _data.today)
        ? DraftStatus.stored
        : DraftStatus.pending;
    d.message = mealFound ? '已记入${d.targetMeal!.label}' : null;
    ai.error = '';
    notifyAi();
  }
}

/// 生成离线演示模式下的模拟 AI 营养估算与多轮追问修订结果。
NutritionEstimate _demoEstimate(
  String text,
  List<NutritionDraft> previous, {
  bool prefill = false,
  bool hasImage = false,
}) {
  NutritionDraft example(
    String name, {
    String? id,
    double? grams,
    bool skinless = false,
  }) {
    final egg = name.contains('蛋');
    final food = FoodCreatePayload(
      name: name,
      calories: egg
          ? 144
          : skinless
          ? 118
          : 135,
      protein: egg ? 13 : 8,
      carbs: egg ? 2 : 18,
      fat: egg
          ? 9
          : skinless
          ? 2
          : 4,
      servingGrams: egg ? 50 : 180,
    );
    return NutritionDraft(
      food: food,
      grams: grams ?? food.servingGrams!,
      previousId: id,
      basisChanged: skinless,
      assumption: '演示数据，按常见熟制份量估算。',
    );
  }

  final items = <NutritionDraft>[];
  if (previous.isEmpty) {
    if (prefill) {
      items.add(example(text));
    } else if (hasImage && text.isEmpty) {
      items.add(
        NutritionDraft(
          food: const FoodCreatePayload(
            name: '冰拿铁咖啡',
            calories: 48,
            protein: 2.6,
            carbs: 5.0,
            fat: 1.9,
            servingGrams: 300,
          ),
          grams: 300,
          assumption: '演示数据，结合餐照按常见中杯（300ml）估算。',
        ),
      );
    } else {
      for (final s
          in text
              .split(RegExp(r'加上|加|和|[、，,]'))
              .where((s) => s.trim().isNotEmpty)
              .take(12)) {
        items.add(example(String.fromCharCodes(s.trim().runes.take(50))));
      }
    }
  } else {
    for (final d in previous.where((d) => d.editable)) {
      if ((text.contains('不要') || text.contains('移除')) &&
          (text.contains(d.food.name) ||
              text.contains('全部') ||
              (text.contains('蛋') && d.food.name.contains('蛋')))) {
        continue;
      }
      items.add(
        example(
          d.food.name,
          id: d.id,
          grams: text.contains('半') ? (d.grams / 2).clamp(1, 5000) : d.grams,
          skinless: text.contains('去皮') || text.contains('少油'),
        ),
      );
    }
    if (text.contains('加') && text.contains('蛋')) items.add(example('煎蛋'));
  }
  return NutritionEstimate(
    items,
    reply: hasImage
        ? '已结合餐照生成演示草稿，请核对食物与克数。'
        : '已按常见份量生成演示草稿，请核对食物与克数。',
    replies: hasImage
        ? ['只喝了一半', '换成燕麦奶', '加一个牛角包']
        : ['只吃了半份', '去皮', '加一个煎蛋'],
    visionUsed: hasImage,
  );
}
