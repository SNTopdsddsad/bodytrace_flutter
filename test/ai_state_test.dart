import 'dart:async';
import 'dart:typed_data';
import 'package:bodytrace_flutter/core/ai/deepseek_client.dart';
import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Backend extends BodyTraceApiClient {
  _Backend() : super(baseUrl: AppConfig.defaultBaseUrl());
  String user = 'A';
  String serverToday = BizDate.today();
  ApiException? sessionError;
  bool loseFood = false, rejectMeal = false;
  int? loseMeal;
  final foods = <Map<String, dynamic>>[], writes = <Map<String, dynamic>>[];
  Completer<void>? foodGate;
  Completer<void>? foodLookupGate;
  @override
  Future<dynamic> getCancellable(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) => get(path, queryParameters: queryParameters);
  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    switch (path) {
      case '/api/auth/get-session':
        if (sessionError != null) throw sessionError!;
        return {
          'user': {'id': user, 'name': user},
        };
      case '/api/v1/foods':
        final matches = foods.map(Map<String, dynamic>.of).toList();
        if (queryParameters?.containsKey('q') == true &&
            foodLookupGate != null) {
          await foodLookupGate!.future;
        }
        return {'foods': matches};
      case '/api/v1/measurements':
        return {'today': serverToday};
      case '/api/v1/meals/recent':
        return {'meals': []};
      default:
        return {
          'date': queryParameters?['date'],
          'goals': <String, dynamic>{},
          'profile': <String, dynamic>{},
          'foods': [],
        };
    }
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/sign-out') return {};
    final json = Map<String, dynamic>.of(data! as Map<String, dynamic>);
    if (path == '/api/v1/foods') {
      final food = {'id': 'food-${foods.length}', ...json};
      foods.add(food);
      if (foodGate != null) await foodGate!.future;
      if (loseFood) throw const ApiException(statusCode: 503, message: '暂不可用');
      return {'food': food};
    }
    expect(path, '/api/v1/meals');
    writes.add(json);
    if (rejectMeal) throw const ApiException(statusCode: 400, message: '明确失败');
    if (writes.length == loseMeal) {
      throw const ApiException(statusCode: 408, message: '超时');
    }
    final basis = json['foodId'] == null
        ? json
        : foods.singleWhere((f) => f['id'] == json['foodId']);
    return {
      'entry': {
        'id': 'meal-${writes.length}',
        ...json,
        'name': basis['name'],
        for (final key in ['calories', 'protein', 'carbs', 'fat'])
          key: NutritionMath.scaleFromPer100g(
            (basis[key] as num).toDouble(),
            json['grams'],
          ),
      },
    };
  }
}

class _Probe extends DeepSeekClient {
  Completer<NutritionEstimate>? pending;
  CancelToken? token;
  Uint8List? lastImageBytes;
  List<NutritionDraft>? lastPrevious;
  void Function(AiStage stage)? lastOnStage;
  @override
  Future<void> testConnection(DeepSeekConfig config, CancelToken token) async {
    throw const AiError('密钥无效或已过期，请更新。');
  }

  @override
  Future<NutritionEstimate> estimate(
    DeepSeekConfig c,
    String text,
    CancelToken token, {
    List<NutritionDraft> previous = const [],
    List<FoodItem> personal = const [],
    List<ReferenceFoodItem> references = const [],
    List<Map<String, String>> history = const [],
    String? brand,
    Uint8List? imageBytes,
    void Function(AiStage stage)? onStage,
  }) {
    this.token = token;
    lastImageBytes = imageBytes;
    lastPrevious = List.of(previous);
    lastOnStage = onStage;
    return pending!.future;
  }
}

