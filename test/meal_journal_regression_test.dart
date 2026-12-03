import 'dart:async';

import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _date = '2026-12-03';

class _MealApi extends BodyTraceApiClient {
  _MealApi() : super(baseUrl: 'https://example.test');

  final entries = <Map<String, dynamic>>[];
  bool failSummary = false;
  bool hasPhoto = false;
  int summaryReads = 0;
  Completer<Map<String, dynamic>>? nextSummary;

  Map<String, dynamic> get summary => {
    'date': _date,
    'byMeal': [
      {
        'mealType': 'lunch',
        'label': '午餐',
        'entries': [...entries],
        'photos': [
          if (hasPhoto)
            {
              'id': 'photo',
              'date': _date,
              'mealType': 'lunch',
              'thumbUrl': 'https://example.test/thumb.webp',
              'url': 'https://example.test/full.webp',
            },
        ],
      },
    ],
    'totals': {'calories': entries.length * 130},
    'goals': {'calories': 2000},
  };

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    expect(path, '/api/v1/meals');
    final entry = {
      ...data as Map<String, dynamic>,
      'id': 'meal-${entries.length}',
    };
    entries.add(entry);
    return {'entry': entry};
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/summary') {
      summaryReads++;
      final pending = nextSummary;
      nextSummary = null;
      if (pending != null) return pending.future;
      if (failSummary) throw const ApiException(message: '日记暂时无法加载');
      return summary;
    }
    if (path == '/api/v1/goals') return {'goals': <String, dynamic>{}};
    if (path == '/api/v1/profile') return {'profile': <String, dynamic>{}};
    return <String, dynamic>{'date': _date, 'today': _date};
  }
}

class _JournalController extends BodyTraceController {
  _JournalController(_MealApi api, {bool cached = false})
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      today: _date,
      selectedDate: _date,
      summary: cached ? DailySummary.fromJson(api.summary) : null,
    );
  }

  BodyTraceState get current => state;

  void startLoading() => state = state.copyWith(busy: true);
}

void main() {
  test('写入前的同日刷新晚返回也不会覆盖新记录', () async {
    final api = _MealApi();
    final controller = _JournalController(api);
    addTearDown(controller.dispose);
    final older = Completer<Map<String, dynamic>>();
    final oldSummary = api.summary;
    api.nextSummary = older;
    final loading = controller.refreshAll();

    await controller.logQuickSnapshotMeal(
      mealType: MealType.lunch,
      name: '米饭',
      grams: 100,
      caloriesPer100g: 130,
      proteinPer100g: 3,
      carbsPer100g: 28,
      fatPer100g: 1,
    );
    older.complete(oldSummary);
    await loading;
    expect(controller.current.summary!.allEntries.single.name, '米饭');
  });

  for (final cached in [true, false]) {
    test('记餐写入成功、刷新失败后只重试读取，已有缓存 $cached', () async {
      final api = _MealApi()..failSummary = true;
      final controller = _JournalController(api, cached: cached);
      addTearDown(controller.dispose);

      await controller.logQuickSnapshotMeal(
        mealType: MealType.lunch,
        name: '米饭',
        grams: 100,
        caloriesPer100g: 130,
        proteinPer100g: 3,
        carbsPer100g: 28,
        fatPer100g: 1,
      );
      expect(api.entries.length, 1);
      expect(controller.current.errorMessage, contains('餐食已保存'));
      if (cached) {
        expect(controller.current.summary!.allEntries.single.name, '米饭');
        expect(controller.current.summary!.totals.calories, 130);
      } else {
        expect(controller.current.summary, isNull);
      }
      api.failSummary = false;
      await controller.refreshAll();
      expect(api.entries.length, 1);
      expect(api.summaryReads, 2);
      expect(controller.current.errorMessage, isNull);
      expect(controller.current.summary!.allEntries.single.name, '米饭');
    });
  }

  testWidgets('加载或出错时不展示空餐，重试后能看到仅含餐照的午餐', (tester) async {
    final api = _MealApi()
      ..failSummary = true
      ..hasPhoto = true;
    final controller = _JournalController(api)..startLoading();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: JournalScreen(
              onOpenSupplements: () {},
              onOpenBody: () {},
              onOpenCapture: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('口袋还是空的'), findsNothing);
    expect(find.text('已记录 0'), findsNothing);

    await controller.refreshAll();
    await tester.pump();
    expect(find.text('重试刷新'), findsOneWidget);
    expect(find.text('口袋还是空的'), findsNothing);
    api.failSummary = false;
    await tester.tap(find.text('重试刷新'));
    await tester.pumpAndSettle();
    expect(api.summaryReads, 2);
    expect(find.text('口袋还是空的'), findsNothing);
    expect(find.text('午餐餐照'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is NetworkImage),
      findsOneWidget,
    );
  });
}
