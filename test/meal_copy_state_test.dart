import 'dart:async';

import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

const date = '2026-12-03';
const source = RecentMealSummary(
  date: '2026-12-02',
  mealType: MealType.lunch,
  label: '午餐',
  itemCount: 1,
  totals: MacroTotals(calories: 123, protein: 4, carbs: 22, fat: 2),
  items: [
    RecentMealItem(
      id: 'source-entry',
      name: '历史米饭',
      grams: 125.5,
      calories: 123,
      protein: 4,
      carbs: 22,
      fat: 2,
    ),
  ],
);

class CopyApi extends BodyTraceApiClient {
  CopyApi() : super(baseUrl: 'https://example.test');
  final posts = <Map<String, dynamic>>[];
  final reads = <String>[];
  final saved = <String, Map<String, dynamic>>{};
  Object? copyError;
  bool dropNextResponse = false;
  bool sendEmpty = false;
  Completer<void>? gate;
  List<Map<String, dynamic>> recentMeals = [];
  List<Map<String, dynamic>> recentFoods = [];
  Completer<void>? recentFoodsGate;

  Map<String, dynamic> summary(String day) {
    final entries = saved.values.where((e) => e['date'] == day).toList();
    return {
      'date': day,
      'byMeal': [
        for (final slot in MealType.values)
          {
            'mealType': slot.apiValue,
            'label': slot.label,
            'entries': entries
                .where((e) => e['mealType'] == slot.apiValue)
                .toList(),
            'photos': [],
          },
      ],
      'totals': {'calories': 123 * entries.length},
    };
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/sign-out') return <String, dynamic>{};
    expect(path, '/api/v1/meals/copy');
    final body = Map<String, dynamic>.from(data! as Map);
    posts.add(body);
    if (gate != null) await gate!.future;
    if (copyError case final error?) throw error;
    if (sendEmpty) return {'entries': []};
    final id = body['requestId'] as String;
    final entry = saved.putIfAbsent(
      id,
      () => {
        'id': 'entry-${saved.length}',
        'date': body['date'],
        'mealType': body['mealType'],
        'foodId': null,
        'name': '历史米饭',
        'grams': 125.5,
        'calories': 123,
        'protein': 4,
        'carbs': 22,
        'fat': 2,
      },
    );
    if (dropNextResponse) {
      dropNextResponse = false;
      throw const ApiException(message: '未收到响应', statusCode: 502);
    }
    return {
      'entries': [entry],
    };
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    reads.add(path);
    if (path == '/api/v1/foods/recents' && recentFoodsGate != null) {
      await recentFoodsGate!.future;
    }
    final day = queryParameters?['date'] as String? ?? date;
    return switch (path) {
      '/api/v1/summary' => summary(day),
      '/api/v1/meals/recent' => {'meals': recentMeals},
      '/api/v1/foods/recents' => {'foods': recentFoods},
      '/api/v1/supplements' => {'date': day, 'today': date},
      _ => throw StateError(path),
    };
  }
}

class CopyController extends BodyTraceController {
  CopyController(CopyApi api)
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      today: date,
      selectedDate: date,
      summary: DailySummary.fromJson(api.summary(date)),
      recentMealsDate: date,
      recentMeals: const [source],
    );
  }
  BodyTraceState get current => state;

  void futureDate() => state = state.copyWith(selectedDate: '2026-12-04');
}

