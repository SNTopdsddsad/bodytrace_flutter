import 'dart:convert';
import 'dart:typed_data';
import 'package:bodytrace_flutter/core/ai/deepseek_client.dart';
import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/ai/nutrition_drafts.dart';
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

void main() {
  final c = DeepSeekConfig(
    userId: 'owner',
    apiKey: 'test-only-placeholder',
    model: 'deepseek-chat',
  );
  late _Adapter http;
  late DeepSeekClient client;
  setUp(() {
    http = _Adapter();
    client = DeepSeekClient(adapter: http);
    DebugLogStore.instance.clear();
  });
  tearDown(() => client.close());
  test('官方路径、凭据掩码与账号绑定恢复', () {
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
    expect(maskApiKey('123456789'), '123••••••6789');
    expect(maskApiKey('1234'), '••••34');
    expect(c.model, 'deepseek-flash');
    expect(DeepSeekConfig.restore(c.encode(), 'other'), isNull);
    expect(DeepSeekConfig.restore(c.encode(), 'owner')?.apiKey, c.apiKey);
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
      expect(value.sources.single.summary, '标签');
      expect(value.items.single.food.calories, 31);
      final log = DebugLogStore.instance.exportAllText();
      expect(log, contains('Bearer ***'));
      expect(log, isNot(contains(c.apiKey)));
      expect(log, isNot(contains(text)));
    });
  }
  test('无效抽词不发搜索；搜索失败不发估算', () async {
    http.reply = (_) => (200, completion({'query': '豆' * 121}));
    await expectLater(
      client.estimate(c, '豆' * 121, CancelToken()),
      throwsA(isA<AiError>()),
    );
    expect(http.calls.map((r) => r.uri.path), ['/chat/completions']);
    http.calls.clear();
    http.reply = (_) => (429, {'error': c.apiKey});
    await expectLater(
      client.estimate(c, '一碗米饭', CancelToken()),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains('网页搜索失败') &&
              !e.toString().contains(c.apiKey),
        ),
      ),
    );
    expect(http.calls.single.uri.path, '/v1/tools/search');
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
