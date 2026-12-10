import 'dart:async';

import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/foods/food_library_screen.dart';
import 'package:bodytrace_flutter/features/foods/food_lookup_panel.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _open(
  WidgetTester tester,
  Widget page, {
  BodyTraceController? controller,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      bodyTraceControllerProvider.overrideWith(
        (ref) =>
            controller ??
            (BodyTraceController(
              secureStore: MemoryKeyValueStore(),
              autoBootstrap: false,
            )..enterDemoMode()),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Widget _lookup(VoidCallback logged) => Scaffold(
  body: ListView(
    children: [FoodLookupPanel(mealType: MealType.snack, onLogged: logged)],
  ),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _field(String label) {
  final labeled = find.byWidgetPredicate(
    (w) => w is BodyTraceLabeledField && w.label == label,
  );
  if (labeled.evaluate().isNotEmpty) {
    return find.descendant(of: labeled, matching: find.byType(TextField));
  }
  return find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
}

class _TestSession extends BodyTraceController {
  _TestSession(BodyTraceApiClient api)
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        autoBootstrap: false,
      ) {
    state = state.copyWith(mode: AppSessionMode.live);
  }
}

class _DelayedCatalog extends BodyTraceApiClient {
  _DelayedCatalog() : super(baseUrl: 'https://example.test');
  var reads = 0;
  final searches = <String, Completer<void>>{};
  final createResponse = Completer<void>();
  var creates = 0;
  final meals = <Map<String, dynamic>>[];
  bool loseMealResponse = false;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/foods') {
      if (++reads == 1) throw const ApiException(message: '连接失败');
      return {
        'foods': [
          {'id': 'a', 'name': '测试食物'},
        ],
      };
    }
    if (path == '/api/v1/foods/reference') {
      final query = queryParameters!['q'] as String;
      final pending = searches[query] = Completer();
      await pending.future;
      return {
        'foods': [
          {'id': 1, 'foodCode': query, 'name': '结果$query'},
        ],
      };
    }
    if (path == '/api/v1/summary') {
      return {
        'date': queryParameters!['date'],
        'byMeal': [
          {'mealType': 'snack', 'entries': meals},
        ],
      };
    }
    return {'foods': []};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/meals') {
      final entry = {
        ...data! as Map<String, dynamic>,
        'id': 'meal-${meals.length + 1}',
      };
      meals.add(entry);
      if (loseMealResponse) {
        throw const ApiException(message: '响应中断', statusCode: 503);
      }
      return {'entry': entry};
    }
    if (path != '/api/v1/foods') throw StateError(path);
    creates++;
    await createResponse.future;
    return {
      'food': {...data! as Map<String, dynamic>, 'id': 'created'},
    };
  }
}