void main() {
  late CopyApi api;
  late CopyController ctrl;
  setUp(() {
    api = CopyApi();
    ctrl = CopyController(api);
    addTearDown(ctrl.dispose);
  });
  Future<bool> submit() =>
      ctrl.copyMeal(source: source, targetMealType: MealType.dinner);

  test('复用后响应丢失，原编号重试只产生一份快照', () async {
    api.dropNextResponse = true;
    expect(await submit(), isFalse);
    expect(ctrl.current.uncertainMealCopy?.source, same(source));
    expect(await submit(), isFalse);
    expect(api.posts, hasLength(1));
    expect(await ctrl.retryUncertainMealCopy(), isTrue);
    expect(api.posts, hasLength(2));
    expect(api.posts.last, api.posts.first);
    expect(api.posts.first.keys.toSet(), {
      'requestId',
      'date',
      'mealType',
      'sourceDate',
      'sourceMealType',
    });
    expect(api.posts.first['requestId'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(ctrl.current.uncertainMealCopy, isNull);
    expect(ctrl.current.summary!.allEntries.single.grams, 125.5);
    expect(ctrl.current.summary!.totals.calories, 123);
    expect(
      api.reads,
      containsAll([
        '/api/v1/summary',
        '/api/v1/meals/recent',
        '/api/v1/foods/recents',
      ]),
    );
  });

  test('并发点击只写一次，更换日期仍保留原目标和编号', () async {
    api.gate = Completer<void>();
    api.dropNextResponse = true;
    final writing = submit();
    expect(ctrl.current.mealCopyBusy, isTrue);
    expect(await submit(), isFalse);
    await ctrl.selectDate('2026-12-02');
    api.gate!.complete();
    expect(await writing, isFalse);
    expect(ctrl.current.mealCopyBusy, isFalse);
    expect(ctrl.current.uncertainMealCopy?.targetDate, date);
    await expectLater(
      ctrl.retryUncertainMealCopy(),
      throwsA(isA<ApiException>()),
    );
    expect(api.posts, hasLength(1));
    await ctrl.selectDate(date);
    expect(await ctrl.retryUncertainMealCopy(), isTrue);
    expect(api.posts.last, api.posts.first);
  });

  test('切走又回到原日期，旧复制成功后重新核对当前餐卡', () async {
    api.gate = Completer<void>();
    final writing = submit();
    await ctrl.selectDate('2026-12-02');
    await ctrl.selectDate(date);
    expect(ctrl.current.summary!.allEntries, isEmpty);
    api.gate!.complete();
    await writing;
    expect(ctrl.current.summary!.allEntries.single.name, '历史米饭');
    expect(api.posts, hasLength(1));
  });

  test('旧会话延迟失败不能给下个会话留下重试编号', () async {
    api.gate = Completer<void>();
    api.copyError = const ApiException(message: '断线');
    final writing = submit();
    await ctrl.signOut();
    ctrl.enterDemoMode();
    api.gate!.complete();
    expect(await writing, isFalse);
    expect(ctrl.current.isDemo, isTrue);
    expect(ctrl.current.uncertainMealCopy, isNull);
    expect(ctrl.current.mealCopyBusy, isFalse);
  });

  test('成功响应缺失条目时仍保留原编号', () async {
    api.sendEmpty = true;
    expect(await submit(), isFalse);
    expect(
      ctrl.current.uncertainMealCopy?.requestId,
      api.posts.single['requestId'],
    );
  });

  test('核对只读当餐，确认已入账后刷新历史餐次与最近食物，不再复制', () async {
    api.dropNextResponse = true;
    expect(await submit(), isFalse);
    await ctrl.confirmUncertainMealCopy();
    expect(ctrl.current.uncertainMealCopy, isNotNull);
    await ctrl.verifyUncertainMealCopy();
    expect(ctrl.current.uncertainMealCopy!.summaryChecked, isTrue);
    expect(api.reads, ['/api/v1/summary']);
    api.recentMeals = [
      {
        'date': date,
        'mealType': 'dinner',
        'items': [api.saved.values.single],
      },
    ];
    api.recentFoods = [
      {'id': 'food-1', 'name': '大米'},
    ];
    await ctrl.confirmUncertainMealCopy();
    expect(ctrl.current.uncertainMealCopy, isNull);
    expect(api.posts, hasLength(1));
    expect(api.reads, [
      '/api/v1/summary',
      '/api/v1/meals/recent',
      '/api/v1/foods/recents',
    ]);
    expect(ctrl.current.recentMeals.single.mealType, MealType.dinner);
    expect(ctrl.current.recentMeals.single.date, date);
    expect(ctrl.current.recentFoods.single.id, 'food-1');
  });

  for (final switched in [false, true]) {
    test('确认后的最近食物读取失败仍保留确认结果，已切换账号 $switched', () async {
      api.dropNextResponse = true;
      await submit();
      await ctrl.verifyUncertainMealCopy();
      api.recentFoodsGate = Completer<void>();
      final confirmation = ctrl.confirmUncertainMealCopy();
      expect(ctrl.current.mealCopyBusy, isTrue);
      expect(ctrl.current.uncertainMealCopy, isNull);
      if (switched) {
        await ctrl.signOut();
        ctrl.enterDemoMode();
      }
      api.recentFoodsGate!.completeError(const ApiException(message: '网络断开'));
      await expectLater(confirmation, completes);
      expect(ctrl.current.errorMessage, switched ? isNull : contains('已确认入账'));
      expect(ctrl.current.uncertainMealCopy, isNull);
      expect(ctrl.current.mealCopyBusy, isFalse);
      expect(api.posts, hasLength(1));
    });
  }

  for (final code in [404, 409]) {
    test('明确 $code 清除待确认记录，显示服务端原因并重新读取餐卡与历史', () async {
      api.copyError = const ApiException(message: '超时');
      expect(await submit(), isFalse);
      api.copyError = ApiException(message: '源餐或编号已失效', statusCode: code);
      await expectLater(
        ctrl.retryUncertainMealCopy(),
        throwsA(
          isA<ApiException>().having((e) => e.message, '服务端原因', '源餐或编号已失效'),
        ),
      );
      expect(ctrl.current.uncertainMealCopy, isNull);
      expect(ctrl.current.mealCopyBusy, isFalse);
      expect(
        api.reads,
        containsAll(['/api/v1/summary', '/api/v1/meals/recent']),
      );
    });
  }

  test('拦截未来日期和自复制，不写入后端', () async {
    await ctrl.selectDate(source.date);
    await expectLater(
      ctrl.copyMeal(source: source, targetMealType: source.mealType),
      throwsA(isA<ApiException>()),
    );
    ctrl.futureDate();
    await expectLater(submit(), throwsA(isA<ApiException>()));
    expect(api.posts, isEmpty);
  });
}
