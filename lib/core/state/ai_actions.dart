part of 'app_state.dart';

class AiConversation {
  List<NutritionDraft> drafts = [];
  List<WebSource> sources = [];
  List<String> replies = [];
  final history = <Map<String, String>>[];
  String input = '', reply = '', error = '', searchWarning = '';
  bool webSearchUsed = false;
  bool visionUsed = false;
  bool requestUsesVision = false;
  AiStage stage = AiStage.idle;
  CancelToken? generation;
  bool writing = false;
  (String, MealType)? pausedTarget;
}

extension AiActions on BodyTraceController {
  AiConversation get ai => _conversation;
  DeepSeekConfig? get aiConfig => _aiConfig;
  bool get legacyAiKey => _legacyAiKey;
  bool get isAiSessionSettled =>
      ai.drafts.isNotEmpty &&
      ai.drafts.every(
        (d) => d.status == DraftStatus.logged || d.status == DraftStatus.stored,
      );
  void notifyAi() =>
      _data = _data.copyWith(deepSeekKeyConfigured: _aiConfig != null);

  bool resetAiConversationIfSettled({bool notify = true}) {
    if (!mounted || ai.writing || ai.generation != null || !isAiSessionSettled) {
      return false;
    }
    ai.generation?.cancel();
    _conversation = AiConversation();
    if (notify) notifyAi();
    return true;
  }

  void _resetAiMemory() {
    for (final request in _aiRequests.toList()) {
      request.cancel();
    }
    _aiRequests.clear();
    _conversation.generation = null;
    _aiConfig = null;
    _conversation = AiConversation();
  }

  Future<void> _removeLegacyAiKeys() async {
    for (final key in [
      StorageKeys.deepSeekApiKey,
      StorageKeys.deepSeekBaseUrl,
      StorageKeys.deepSeekModel,
    ]) {
      if (await _secureStore.read(key) != null) {
        if (key == StorageKeys.deepSeekApiKey) _legacyAiKey = true;
        await _secureStore.delete(key);
      }
    }
  }

  Future<void> _restoreAiConfig(String owner, int epoch) =>
      _changeAuthStorage(() async {
        final raw = await _secureStore.read(StorageKeys.deepSeekConfig);
        if (!_currentSession(epoch)) return;
        if (_data.user != null && _data.user!.id != owner) _resetAiMemory();
        _aiConfig = DeepSeekConfig.restore(raw, owner);
        if (raw != null && _aiConfig == null) {
          await _secureStore.delete(StorageKeys.deepSeekConfig);
        }
      });
  Future<void> setAiConfig(DeepSeekConfig? config) async {
    final epoch = _sessionEpoch;
    if (!_data.isAuthenticated ||
        (config != null && config.userId != _data.user?.id)) {
      throw const AiError('账号已切换。');
    }
    if (ai.writing) throw const AiError('请等待本次记餐完成。');
    if (!_data.isDemo) {
      await _changeAuthStorage(() async {
        if (!_currentSession(epoch)) return;
        if (config == null) {
          await _secureStore.delete(StorageKeys.deepSeekConfig);
        } else {
          await _secureStore.write(StorageKeys.deepSeekConfig, config.encode());
        }
      });
    }
    if (!_currentSession(epoch)) return;
    for (final request in _aiRequests.toList()) {
      request.cancel();
    }
    ai.generation = null;
    _aiConfig = config;
    _legacyAiKey = false;
    notifyAi();
  }

  Future<T> _withAiRequest<T>(
    CancelToken token,
    int seconds,
    Future<T> Function() run,
  ) async {
    if (!_data.isAuthenticated || token.isCancelled) {
      throw const AiError('已停止生成');
    }
    final epoch = _sessionEpoch;
    _aiRequests.add(token);
    try {
      final result =
          await Future.any<T>([
            run(),
            token.whenCancel.then<T>((_) => throw const AiError('已停止生成')),
          ]).timeout(
            Duration(seconds: seconds),
            onTimeout: () {
              token.cancel();
              throw AiError(
                _aiConfig?.isOfficialDeepSeek ?? true
                    ? 'DeepSeek 响应超时，请重试。'
                    : 'AI 服务响应超时，请重试。',
              );
            },
          );
      if (token.isCancelled || !_currentSession(epoch)) {
        throw const AiError('已停止生成');
      }
      return result;
    } finally {
      _aiRequests.remove(token);
    }
  }

  Future<void> probeAi(DeepSeekConfig config, CancelToken token) =>
      _withAiRequest(token, 15, () async {
        if (config.userId != _data.user?.id) throw const AiError('账号已切换。');
        if (!_data.isDemo) await _aiClient.testConnection(config, token);
      });
  DeepSeekConfig get _requiredConfig =>
      _aiConfig ?? (throw const AiError('请先配置 AI 模型与本机 API Key。'));
  Future<NutritionEstimate> prefillAi(
    String name,
    String brand,
    CancelToken token,
  ) => _withAiRequest(token, 30, () async {
    if (_data.isDemo) {
      await Future<void>.delayed(const Duration(milliseconds: 180));
      return _demoEstimate(name, [], prefill: true);
    }
    return _aiClient.estimate(_requiredConfig, name, token, brand: brand);
  });
  void stopAi() {
    ai.generation?.cancel();
    ai.generation = null;
    ai.stage = AiStage.idle;
    ai.requestUsesVision = false;
    notifyAi();
  }