void main() {
  testWidgets('自定义食物验证、键盘上方保存、收藏编辑及确认删除', (tester) async {
    final data = await _open(tester, const FoodLibraryScreen());
    await _tap(tester, find.text('+ 新建'));
    await _tap(tester, find.text('存入食物库'));
    expect(find.text('名称须为 1–100 字'), findsOneWidget);
    await tester.enterText(_field('名称'), '新品酸奶');
    await tester.enterText(_field('热量（kcal）'), '112');
    await tester.enterText(_field('蛋白质（g）'), '12.34');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(find.text('存入食物库').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('存入食物库'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新品');
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('收藏新品酸奶'));
    await _tap(tester, find.text('仅收藏'));
    await _tap(tester, find.byTooltip('编辑新品酸奶'));
    await tester.enterText(_field('名称'), '新品酸奶二号');
    await _tap(tester, find.text('保存修改'));
    final item = data
        .read(bodyTraceControllerProvider)
        .foods
        .singleWhere((e) => e.name == '新品酸奶二号');
    expect(item.protein, 12.34);
    expect(item.isFavorite, isTrue);
    await _tap(tester, find.byTooltip('编辑新品酸奶二号'));
    await _tap(tester, find.text('删除食物'));
    expect(find.textContaining('保留当时的名称和营养快照'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    await _tap(tester, find.text('删除食物'));
    await _tap(tester, find.text('确认删除'));
    expect(
      data.read(bodyTraceControllerProvider).foods.any((e) => e.id == item.id),
      isFalse,
    );
  });

  testWidgets('克数默认取一份，小数即时折算后记入所选餐次', (tester) async {
    var logged = 0;
    final data = await _open(tester, _lookup(() => logged++));
    await tester.enterText(find.byType(TextField), '米饭');
    await tester.pump();
    await _tap(tester, find.text('米饭').last);
    final input = _field('食用克数');
    expect(tester.widget<TextField>(input).controller!.text, '150');
    await tester.enterText(input, '5001');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '贴进加餐'))
          .onPressed,
      isNull,
    );
    await tester.enterText(input, '125.5');
    await tester.pump();
    expect(find.text('145.6'), findsOneWidget);
    expect(find.text('3.3'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(find.text('贴进加餐').hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(find.widgetWithText(FilledButton, '贴进加餐')).dy,
      lessThanOrEqualTo(844 - 320),
    );
    await _tap(tester, find.text('贴进加餐'));
    final entry = data
        .read(bodyTraceControllerProvider)
        .summary!
        .allEntries
        .singleWhere((e) => e.foodId == 'rice' && e.grams == 125.5);
    expect(entry.mealType, MealType.snack);
    expect(entry.calories, 145.6);
    expect(logged, 1);
  });

  testWidgets('首次加载失败后重试；清空或换词后丢弃晚到的参考结果', (tester) async {
    final api = _DelayedCatalog();
    await _open(tester, _lookup(() {}), controller: _TestSession(api));
    await _tap(tester, find.text('重新加载'));
    expect(api.reads, 2);
    expect(find.text('全部 (1)'), findsOneWidget);
    final search = find.byType(TextField);
    Future<void> start(String query) async {
      await tester.enterText(search, query);
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.searches.containsKey(query), isTrue);
    }

    await start('旧');
    await start('新');
    api.searches['新']!.complete();
    await tester.pump();
    api.searches['旧']!.complete();
    await tester.pumpAndSettle();
    expect(find.text('结果新'), findsOneWidget);
    expect(find.text('结果旧'), findsNothing);
    await start('清空前');
    await _tap(tester, find.byTooltip('清空搜索'));
    api.searches['清空前']!.complete();
    await tester.pumpAndSettle();
    expect(find.text('结果清空前'), findsNothing);
    expect(find.text('中国食物成分表'), findsNothing);
  });

  testWidgets('慢网连点保存只新建一次', (tester) async {
    final api = _DelayedCatalog()..reads = 1;
    await _open(
      tester,
      const FoodLibraryScreen(),
      controller: _TestSession(api),
    );
    await _tap(tester, find.text('+ 新建'));
    await tester.enterText(_field('名称'), '只写一份');
    await tester.enterText(_field('热量（kcal）'), '12');
    final button = find.widgetWithText(FilledButton, '存入食物库');
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    expect(api.creates, 1);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    api.createResponse.complete();
    await tester.pumpAndSettle();
    expect(find.text('只写一份'), findsOneWidget);
  });

  testWidgets('新建后记餐时显式回填本次克数且下拖只创建并记录一餐', (tester) async {
    final api = _DelayedCatalog()..reads = 1;
    var logged = 0;
    final scope = await _open(
      tester,
      _lookup(() => logged++),
      controller: _TestSession(api),
    );
    await _tap(tester, find.text('新建自定义食物'));
    await tester.enterText(_field('名称'), '小米糕');
    await tester.enterText(_field('热量（kcal）'), '120');
    await tester.enterText(_field('一份的克数（选填）'), '85');
    await _tap(tester, find.byKey(const ValueKey('food_editor_log_now_toggle')));
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('food_editor_log_grams_input')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '85',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('food_editor_log_grams_input')),
        matching: find.byType(TextField),
      ),
      '130',
    );
    await tester.pump();
    await tester.tap(find.text('存入并记入加餐'));
    await tester.pump();
    expect(api.creates, 1);
    expect(api.meals, isEmpty);
    final sheet = find.byType(BottomSheet);
    await tester.flingFrom(
      tester.getTopLeft(sheet) + const Offset(12, 6),
      const Offset(0, 520),
      1800,
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    api.createResponse.complete();
    await tester.pumpAndSettle();

    final state = scope.read(bodyTraceControllerProvider);
    final food = state.foods.singleWhere((item) => item.name == '小米糕');
    expect(api.creates, 1);
    expect(api.meals, hasLength(1));
    expect(food.servingGrams, 85);
    final entry = state.summary!.allEntries.single;
    expect(entry.foodId, food.id);
    expect(entry.mealType, MealType.snack);
    expect(entry.grams, 130);
    expect(logged, 1);
  });

  testWidgets('查库记餐已入库但响应丢失时返回日记核对', (tester) async {
    final api = _DelayedCatalog()
      ..reads = 1
      ..loseMealResponse = true;
    final scope = await _open(
      tester,
      const AppShell(),
      controller: _TestSession(api),
    );
    await _tap(tester, find.byIcon(Icons.add_rounded).last);
    await _tap(tester, find.text('输入'));
    await _tap(tester, find.byTooltip('加餐'));
    await _tap(tester, find.text('全部 (1)'));
    await _tap(tester, find.text('全部 (1)'));
    await _tap(tester, find.text('测试食物'));
    await _tap(tester, find.text('贴进加餐'));

    final state = scope.read(bodyTraceControllerProvider);
    expect(
      find.byKey(const ValueKey('journal-date-picker-trigger')),
      findsOneWidget,
    );
    expect(find.text('贴进加餐'), findsNothing);
    expect(
      find.text('记餐结果待确认，请先在日记中核对 ${state.selectedDate} 的加餐记录。'),
      findsOneWidget,
    );
    expect(state.summary!.allEntries.single.foodId, 'a');
    expect(api.meals, hasLength(1));
  });

  testWidgets('参考搜索等待 300ms，清空取消搜索，支持任意克数单次快照不污染个人库且可选存入', (tester) async {
    var logged = 0;
    final data = await _open(tester, _lookup(() => logged++));
    final initialFoodCount = data.read(bodyTraceControllerProvider).foods.length;
    final search = find.byType(TextField);
    await tester.enterText(search, '鸡');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.enterText(search, '混合菌菇');
    await tester.pump(const Duration(milliseconds: 299));
    expect(find.textContaining('无能量数据'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.textContaining('无能量数据'), findsOneWidget);
    expect(find.textContaining('蛋白 -'), findsOneWidget);
    expect(find.textContaining('08-1-101'), findsNothing);
    await tester.enterText(search, '鸡蛋');
    await _tap(tester, find.byTooltip('清空搜索'));
    expect(find.text('中国食物成分表'), findsNothing);
    await tester.enterText(search, '鸡蛋（红皮）');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.textContaining('可食部 88%'), findsOneWidget);

    // 1. Default unchecked: arbitrary 75g snapshot does NOT add to personal library
    await _tap(tester, find.text('鸡蛋（红皮）').last);
    expect(find.text('膳食纤维 0 g/100g'), findsOneWidget);
    expect(find.text('顺便存入我的食物库'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('reference_food_grams_input')),
      '75',
    );
    await tester.pump();
    expect(find.text('117'), findsOneWidget);
    await _tap(tester, find.text('贴进加餐'));
    expect(logged, 1);
    final afterSnapshot = data.read(bodyTraceControllerProvider);
    expect(afterSnapshot.foods.length, initialFoodCount);
    final snapshotEntry = afterSnapshot.summary!.allEntries
        .where((e) => e.name == '鸡蛋（红皮）' && e.grams == 75)
        .single;
    expect(snapshotEntry.foodId, isNull);
    expect(snapshotEntry.calories, 117);

    // 2. Checked opt-in: stores into personal library and logs with foodId
    await _tap(tester, find.text('鸡蛋（红皮）').last);
    await _tap(
      tester,
      find.byKey(const ValueKey('reference_save_to_library_toggle')),
    );
    await _tap(tester, find.text('贴进加餐'));
    expect(logged, 2);
    final afterStore = data.read(bodyTraceControllerProvider);
    expect(afterStore.foods.length, initialFoodCount + 1);
    expect(
      afterStore.foods.any((f) => f.name == '鸡蛋（红皮）'),
      isTrue,
    );
    final storedEntry = afterStore.summary!.allEntries
        .where((e) => e.name == '鸡蛋（红皮）' && e.grams == 100)
        .single;
    expect(storedEntry.foodId, isNotNull);
    expect(storedEntry.calories, 156);
  });

  testWidgets('食物库管理页支持直接选餐次记餐并按收藏与最近使用排序', (tester) async {
    final data = await _open(tester, const FoodLibraryScreen());
    // Demo favorites are bun, salad, milk; recentFoods are salmon, salad, bun.
    // Favorites come first ordered by recent rank (salad -> bun -> milk), then salmon -> others.
    final saladDy = tester.getTopLeft(find.text('鸡胸肉蔬菜沙拉')).dy;
    final bunDy = tester.getTopLeft(find.text('鲜肉生煎包')).dy;
    final milkDy = tester.getTopLeft(find.text('纯牛奶')).dy;
    final salmonDy = tester.getTopLeft(find.text('炙烤三文鱼配青柠')).dy;
    expect(saladDy, lessThan(bunDy));
    expect(bunDy, lessThan(milkDy));
    expect(milkDy, lessThan(salmonDy));

    // Tap food row directly -> pick 晚餐 & 180g -> log into dinner
    await _tap(tester, find.text('炙烤三文鱼配青柠'));
    await _tap(tester, find.text('晚餐'));
    await tester.enterText(_field('食用克数'), '180');
    await tester.pump();
    await _tap(tester, find.text('贴进晚餐'));

    final logged = data
        .read(bodyTraceControllerProvider)
        .summary!
        .allEntries
        .where((e) => e.foodId == 'salmon' && e.grams == 180);
    expect(logged, hasLength(1));
    expect(logged.single.mealType, MealType.dinner);
    expect(tester.takeException(), isNull);
  });
}
