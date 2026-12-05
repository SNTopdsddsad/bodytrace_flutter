import 'dart:async';
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/media/sticker_cache_memory.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _date = '2026-12-05';

class _DeleteTestApi extends BodyTraceApiClient {
  _DeleteTestApi() : super(baseUrl: 'https://example.test');

  String lunchVersion =
      '81ad31f4d90fdc882fa93d9661998908badb53667a3f56e68d558babeadbe450';
  final List<Map<String, dynamic>> lunchEntries = [
    {
      'id': 'e1',
      'date': _date,
      'mealType': 'lunch',
      'name': '米饭（熟）',
      'grams': 200,
      'calories': 232,
      'protein': 5.2,
      'carbs': 51.8,
      'fat': 0.6,
    },
    {
      'id': 'e2',
      'date': _date,
      'mealType': 'lunch',
      'name': '老乡鸡青菜炒豆皮',
      'grams': 180,
      'calories': 189,
      'protein': 10.8,
      'carbs': 7.2,
      'fat': 13.5,
    },
  ];
  final List<Map<String, dynamic>> lunchPhotos = [
    {
      'id': 'p1',
      'date': _date,
      'mealType': 'lunch',
      'url': 'https://example.test/p1.webp',
      'thumbUrl': 'https://example.test/p1-thumb.webp',
      'width': 1200,
      'height': 900,
      'position': 0,
    },
  ];

  final List<String> deletedEntryPaths = [];
  final List<Map<String, dynamic>> clearPayloads = [];
  int summaryReads = 0;
  ApiException? nextDeleteEntryError;
  ApiException? nextClearError;
  bool clearMutatesBeforeError = false;
  bool conflictNextClear = false;
  Map<String, dynamic>? entryAddedOnConflict;
  Completer<Map<String, dynamic>>? nextSummaryCompleter;

  Map<String, dynamic> buildSummary() {
    double cal = 0, pro = 0, carbs = 0, fat = 0;
    for (final e in lunchEntries) {
      cal += (e['calories'] as num).toDouble();
      pro += (e['protein'] as num).toDouble();
      carbs += (e['carbs'] as num).toDouble();
      fat += (e['fat'] as num).toDouble();
    }
    return {
      'date': _date,
      'byMeal': [
        {
          'mealType': 'lunch',
          'label': '午餐',
          'version': lunchVersion,
          'entries': [for (final e in lunchEntries) Map<String, dynamic>.from(e)],
          'photos': [for (final p in lunchPhotos) Map<String, dynamic>.from(p)],
        },
      ],
      'totals': {
        'calories': cal,
        'protein': pro,
        'carbs': carbs,
        'fat': fat,
      },
      'goals': {
        'calories': 2000,
        'protein': 120,
        'carbs': 220,
        'fat': 60,
      },
    };
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/summary') {
      summaryReads++;
      final pending = nextSummaryCompleter;
      nextSummaryCompleter = null;
      if (pending != null) return pending.future;
      return buildSummary();
    }
    if (path == '/api/v1/meals/recent') {
      return {'date': _date, 'days': 14, 'meals': const <dynamic>[]};
    }
    if (path == '/api/v1/foods/recents') {
      return {'foods': const <dynamic>[]};
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    if (path == '/api/v1/meals') {
      final payload = Map<String, dynamic>.from(data! as Map);
      clearPayloads.add(payload);
      final forcedError = nextClearError;
      nextClearError = null;
      if (forcedError != null) {
        if (clearMutatesBeforeError) {
          clearMutatesBeforeError = false;
          lunchEntries.clear();
          lunchPhotos.clear();
          lunchVersion = 'empty-after-lost-response';
        }
        throw forcedError;
      }
      if (conflictNextClear || payload['version'] != lunchVersion) {
        conflictNextClear = false;
        if (entryAddedOnConflict != null) {
          lunchEntries.add(entryAddedOnConflict!);
          entryAddedOnConflict = null;
        }
        lunchVersion = 'new-version-after-conflict';
        throw const ApiException(statusCode: 409, message: '餐次内容已变更');
      }
      final clearedEntries = lunchEntries.length;
      final clearedPhotos = lunchPhotos.length;
      lunchEntries.clear();
      lunchPhotos.clear();
      lunchVersion = 'empty-version-after-clear';
      return {
        'cleared': {
          'mealEntries': clearedEntries,
          'mealPhotos': clearedPhotos,
        },
      };
    }

    if (path.startsWith('/api/v1/meals/')) {
      deletedEntryPaths.add(path);
      final err = nextDeleteEntryError;
      nextDeleteEntryError = null;
      if (err != null) throw err;
      final id = path.substring('/api/v1/meals/'.length);
      lunchEntries.removeWhere((e) => e['id'] == id);
      lunchVersion = 'version-after-delete-$id';
      return {'ok': true};
    }

    throw UnimplementedError('Unexpected DELETE $path');
  }
}