  void newAiConversation() {
    if (ai.writing ||
        ai.drafts.any(
          (d) =>
              d.status == DraftStatus.foodUnknown ||
              d.status == DraftStatus.mealUnknown,
        )) {
      return;
    }
    ai.generation?.cancel();
    _conversation = AiConversation();
    notifyAi();
  }

  Future<void> sendAi(String raw, {Uint8List? imageBytes}) async {
    final text = raw.trim();
    if ((text.isEmpty && imageBytes == null) ||
        ai.generation != null ||
        ai.writing) {
      return;
    }
    if (isAiSessionSettled) {
      resetAiConversationIfSettled(notify: false);
    }
    final chat = ai;
    final token = CancelToken();
    final useVision =
        imageBytes != null && (_data.isDemo || (_aiConfig?.supportsVision ?? false));
    chat.input = text;
    chat.error = '';
    chat.searchWarning = '';
    chat.generation = token;
    chat.requestUsesVision = useVision;
    chat.stage = useVision ? AiStage.preparingImage : AiStage.searching;
    notifyAi();
    try {
      final result = await _withAiRequest(token, 45, () async {
        if (_data.isDemo) {
          chat.stage = useVision ? AiStage.estimating : AiStage.searching;
          notifyAi();
          await Future<void>.delayed(const Duration(milliseconds: 180));
          return _demoEstimate(text, chat.drafts, hasImage: useVision);
        }
        final config = _requiredConfig;
        if (imageBytes != null && !config.supportsVision && text.isEmpty) {
          throw const AiError('当前模型不支持识图，请补充文字描述或切换支持视觉的模型。');
        }
        var foods = _data.foods;
        final terms = text.isEmpty
            ? const <String>[]
            : extractReferenceSearchTerms(text);
        if (!_data.foodsLoaded || terms.isNotEmpty) {
          chat.stage = AiStage.searching;
          notifyAi();
        }
        final references = await Future.wait([
          if (!_data.foodsLoaded)
            _repo
                .searchFoods(cancelToken: token)
                .then((result) {
                  foods = result;
                  return <ReferenceFoodItem>[];
                })
                .onError<ApiException>((e, stack) {
                  if (e.isUnauthorized || token.isCancelled) throw e;
                  return <ReferenceFoodItem>[];
                }),
          for (final term in terms)
            _repo
                .searchReferenceFoods(term, cancelToken: token)
                .onError<ApiException>((e, stack) {
                  if (e.isUnauthorized || token.isCancelled) throw e;
                  return <ReferenceFoodItem>[];
                }),
        ], eagerError: true);
        if (token.isCancelled) throw const AiError('已停止生成');
        final byCode = {
          for (final f in references.expand((r) => r)) f.foodCode: f,
        };
        return _aiClient.estimate(
          config,
          text,
          token,
          personal: selectPersonalFoodContext(text, foods, chat.drafts),
          previous: chat.drafts,
          history: chat.history,
          references: byCode.values.take(10).toList(),
          imageBytes: config.supportsVision ? imageBytes : null,
          onStage: (stage) {
            if (chat.generation == token && chat == ai && chat.stage != stage) {
              chat.stage = stage;
              notifyAi();
            }
          },
        );
      });
      if (chat.generation != token || chat != ai) return;
      chat.drafts = chat.drafts.isEmpty
          ? result.items
          : revisePendingDrafts(chat.drafts, result.items);
      chat.reply = result.reply;
      chat.sources = result.sources;
      chat.searchWarning = result.searchWarning ?? '';
      chat.webSearchUsed = result.webSearchUsed;
      chat.visionUsed = result.visionUsed;
      chat.replies = result.replies;
      final historyPrompt = result.visionUsed
          ? (text.isEmpty ? '📷 看图估卡' : '📷 看图估卡 · $text')
          : text;
      chat.history.addAll([
        {'role': 'user', 'content': historyPrompt},
        {'role': 'assistant', 'content': result.reply},
      ]);
      if (chat.history.length > 6) {
        chat.history.removeRange(0, chat.history.length - 6);
      }
      chat.input = '';
    } catch (e) {
      if (chat.generation == token && chat == ai) chat.error = _aiMessage(e);
    } finally {
      if (chat.generation == token && chat == ai) {
        chat.generation = null;
        chat.stage = AiStage.idle;
        chat.requestUsesVision = false;
        notifyAi();
      }
    }
  }

  String _aiMessage(Object e) => e is AiError
      ? e.message
      : e is ApiException
      ? e.message
      : '操作失败，请重试。';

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

  Future<List<FoodItem>> aiReviewFoods() async {
    final epoch = _sessionEpoch;
    final foods = _data.isDemo ? _data.foods : await _repo.searchFoods();
    if (!_currentSession(epoch)) throw const AiError('账号已切换。');
    return foods;
  }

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