void main() {
  late MemoryKeyValueStore store;
  late _Backend api;
  late BodyTraceController ctrl;
  late _Probe probe;
  late DeepSeekConfig config;
  setUp(() async {
    store = MemoryKeyValueStore();
    api = _Backend();
    probe = _Probe();
    config = DeepSeekConfig(userId: 'A', apiKey: 'sample-only');
    ctrl = BodyTraceController(
      secureStore: store,
      apiClient: api,
      aiClient: probe,
      prefs: AppPreferences(null),
      snapshotCache: LocalSnapshotCache.memory(),
      autoBootstrap: false,
    );
    addTearDown(ctrl.dispose);
    await store.write(StorageKeys.authToken, 'bodytrace-test');
  });
  NutritionDraft draft({bool create = false}) => NutritionDraft(
    food: const FoodCreatePayload(name: '豆浆', calories: 45),
    grams: 250,
    saveToLibrary: create,
  );
  Future<void> submit() =>
      ctrl.commitAi(ctrl.ai.drafts, MealType.lunch, sameMeal: () => true);
  test('无归属旧 Key 删除，新配置通过验证后启用，其他账号不能继承', () async {
    await store.write(StorageKeys.deepSeekApiKey, 'legacy-example');
    await ctrl.bootstrap();
    expect(ctrl.legacyAiKey, isTrue);
    expect(ctrl.aiConfig, isNull);
    expect(await store.read(StorageKeys.deepSeekApiKey), isNull);
    await ctrl.setAiConfig(config);
    expect(await store.read(StorageKeys.deepSeekConfig), config.encode());
    api.user = 'B';
    await ctrl.bootstrap();
    expect(ctrl.aiConfig, isNull);
    expect(await store.read(StorageKeys.deepSeekConfig), isNull);
  });
  test('冷启动断网保留已绑定配置，区分两种 401', () async {
    await store.write(StorageKeys.deepSeekConfig, config.encode());
    api.sessionError = const ApiException(message: 'offline');
    await ctrl.bootstrap();
    expect(ctrl.aiConfig, isNull);
    expect(await store.read(StorageKeys.deepSeekConfig), config.encode());
    api.sessionError = null;
    await ctrl.bootstrap();
    expect(ctrl.aiConfig?.apiKey, 'sample-only');
    await expectLater(
      ctrl.probeAi(config, CancelToken()),
      throwsA(isA<AiError>()),
    );
    expect(ctrl.state.mode, AppSessionMode.live);
    expect(api.bearerToken, 'bodytrace-test');
    api.sessionError = const ApiException(statusCode: 401, message: 'expired');
    await ctrl.bootstrap();
    expect(ctrl.state.mode, AppSessionMode.signedOut);
    expect(await store.read(StorageKeys.deepSeekConfig), isNull);
  });
  test('退出或停止后迟到的模型回包不会写回', () async {
    await ctrl.bootstrap();
    await ctrl.setAiConfig(config);
    for (final logout in [false, true]) {
      probe.pending = Completer();
      probe.token = null;
      final pending = ctrl.sendAi('豆浆');
      while (probe.token == null) {
        await Future<void>.delayed(Duration.zero);
      }
      if (logout) {
        await ctrl.signOut();
      } else {
        ctrl.stopAi();
      }
      expect(probe.token!.isCancelled, isTrue);
      probe.pending!.complete(NutritionEstimate([draft()]));
      await pending;
      expect(ctrl.ai.drafts, isEmpty);
      expect(ctrl.ai.error, isEmpty);
    }
    expect(await store.read(StorageKeys.deepSeekConfig), isNull);
  });
  test('建食物已写入但丢回包，只有用户选中后才继续记餐', () async {
    await ctrl.bootstrap();
    final d = draft(create: true);
    ctrl.ai.drafts = [d];
    api.loseFood = true;
    await submit();
    await submit();
    expect(api.foods.length, 1);
    expect(api.writes, isEmpty);
    expect(d.status, DraftStatus.foodUnknown);
    ctrl.reconcileAi(d, saved: (await ctrl.aiReviewFoods()).single);
    await submit();
    expect(api.foods.length, 1);
    expect(api.writes.single['foodId'], 'food-0');
    expect(d.status, DraftStatus.logged);
  });
  for (final deleted in [false, true]) {
    test('提交前个人库${deleted ? "已删除并出现同名项" : "已修改热量"}，保留原草稿快照', () async {
      await ctrl.bootstrap();
      final d = draft();
      d.personal = await ctrl.createFood(d.food);
      ctrl.ai.drafts = [d];
      if (deleted) {
        api.foods.single['id'] = 'replacement-id';
      } else {
        api.foods.single['calories'] = 60;
      }
      await submit();
      final write = api.writes.single;
      expect(write['foodId'], isNull);
      expect(write['name'], '豆浆');
      expect(write['calories'], 45);
      expect(write['grams'], 250);
      expect(d.message, contains('112.5 kcal'));
      expect(d.status, DraftStatus.logged);
      expect(api.foods.length, 1);
    });
  }
  test('核对后到写入之间食物热量变化，成功提示使用服务端实记热量', () async {
    await ctrl.bootstrap();
    final d = draft();
    d.personal = await ctrl.createFood(d.food);
    ctrl.ai.drafts = [d];
    api.foodLookupGate = Completer();
    final run = submit();
    api.foods.single['calories'] = 60;
    api.foodLookupGate!.complete();
    await run;
    expect(api.writes.single['foodId'], d.personal!.id);
    expect(d.message, contains('150 kcal'));
  });
  test('提交前核对食物期间切餐次，停止本批记餐', () async {
    await ctrl.bootstrap();
    final d = draft();
    d.personal = await ctrl.createFood(d.food);
    ctrl.ai.drafts = [d, draft()];
    api.foodLookupGate = Completer();
    var sameMeal = true;
    final run = ctrl.commitAi(
      ctrl.ai.drafts,
      MealType.lunch,
      sameMeal: () => sameMeal,
    );
    sameMeal = false;
    api.foodLookupGate!.complete();
    await run;
    expect(api.writes, isEmpty);
    expect(
      ctrl.ai.drafts.every((d) => d.status == DraftStatus.pending),
      isTrue,
    );
    expect(ctrl.ai.pausedTarget, (ctrl.state.selectedDate, MealType.lunch));
  });
  for (final edit in [false, true]) {
    test('已建库明确记餐失败后重试，修改基准 $edit', () async {
      await ctrl.bootstrap();
      final d = draft(create: true);
      ctrl.ai.drafts = [d];
      api.rejectMeal = true;
      await submit();
      expect(d.savedFood?.id, 'food-0');
      api.rejectMeal = false;
      if (edit) {
        d.food = const FoodCreatePayload(name: '豆浆', calories: 60);
      } else {
        d.grams = 125;
      }
      await submit();
      expect(api.foods.single['calories'], 45);
      expect(api.writes.last['foodId'], edit ? null : 'food-0');
      if (edit) {
        expect(api.writes.last['calories'], 60);
      } else {
        expect(api.writes.last['grams'], 125);
      }
    });
  }
  test('批量确认 A、核对 B、C 未提交；核对后仅提交 C', () async {
    await ctrl.bootstrap();
    ctrl.ai.drafts = [draft(), draft(), draft()];
    api.loseMeal = 2;
    await Future.wait([submit(), submit()]);
    expect(api.writes.length, 2);
    expect(ctrl.ai.drafts.map((d) => d.status), [
      DraftStatus.logged,
      DraftStatus.mealUnknown,
      DraftStatus.pending,
    ]);
    ctrl.reconcileAi(ctrl.ai.drafts[1], mealFound: true);
    await submit();
    expect(api.writes.length, 3);
    expect(ctrl.ai.drafts.every((d) => d.status == DraftStatus.logged), isTrue);
  });
  test('建库等待期间切换业务日期后，目标日不会收到原批次记餐', () async {
    await ctrl.bootstrap();
    final original = ctrl.state.selectedDate;
    final first = draft(create: true);
    ctrl.ai.drafts = [first, draft()];
    api.foodGate = Completer();
    final run = submit();
    while (api.foods.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    await ctrl.selectDate(BizDate.shift(original, -1));
    api.foodGate!.complete();
    await run;
    expect(first.savedFood?.id, 'food-0');
    expect(api.writes, isEmpty);
    await submit();
    expect(api.writes, isEmpty);
    await ctrl.selectDate(original);
    await submit();
    expect(api.writes.map((entry) => entry['date']), [original, original]);
  });
  test('所选日期晚于业务今日只建库，不发记餐请求', () async {
    api.serverToday = BizDate.shift(BizDate.today(), -1);
    await ctrl.bootstrap();
    final item = draft();
    ctrl.ai.drafts = [item];
    await submit();
    await submit();
    expect(ctrl.state.today, api.serverToday);
    expect(item.status, DraftStatus.stored);
    expect(api.foods.length, 1);
    expect(api.writes, isEmpty);
  });
  test('切换服务端后移除已绑定配置和内存草稿', () async {
    await ctrl.bootstrap();
    await ctrl.setAiConfig(config);
    ctrl.ai.drafts = [draft()];
    await ctrl.updateBaseUrl('https://another.example');
    expect(ctrl.aiConfig, isNull);
    expect(ctrl.ai.drafts, isEmpty);
    expect(await store.read(StorageKeys.deepSeekConfig), isNull);
  });
  test('建库等待期间切餐次，保留已建食物，原批次等待原目标', () async {
    await ctrl.bootstrap();
    final d = draft(create: true);
    ctrl.ai.drafts = [d, draft()];
    api.foodGate = Completer();
    bool same = true;
    final run = ctrl.commitAi(
      ctrl.ai.drafts,
      MealType.lunch,
      sameMeal: () => same,
    );
    while (api.foods.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    same = false;
    api.foodGate!.complete();
    await run;
    expect(d.savedFood?.id, 'food-0');
    expect(api.writes, isEmpty);
    await ctrl.commitAi(ctrl.ai.drafts, MealType.dinner, sameMeal: () => true);
    expect(api.writes, isEmpty);
    await submit();
    expect(api.writes.map((w) => w['mealType']), ['lunch', 'lunch']);
    expect(api.foods.length, 1);
  });
  test('视觉模型支持纯图片估算与阶段状态同步，纯文本模型无文字时温和拦截', () async {
    await ctrl.bootstrap();
    await ctrl.setAiConfig(config);
    final photo = Uint8List.fromList([9, 8, 7]);
    await ctrl.sendAi('', imageBytes: photo);
    expect(ctrl.ai.error, contains('不支持识图'));
    expect(ctrl.ai.stage, AiStage.idle);

    final visionConfig = DeepSeekConfig(
      userId: 'A',
      provider: AiProviderPreset.openaiCompatible,
      baseUrl: 'https://api.openai.com/v1',
      apiKey: 'vision-key',
      model: 'gpt-4o-mini',
      supportsVision: true,
    );
    await ctrl.setAiConfig(visionConfig);
    probe.pending = Completer();
    probe.token = null;
    final run = ctrl.sendAi('', imageBytes: photo);
    while (probe.token == null) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(probe.lastImageBytes, photo);
    expect(ctrl.ai.requestUsesVision, isTrue);
    probe.lastOnStage?.call(AiStage.estimating);
    expect(ctrl.ai.stage, AiStage.estimating);
    probe.pending!.complete(
      NutritionEstimate(
        [draft()],
        reply: '已看图识别豆浆',
        visionUsed: true,
        searchWarning: searchFallbackWarning,
      ),
    );
    await run;
    expect(ctrl.ai.stage, AiStage.idle);
    expect(ctrl.ai.visionUsed, isTrue);
    expect(ctrl.ai.searchWarning, searchFallbackWarning);
    expect(ctrl.ai.history.first['content'], '📷 看图估卡');

    // Settled drafts auto-reset when starting another estimation in the same session.
    ctrl.ai.drafts.single.status = DraftStatus.logged;
    probe.pending = Completer();
    probe.token = null;
    final secondRun = ctrl.sendAi('', imageBytes: photo);
    while (probe.token == null) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(probe.lastPrevious, isEmpty);
    probe.pending!.complete(
      NutritionEstimate([draft()], reply: '新一轮估算', visionUsed: true),
    );
    await secondRun;
    expect(ctrl.ai.drafts, hasLength(1));
    expect(ctrl.ai.drafts.single.status, DraftStatus.pending);
    expect(ctrl.ai.history, hasLength(2));
  });
}