class _TestController extends BodyTraceController {
  _TestController(
    _DeleteTestApi api, {
    MemoryStickerCacheStore? stickerCache,
    super.mealDeleteUndoWindow = const Duration(milliseconds: 60),
  }) : super(
         secureStore: MemoryKeyValueStore(),
         apiClient: api,
         stickerCache: stickerCache ?? MemoryStickerCacheStore(),
         autoBootstrap: false,
       ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      user: const AuthUser(id: 'u1', name: '测试用户'),
      today: _date,
      selectedDate: _date,
      summary: DailySummary.fromJson(api.buildSummary()),
    );
  }

  BodyTraceState get current => state;
}

Widget _wrapJournal(_TestController controller) {
  return ProviderScope(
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
  );
}

void main() {
  test('单条延迟删除在窗口内撤销不发请求，原位恢复条目与原 version', () async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );
    addTearDown(controller.dispose);

    final target = controller.current.summary!.allEntries.first;
    final originalVersion = controller.current.summary!.byMeal.single.version;
    expect(controller.stageDeleteMealEntry(target), isTrue);

    expect(controller.current.summary!.allEntries.length, 1);
    expect(controller.current.summary!.totals.calories, 189);
    expect(controller.current.pendingMealDeletion?.entry.id, 'e1');
    expect(api.deletedEntryPaths, isEmpty);

    controller.undoPendingMealDeletion();
    expect(controller.current.pendingMealDeletion, isNull);
    expect(
      controller.current.summary!.allEntries.map((e) => e.id).toList(),
      ['e1', 'e2'],
    );
    expect(controller.current.summary!.totals.calories, 421);
    expect(controller.current.summary!.byMeal.single.version, originalVersion);
    expect(api.deletedEntryPaths, isEmpty);
  });

  test('延迟删除到期提交 DELETE，失败回滚恢复，404 视为已删', () async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(milliseconds: 25),
    );
    addTearDown(controller.dispose);

    // 1. Failure triggers rollback & error notice
    api.nextDeleteEntryError = const ApiException(
      statusCode: 500,
      message: '服务繁忙',
    );
    final first = controller.current.summary!.allEntries.first;
    controller.stageDeleteMealEntry(first);
    await Future<void>.delayed(const Duration(milliseconds: 70));
    await controller.flushPendingMealDeletion();

    expect(api.deletedEntryPaths, ['/api/v1/meals/e1']);
    expect(
      controller.current.summary!.allEntries.map((e) => e.id).toList(),
      ['e1', 'e2'],
    );
    expect(controller.current.mealNotice?.isError, isTrue);
    expect(controller.current.mealNotice?.message, contains('已为你恢复'));

    // 2. 404 treated as already deleted without rollback (server no longer has e1)
    api.lunchEntries.removeWhere((e) => e['id'] == 'e1');
    api.nextDeleteEntryError = const ApiException(
      statusCode: 404,
      message: '记录不存在',
    );
    controller.stageDeleteMealEntry(first);
    await controller.flushPendingMealDeletion();
    expect(controller.current.summary!.allEntries.map((e) => e.id), ['e2']);
  });

  test('清空整餐原样提交 version、拒绝多余字段并清理本地贴纸缓存', () async {
    final api = _DeleteTestApi();
    final cache = MemoryStickerCacheStore();
    final controller = _TestController(api, stickerCache: cache);
    addTearDown(controller.dispose);

    final owner = controller.photoOwner!;
    await cache.writeSticker(owner, 'p1', Uint8List.fromList([1, 2, 3]));
    expect(await cache.readSticker(owner, 'p1'), isNotNull);

    final group = await controller.prepareMealForClear(MealType.lunch);
    expect(group, isNotNull);
    final result = await controller.clearMeal(
      date: _date,
      mealType: MealType.lunch,
      version: group!.version!,
    );

    expect(result.mealEntries, 2);
    expect(result.mealPhotos, 1);
    expect(api.clearPayloads.single.keys.toSet(), {
      'date',
      'mealType',
      'version',
    });
    expect(api.clearPayloads.single, {
      'date': _date,
      'mealType': 'lunch',
      'version':
          '81ad31f4d90fdc882fa93d9661998908badb53667a3f56e68d558babeadbe450',
    });
    expect(controller.current.summary!.allEntries, isEmpty);
    expect(controller.current.summary!.byMeal.single.photos, isEmpty);
    expect(
      controller.current.summary!.byMeal.single.version,
      'empty-version-after-clear',
    );
    expect(await cache.readSticker(owner, 'p1'), isNull);
  });

  test('清空整餐前自动冲刷待提交单条删除并拉取新 version', () async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );
    addTearDown(controller.dispose);

    controller.stageDeleteMealEntry(controller.current.summary!.allEntries.first);
    final prepared = await controller.prepareMealForClear(MealType.lunch);

    expect(api.deletedEntryPaths, ['/api/v1/meals/e1']);
    expect(prepared!.entries.map((e) => e.id).toList(), ['e2']);
    expect(prepared.version, 'version-after-delete-e1');
  });

  test('清空整餐遇 409 自动刷新最新汇总并抛出冲突异常，不静默重试', () async {
    final api = _DeleteTestApi()
      ..conflictNextClear = true
      ..entryAddedOnConflict = {
        'id': 'e3',
        'date': _date,
        'mealType': 'lunch',
        'name': '无糖酸奶',
        'grams': 100,
        'calories': 72,
        'protein': 3,
        'carbs': 9.3,
        'fat': 2.7,
      };
    final controller = _TestController(api);
    addTearDown(controller.dispose);

    final oldVersion = controller.current.summary!.byMeal.single.version!;
    await expectLater(
      () => controller.clearMeal(
        date: _date,
        mealType: MealType.lunch,
        version: oldVersion,
      ),
      throwsA(isA<MealClearConflictException>()),
    );

    expect(api.clearPayloads.length, 1);
    expect(
      controller.current.summary!.allEntries.map((e) => e.id).toList(),
      ['e1', 'e2', 'e3'],
    );
    expect(
      controller.current.summary!.byMeal.single.version,
      'new-version-after-conflict',
    );
  });

  testWidgets('方案 A：左滑露出删除胶囊、点击删除浮出炭黑撤销条并可无损撤销', (tester) async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();

    // Gentle left swipe reveals delete pill
    await tester.drag(find.text('老乡鸡青菜炒豆皮'), const Offset(-80, 0));
    await tester.pumpAndSettle();
    expect(find.text('删除'), findsOneWidget);

    // Tap delete pill -> row vanishes, undo pill appears, no DELETE sent yet
    await tester.tap(find.text('删除'));
    await tester.pump();
    expect(find.text('老乡鸡青菜炒豆皮'), findsNothing);
    expect(find.text('已删除「老乡鸡青菜炒豆皮」'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);
    expect(api.deletedEntryPaths, isEmpty);

    // Tap Undo -> row restored in place with 0 DELETE requests
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('老乡鸡青菜炒豆皮'), findsOneWidget);
    expect(find.text('已删除「老乡鸡青菜炒豆皮」'), findsNothing);
    expect(api.deletedEntryPaths, isEmpty);
  });

  testWidgets('方案 A：深滑过半松手直接一键删除', (tester) async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();

    await tester.drag(find.text('米饭（熟）'), const Offset(-260, 0));
    await tester.pump();
    expect(find.text('米饭（熟）'), findsNothing);
    expect(find.text('已删除「米饭（熟）」'), findsOneWidget);
    expect(find.text('老乡鸡青菜炒豆皮'), findsOneWidget);
  });

  testWidgets('方案 D：长按食物行弹炭黑菜单，可删单条或经数量确认清空整餐', (tester) async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('米饭（熟）'));
    await tester.pumpAndSettle();
    expect(find.text('改克数'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('清空午餐'), findsOneWidget);

    await tester.tap(find.text('清空午餐'));
    await tester.pumpAndSettle();
    expect(find.text('清空今日午餐？'), findsOneWidget);
    expect(find.textContaining('2 条食物记录和 1 张餐照'), findsOneWidget);

    await tester.tap(find.text('确认清空'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(api.clearPayloads.length, 1);
    expect(find.text('米饭（熟）'), findsNothing);
    expect(find.text('老乡鸡青菜炒豆皮'), findsNothing);
    expect(find.text('已清空午餐（2 条食物、1 张餐照）'), findsOneWidget);
  });

  testWidgets('仅含餐照无食物的餐次，长按餐次头部同样可确认清空', (tester) async {
    final api = _DeleteTestApi()..lunchEntries.clear();
    final controller = _TestController(api);

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();
    expect(find.text('1 张餐照贴纸'), findsOneWidget);

    await tester.longPress(find.text('1 张餐照贴纸'));
    await tester.pumpAndSettle();
    expect(find.text('清空午餐'), findsOneWidget);

    await tester.tap(find.text('清空午餐'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 张餐照（当前无食物记录）'), findsOneWidget);

    await tester.tap(find.text('确认清空'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(api.clearPayloads.length, 1);
    expect(find.text('已清空午餐（1 张餐照）'), findsOneWidget);
  });

  testWidgets('清空整餐遇 409 时页面刷新最新食物并提示重新确认', (tester) async {
    final api = _DeleteTestApi()
      ..conflictNextClear = true
      ..entryAddedOnConflict = {
        'id': 'e3',
        'date': _date,
        'mealType': 'lunch',
        'name': '无糖酸奶',
        'grams': 100,
        'calories': 72,
        'protein': 3,
        'carbs': 9.3,
        'fat': 2.7,
      };
    final controller = _TestController(api);

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('米饭（熟）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空午餐'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认清空'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(api.clearPayloads.length, 1);
    expect(find.text('无糖酸奶'), findsOneWidget);
    expect(find.textContaining('刚有变化'), findsOneWidget);
  });

  test('清空整餐遇 502 结果未知时失效趋势并刷新当日汇总', () async {
    final api = _DeleteTestApi()
      ..nextClearError = const ApiException(statusCode: 502, message: '网关异常')
      ..clearMutatesBeforeError = true;
    final controller = _TestController(api);
    addTearDown(controller.dispose);

    final beforeTrends = controller.current.trendsRevision;
    final oldVersion = controller.current.summary!.byMeal.single.version!;
    await expectLater(
      () => controller.clearMeal(
        date: _date,
        mealType: MealType.lunch,
        version: oldVersion,
      ),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('清空结果待核对'),
        ),
      ),
    );

    expect(controller.current.trendsRevision, greaterThan(beforeTrends));
    expect(controller.current.summary!.allEntries, isEmpty);
    expect(
      controller.current.summary!.byMeal.single.version,
      'empty-after-lost-response',
    );
  });

  test('prepareMealForClear 等待刷新期间若出现新单条删除，不复活该条目', () async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );
    addTearDown(controller.dispose);

    // Clear version locally so prepareMealForClear must fetch fresh summary.
    final current = controller.current.summary!;
    controller.state = controller.current.copyWith(
      summary: DailySummary(
        date: current.date,
        totals: current.totals,
        goals: current.goals,
        byMeal: [
          MealGroup(
            mealType: MealType.lunch,
            label: '午餐',
            entries: current.byMeal.single.entries,
            photos: current.byMeal.single.photos,
          ),
        ],
      ),
    );
    final staleResponse = api.buildSummary();
    final pendingSummary = Completer<Map<String, dynamic>>();
    api.nextSummaryCompleter = pendingSummary;

    final preparing = controller.prepareMealForClear(MealType.lunch);
    // While waiting for summary, user swipes away e2.
    expect(
      controller.stageDeleteMealEntry(controller.current.summary!.allEntries[1]),
      isTrue,
    );
    pendingSummary.complete(staleResponse);

    final prepared = await preparing;
    expect(prepared, isNull);
    expect(controller.current.summary!.allEntries.map((e) => e.id), ['e1']);
    expect(controller.current.pendingMealDeletion?.entry.id, 'e2');
  });

  testWidgets('详情页右上角删除返回首页弹出深炭黑撤销条并可撤销', (tester) async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('米饭（熟）'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('删除记录'), findsOneWidget);

    await tester.tap(find.byTooltip('删除记录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();

    expect(find.text('米饭（熟）'), findsNothing);
    expect(find.text('已删除「米饭（熟）」'), findsOneWidget);
    expect(api.deletedEntryPaths, isEmpty);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('米饭（熟）'), findsOneWidget);
    expect(api.deletedEntryPaths, isEmpty);
  });

  testWidgets('AppLifecycle inactive 不提前冲刷撤销条，paused 立即冲刷 DELETE', (
    tester,
  ) async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();

    controller.stageDeleteMealEntry(controller.current.summary!.allEntries.first);
    await tester.pump();
    expect(find.text('已删除「米饭（熟）」'), findsOneWidget);

    // Transient focus loss (e.g. notification shade) must keep undo alive.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(api.deletedEntryPaths, isEmpty);
    expect(find.text('已删除「米饭（熟）」'), findsOneWidget);

    // Real backgrounding flushes the DELETE immediately.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(api.deletedEntryPaths, ['/api/v1/meals/e1']);
    expect(find.text('已删除「米饭（熟）」'), findsNothing);
  });

  testWidgets('餐次头部左滑展开后轻点头部自动收起；改克数非法输入展示提示', (tester) async {
    final api = _DeleteTestApi();
    final controller = _TestController(
      api,
      mealDeleteUndoWindow: const Duration(seconds: 5),
    );

    await tester.pumpWidget(_wrapJournal(controller));
    await tester.pumpAndSettle();

    // Swipe meal header to reveal clear pill, then tap visible header area to dismiss it.
    await tester.drag(find.text('午餐'), const Offset(-90, 0));
    await tester.pumpAndSettle();
    expect(find.text('清空午餐'), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.text('2 项')));
    await tester.pumpAndSettle();
    expect(find.text('清空午餐'), findsNothing);

    // Long press entry -> edit grams -> invalid input shows inline error.
    await tester.longPress(find.text('米饭（熟）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('改克数'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('保存克数'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 1–5000 之间的克数'), findsOneWidget);
  });
}
