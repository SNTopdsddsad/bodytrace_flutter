import 'dart:convert';
import 'dart:typed_data';
import 'package:bodytrace_flutter/core/ai/deepseek_client.dart';
import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/debug_log_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

final row = <String, dynamic>{
  'name': '豆浆',
  'grams': 250,
  'per100g': {'calories': 31, 'protein': 3, 'carbs': 2, 'fat': 1},
};
Map<String, dynamic> completion(Object value) => {
  'choices': [
    {
      'message': {'content': jsonEncode(value)},
    },
  ],
};

class _Adapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  late (int, Object) Function(RequestOptions) reply;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(o);
    final (status, data) = reply(o);
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _PassThroughPreparer extends MealPhotoPreparer {
  int visionCalls = 0;
  @override
  Future<Uint8List> prepareForVision(Uint8List source) async {
    visionCalls++;
    return Uint8List.fromList([0xFF, 0xD8, ...source]);
  }
}

void main() {
  final c = DeepSeekConfig(
    userId: 'owner',
    apiKey: 'test-only-placeholder',
    model: 'deepseek-chat',
  );
  late _Adapter http;
  late _PassThroughPreparer preparer;
  late DeepSeekClient client;
  setUp(() {
    http = _Adapter();
    preparer = _PassThroughPreparer();
    client = DeepSeekClient(adapter: http, photoPreparer: preparer);
    DebugLogStore.instance.clear();
  });
  tearDown(() => client.close());
  test('官方路径、兼容路径、模型原样保留与账号绑定恢复', () {
    for (final suffix in ['', '/v1', '/beta']) {
      expect(
        normalizeDeepSeekBaseUrl('$officialDeepSeek$suffix/chat/completions/'),
        '$officialDeepSeek$suffix',
      );
    }
    for (final input in [
      'http://api.deepseek.com',
      'https://other.example',
      'https://a@api.deepseek.com',
      '$officialDeepSeek/v1?x=1',
      '$officialDeepSeek/#x',
      '$officialDeepSeek:444',
      '$officialDeepSeek/other',
    ]) {
      expect(() => normalizeDeepSeekBaseUrl(input), throwsA(isA<AiError>()));
    }
    expect(
      normalizeOpenAiCompatibleBaseUrl(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions/',
      ),
      'https://dashscope.aliyuncs.com/compatible-mode/v1',
    );
    expect(
      normalizeOpenAiCompatibleBaseUrl('https://api.example.com:8443/v1/'),
      'https://api.example.com:8443/v1',
    );
    for (final bad in [
      'http://api.openai.com/v1',
      'https://user:pass@api.openai.com/v1',
      'https://api.openai.com/v1?foo=bar',
      'https://api.openai.com/v1#frag',
      'https://api.openai.com/v1/../secret',
      'https:///v1',
    ]) {
      expect(
        () => normalizeOpenAiCompatibleBaseUrl(bad),
        throwsA(isA<AiError>()),
      );
    }
    expect(maskApiKey('123456789'), '123••••••6789');
    expect(maskApiKey('1234'), '••••34');
    // Explicit deepseek-chat is preserved verbatim; empty model falls back to default.
    expect(c.model, 'deepseek-chat');
    expect(c.enableWebSearch, isTrue);
    expect(c.supportsVision, isFalse);
    expect(
      DeepSeekConfig(userId: 'owner', apiKey: 'sk-1').model,
      defaultDeepSeekModel,
    );
    expect(
      () => DeepSeekConfig(
        userId: 'owner',
        apiKey: 'sk-1',
        model: 'deepseek chat',
      ),
      throwsA(isA<AiError>()),
    );
    // DeepSeek official mode forces supportsVision to false.
    expect(
      DeepSeekConfig(
        userId: 'owner',
        apiKey: 'sk-1',
        supportsVision: true,
      ).supportsVision,
      isFalse,
    );
    // OpenAI-compatible requires explicit model name.
    expect(
      () => DeepSeekConfig(
        userId: 'owner',
        provider: AiProviderPreset.openaiCompatible,
        baseUrl: 'https://api.openai.com/v1',
        apiKey: 'sk-1',
        model: '',
      ),
      throwsA(isA<AiError>()),
    );
    expect(DeepSeekConfig.restore(c.encode(), 'other'), isNull);
    final restored = DeepSeekConfig.restore(c.encode(), 'owner')!;
    expect(restored.apiKey, c.apiKey);
    expect(restored.model, 'deepseek-chat');
    expect(restored.isOfficialDeepSeek, isTrue);
    expect(restored.enableWebSearch, isTrue);

    // Legacy JSON without provider/enableWebSearch/supportsVision restores smoothly.
    final legacyRaw = jsonEncode({
      'userId': 'owner',
      'baseUrl': officialDeepSeek,
      'apiKey': 'sk-legacy',
      'model': 'deepseek-chat',
    });
    final legacyRestored = DeepSeekConfig.restore(legacyRaw, 'owner')!;
    expect(legacyRestored.model, 'deepseek-chat');
    expect(legacyRestored.provider, AiProviderPreset.deepseekOfficial);
    expect(legacyRestored.enableWebSearch, isTrue);
    expect(legacyRestored.supportsVision, isFalse);
  });
  for (final length in [120, 121]) {
    test('检索主题 $length 个 Unicode 码点', () async {
      final text = '${'豆' * 118}👍🏽${length == 121 ? '豆' : ''}';
      http.reply = (o) {
        expect(o.uri.host, 'api.deepseek.com');
        expect(o.followRedirects, isFalse);
        expect(o.headers['Authorization'], 'Bearer test-only-placeholder');
        if (o.uri.path == '/v1/tools/search') {
          expect(o.data, {
            'query': '${length == 121 ? '豆浆' : text} 营养成分 热量',
            'count': 3,
          });
          return (
            200,
            {
              'results': [
                {
                  'title': '来源',
                  'url': 'https://example.test/food',
                  'snippet': '标签',
                },
                {'url': 'file:///none'},
              ],
            },
          );
        }
        if (http.calls.length == 1) return (200, completion({'query': '豆浆'}));
        return (
          200,
          completion({
            'items': [row],
          }),
        );
      };
      final value = await client.estimate(c, text, CancelToken());
      expect(http.calls.length, length == 120 ? 2 : 3);
      expect(value.webSearchUsed, isTrue);
      expect(value.searchWarning, isNull);
      expect(value.sources.single.summary, '标签');
      expect(value.items.single.food.calories, 31);
      final log = DebugLogStore.instance.exportAllText();
      expect(log, contains('Bearer ***'));
      expect(log, isNot(contains(c.apiKey)));
      expect(log, isNot(contains(text)));
    });
  }
  test('抽词异常或搜索失败（500/429）优雅降级继续估算并附非阻断提示', () async {
    http.reply = (o) {
      if (http.calls.length == 1) return (200, completion({'query': '豆' * 121}));
      return (
        200,
        completion({
          'items': [row],
        }),
      );
    };
    final keywordFallback = await client.estimate(c, '豆' * 121, CancelToken());
    expect(http.calls.map((r) => r.uri.path), [
      '/chat/completions',
      '/chat/completions',
    ]);
    expect(keywordFallback.items.single.food.name, '豆浆');
    expect(keywordFallback.searchWarning, searchFallbackWarning);

    http.calls.clear();
    http.reply = (o) {
      if (o.uri.path == '/v1/tools/search') return (500, {'error': c.apiKey});
      return (
        200,
        completion({
          'items': [row],
        }),
      );
    };
    final stages = <AiStage>[];
    final searchFallback = await client.estimate(
      c,
      '一碗米饭',
      CancelToken(),
      onStage: stages.add,
    );
    expect(http.calls.map((r) => r.uri.path), [
      '/v1/tools/search',
      '/chat/completions',
    ]);
    expect(stages, [AiStage.searching, AiStage.estimating]);
    expect(searchFallback.items.single.food.calories, 31);
    expect(searchFallback.sources, isEmpty);
    expect(searchFallback.webSearchUsed, isTrue);
    expect(searchFallback.searchWarning, searchFallbackWarning);
    expect(DebugLogStore.instance.exportAllText(), isNot(contains(c.apiKey)));
  });
  test('纯份量追问跳过官方联网搜索；改配方或新增食物仍强制联网', () async {
    final prev = [
      NutritionDraft(
        food: const FoodCreatePayload(name: '牛肉面', calories: 135),
        grams: 300,
      ),
      NutritionDraft(
        food: const FoodCreatePayload(name: '卤蛋', calories: 144),
        grams: 50,
      ),
    ];
    expect(isPurePortionFollowUp('只吃了半份', prev), isTrue);
    expect(isPurePortionFollowUp('牛肉面改为150g，不要卤蛋', prev), isTrue);
    expect(isPurePortionFollowUp('。。。', prev), isFalse);
    expect(isPurePortionFollowUp('牛肉面', prev), isFalse);
    expect(isPurePortionFollowUp('去皮少油', prev), isFalse);
    expect(isPurePortionFollowUp('加一个煎蛋', prev), isFalse);

    http.reply = (o) => (
      200,
      completion({
        'items': [row],
      }),
    );
    await client.estimate(c, '只吃了半份', CancelToken(), previous: prev);
    expect(http.calls.map((r) => r.uri.path), ['/chat/completions']);

    http.calls.clear();
    http.reply = (o) {
      if (o.uri.path == '/v1/tools/search') return (200, {'results': []});
      return (
        200,
        completion({
          'items': [row],
        }),
      );
    };
    await client.estimate(c, '加一个煎蛋', CancelToken(), previous: prev);
    expect(http.calls.map((r) => r.uri.path), [
      '/v1/tools/search',
      '/chat/completions',
    ]);
  });
  test('OpenAI 兼容视觉模型：发多模态 image_url、剔除 thinking、日志零泄露', () async {
    final visionConfig = DeepSeekConfig(
      userId: 'owner',
      provider: AiProviderPreset.openaiCompatible,
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      apiKey: 'vision-secret-key-999',
      model: 'qwen-vl-plus',
      supportsVision: true,
    );
    final rawImage = Uint8List.fromList([1, 2, 3, 4, 5]);
    final expectedEncoded = base64Encode([0xFF, 0xD8, 1, 2, 3, 4, 5]);
    final stages = <AiStage>[];
    http.reply = (o) {
      expect(
        o.uri.toString(),
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
      );
      final body = o.data as Map<String, dynamic>;
      expect(body.containsKey('thinking'), isFalse);
      expect(body['model'], 'qwen-vl-plus');
      final messages = body['messages'] as List;
      final userContent = (messages.last as Map)['content'] as List;
      expect(userContent, hasLength(2));
      expect((userContent[0] as Map)['type'], 'text');
      expect((userContent[1] as Map)['type'], 'image_url');
      expect(
        ((userContent[1] as Map)['image_url'] as Map)['url'],
        'data:image/jpeg;base64,$expectedEncoded',
      );
      return (
        200,
        completion({
          'reply': '已看图估算',
          'items': [row],
        }),
      );
    };
    final estimate = await client.estimate(
      visionConfig,
      '',
      CancelToken(),
      imageBytes: rawImage,
      onStage: stages.add,
    );
    expect(preparer.visionCalls, 1);
    expect(http.calls.length, 1);
    expect(stages, [AiStage.preparingImage, AiStage.estimating]);
    expect(estimate.visionUsed, isTrue);
    expect(estimate.webSearchUsed, isFalse);
    expect(estimate.items.single.food.name, '豆浆');
    final log = DebugLogStore.instance.exportAllText();
    expect(log, isNot(contains(visionConfig.apiKey)));
    expect(log, isNot(contains(expectedEncoded)));
    expect(log, isNot(contains('data:image/')));

    // Defensive DebugLogStore redaction also strips data:image/ URIs if ever passed.
    final redacted = DebugLogStore.formatRedactedBody({
      'image_url': {'url': 'data:image/jpeg;base64,$expectedEncoded'},
    });
    expect(redacted, isNot(contains(expectedEncoded)));
    expect(redacted, contains('base64 image redacted'));

    // Compatible testConnection uses max_tokens: 256 and supports list-shaped content blocks.
    http.calls.clear();
    http.reply = (o) {
      expect(o.data['max_tokens'], 256);
      expect(o.data.containsKey('thinking'), isFalse);
      return (
        200,
        {
          'choices': [
            {
              'message': {
                'content': [
                  {'type': 'text', 'text': 'OK'},
                ],
              },
            },
          ],
        },
      );
    };
    await client.testConnection(visionConfig, CancelToken());

    http.reply = (_) => (
      200,
      {
        'choices': [
          {
            'message': {
              'content': [
                {
                  'type': 'text',
                  'text': jsonEncode({
                    'reply': '数组内容解析成功',
                    'items': [row],
                  }),
                },
              ],
            },
          },
        ],
      },
    );
    final listEstimate = await client.estimate(
      visionConfig,
      '豆浆',
      CancelToken(),
    );
    expect(listEstimate.reply, '数组内容解析成功');
    expect(listEstimate.items.single.food.name, '豆浆');
  });
  test('连接探测兼容推理截断，帮填为食品保留查询预算', () async {
    http.reply = (o) {
      expect(o.data['max_tokens'], 16);
      expect(o.data['thinking'], {'type': 'disabled'});
      return (
        200,
        {
          'choices': [
            {
              'finish_reason': 'length',
              'message': {'reasoning_content': 'ok'},
            },
          ],
        },
      );
    };
    await client.testConnection(c, CancelToken());
    http.reply = (o) {
      if (o.uri.path == '/v1/tools/search') {
        final q = o.data['query'] as String;
        expect(q.runes.length, 128);
        expect(q.startsWith('米' * 60), isTrue);
        return (200, {'results': []});
      }
      return (
        200,
        completion({
          'items': [row],
        }),
      );
    };
    expect(
      (await client.estimate(
        c,
        '米' * 100,
        CancelToken(),
        brand: '牌' * 100,
      )).items.single.grams,
      250,
    );
  });
  test('有效标识与唯一同名回退；伪造标识和不同品牌同名降级', () {
    final own = [
      for (final id in ['a', 'b'])
        FoodItem(
          id: id,
          name: '豆浆',
          brand: id,
          calories: 45,
          protein: 2,
          carbs: 3,
          fat: 1,
        ),
    ];
    const ref = ReferenceFoodItem(
      id: 1,
      foodCode: 'ref',
      name: '豆浆',
      category: '豆类',
      calories: 42,
    );
    NutritionDraft parse(
      Map fields,
      List<FoodItem> list, {
      List<ReferenceFoodItem> refs = const [ref],
    }) => parseDeepSeekEstimateContent(
      jsonEncode({
        'items': [
          {...row, ...fields},
        ],
      }),
      personal: list,
      references: refs,
    ).items.single;
    expect(
      parse({'source': 'personal', 'matchedFoodId': 'b'}, own).food.calories,
      45,
    );
    expect(
      parse(
        {'source': 'personal', 'matchedFoodId': 'fake'},
        [own.first],
      ).personal,
      isNull,
    );
    expect(parse({'source': 'personal'}, own).source, 'ai');
    expect(parse({'source': 'personal'}, [own.first]).personal!.id, 'a');
    expect(parse({'source': 'reference'}, []).food.calories, 42);
    expect(
      parse({
        'source': 'reference',
        'matchedReferenceCode': 'fake',
      }, []).referenceCode,
      isNull,
    );
    expect(
      parse(
        {'source': 'reference', 'matchedReferenceCode': 'ref'},
        [],
        refs: [
          const ReferenceFoodItem(
            id: 1,
            foodCode: 'ref',
            name: '豆浆',
            category: '豆类',
          ),
        ],
      ).source,
      'ai',
    );
  });
  test('追问追加同名食物保留已记入和待核对项，后续修订只匹配待记项', () {
    final egg = FoodItem.fromJson({'id': 'egg', 'name': '鸡蛋', 'calories': 144});
    NutritionDraft portion(double grams, {String? previousId}) =>
        NutritionDraft(
          food: const FoodCreatePayload(name: '鸡蛋', calories: 144),
          grams: grams,
          personal: egg,
          previousId: previousId,
        );
    final logged = portion(50)..status = DraftStatus.logged;
    final unknown = portion(60)..status = DraftStatus.mealUnknown;
    final added = portion(40);
    final next = revisePendingDrafts(
      [logged, unknown],
      [portion(90, previousId: logged.id), added],
    );
    expect(next, [logged, unknown, added]);
    expect(logged.grams, 50);
    expect(added.id, isNot(logged.id));
    final revised = revisePendingDrafts(next, [portion(25)]);
    expect(revised.take(2), [logged, unknown]);
    expect(revised.last.id, added.id);
    expect(revised.last.grams, 25);
  });
  test('解析限幅、修订保真、冲突时原草稿完好', () {
    NutritionDraft make(String name, {String? id}) => NutritionDraft(
      food: FoodCreatePayload(name: name, calories: 50),
      grams: 50,
      previousId: id,
    );
    final original = parseDeepSeekEstimateContent(
      jsonEncode({
        'items': [
          {...row, 'grams': 6000},
        ],
        'quickReplies': ['半份', '半份'],
      }),
    ).items.single;
    final frozen = make('米饭')..status = DraftStatus.mealUnknown;
    final next = revisePendingDrafts(
      [original, frozen],
      [make('豆浆', id: original.id)],
    );
    expect(original.grams, 5000);
    expect(next.first.food.calories, 31);
    expect(next.first.grams, 50);
    expect(next.last, same(frozen));
    for (final revisions in [
      [make('豆浆', id: 'bad')],
      [make('豆浆'), make('豆浆')],
    ]) {
      expect(
        () => revisePendingDrafts([original], revisions),
        throwsA(isA<AiError>()),
      );
    }
    expect(revisePendingDrafts([original, frozen], []), [frozen]);
    expect(
      () => parseDeepSeekEstimateContent('{"items":[]}'),
      throwsA(isA<AiError>()),
    );
    expect(
      () => parseDeepSeekEstimateContent(
        jsonEncode({'items': List.filled(13, row)}),
      ),
      throwsA(isA<AiError>()),
    );
  });
}
