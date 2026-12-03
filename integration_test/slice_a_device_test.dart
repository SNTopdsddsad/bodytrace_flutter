import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/reference_food_helper.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/repositories/bodytrace_repository.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/widgets/floating_dock.dart';
import 'package:bodytrace_flutter/features/capture/meal_reuse_panel.dart';
import 'package:bodytrace_flutter/features/foods/food_library_screen.dart';
import 'package:bodytrace_flutter/features/foods/food_lookup_panel.dart';
import 'package:bodytrace_flutter/features/foods/food_widgets.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _write = bool.fromEnvironment('BODYTRACE_E2E_WRITE');
const _clear = bool.fromEnvironment('BODYTRACE_E2E_CLEAR');
const _expectedUserId = String.fromEnvironment(
  'BODYTRACE_E2E_EXPECTED_USER_ID',
);
const _server = 'https://www.aigcwe.com';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '切片 A · 专用账号真机验收',
    (tester) async {
      final expectedUserId = _expectedUserId.trim();
      if (_clear && expectedUserId.isEmpty) {
        fail('清空历史需传入专用测试账号的 BODYTRACE_E2E_EXPECTED_USER_ID。');
      }
      final printNormally = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message?.startsWith('[BodyTrace-API]') == true) return;
        printNormally(message, wrapWidth: wrapWidth);
      };
      addTearDown(() => debugPrint = printNormally);
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 30),
        ),
      );
      final api = BodyTraceApiClient(baseUrl: _server, dio: dio);
      final repo = BodyTraceRepository(api);
      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith(
            (ref) => BodyTraceController(
              secureStore: ref.read(secureStoreProvider),
              apiClient: api,
            ),
          ),
        ],
      );
      BodyTraceState snapshot() => container.read(bodyTraceControllerProvider);
      final controller = container.read(bodyTraceControllerProvider.notifier);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const BodyTraceApp(),
        ),
      );
      await _wait(
        tester,
        () => snapshot().mode != AppSessionMode.booting,
        '恢复本机会话',
      );
      expect(snapshot().mode, AppSessionMode.live, reason: '请先在此设备登录专用验收账号。');
      expect(snapshot().baseUrl, _server);
      final userId = snapshot().user!.id;
      void verifyClearSession() {
        final state = snapshot();
        if (state.mode != AppSessionMode.live ||
            state.baseUrl != _server ||
            state.user?.id != expectedUserId) {
          fail('当前会话与指定清空的专用测试账号不一致。');
        }
      }

      if (_clear) verifyClearSession();
      final probe = _DeviceRequests();
      // Only HTTP responses from this run contribute IDs to cleanup.
      dio.interceptors.add(probe);
      final steps = <String>[];
      binding.reportData = {
        'completed': steps,
        'wholeAccountClearEnabled': _clear,
      };
      void completed(String step) {
        steps.add(step);
        debugPrint('[Slice A] $step');
      }

      try {
        await _wait(
          tester,
          () => !snapshot().busy && snapshot().summary != null,
          '日记首次加载',
        );
        await controller.loadFoods();
        final today = snapshot().today;
        final (date, slot) = await _chooseEmptyMeals(repo, today);
        final sourceDate = BizDate.shift(date, -1);
        await controller.selectDate(sourceDate);
        await tester.pumpAndSettle();

        // Enter the catalog through the running app, with its native keyboard.
        await _openLookup(tester, slot);
        expect(find.textContaining('最近 ('), findsOneWidget);
        expect(find.textContaining('收藏 ('), findsOneWidget);
        expect(find.textContaining('全部 ('), findsOneWidget);
        expect(snapshot().recentFoods.length, lessThanOrEqualTo(12));
        await _tap(tester, find.text('管理'));
        await _tap(tester, find.text('+ 新建'));
        final name = '验收食物-${DateTime.now().millisecondsSinceEpoch}';
        final save = find.text('存入食物库');
        await _tap(tester, save);
        expect(find.text('名称须为 1–100 字'), findsOneWidget);
        await _type(tester, _field(label: '名称'), name);
        await _wait(tester, () => tester.view.viewInsets.bottom > 0, '真机键盘升起');
        await _type(tester, _field(label: '热量（kcal）'), '2001');
        await _type(tester, _field(label: '蛋白质（g）'), '201');
        await _type(tester, _field(label: '一份的克数（选填）'), '0');
        expect(save.hitTestable(), findsOneWidget, reason: '键盘开启时提交按钮应可点击。');
        await _tap(tester, save);
        expect(find.text('请输入 0–2000 之间的数值'), findsOneWidget);
        expect(find.text('请输入 0–200 之间的数值'), findsOneWidget);
        expect(find.text('请输入 1–5000 之间的数值'), findsOneWidget);
        await _type(tester, _field(label: '热量（kcal）'), '-1');
        await _type(tester, _field(label: '一份的克数（选填）'), '5001');
        await _tap(tester, save);
        expect(find.text('请输入 0–2000 之间的数值'), findsOneWidget);
        expect(find.text('请输入 1–5000 之间的数值'), findsOneWidget);
        await _type(tester, _field(label: '热量（kcal）'), '200');
        await _type(tester, _field(label: '蛋白质（g）'), '10');
        await _type(tester, _field(label: '一份的克数（选填）'), '125');
        await _tap(tester, save);
        await _wait(
          tester,
          () => snapshot().foods.any((food) => food.name == name),
          '食物保存',
        );
        await _wait(tester, () => save.evaluate().isEmpty, '食物表单关闭');
        await tester.pumpAndSettle();
        final food = snapshot().foods.singleWhere((item) => item.name == name);
        final library = find.byType(FoodLibraryScreen);
        await _type(tester, _searchIn(library), name);
        await _hideIme(tester);
        await _tap(tester, find.byTooltip('收藏$name'));
        await _wait(
          tester,
          () => snapshot().foods.any(
            (item) => item.id == food.id && item.isFavorite,
          ),
          '收藏',
        );
        expect(probe.favoritePatch, {'isFavorite': true});
        await _tap(tester, find.text('仅收藏'));
        expect(
          find.descendant(
            of: library,
            matching: find.widgetWithText(FoodRow, name),
          ),
          findsOneWidget,
        );
        completed('真实个人库分组、新建、边界校验、局部收藏与原生键盘');

        await _tap(tester, find.byType(BackButton));
        await _tap(tester, find.textContaining('全部 ('));
        final ordered = tester.widgetList<FoodRow>(find.byType(FoodRow));
        expect(ordered.map((row) => row.food.id), contains(food.id));
        expect(
          ordered
              .skipWhile((row) => row.food.isFavorite)
              .any((row) => row.food.isFavorite),
          isFalse,
        );
        await _type(tester, _searchIn(find.byType(FoodLookupPanel)), name);
        await _hideIme(tester);
        await _tap(tester, find.widgetWithText(FoodRow, name));
        final weight = _field(label: '食用克数');
        expect(
          double.parse(tester.widget<TextField>(weight).controller!.text),
          125,
        );
        await _tap(tester, find.widgetWithText(TextButton, '50g'));
        expect(find.text('100 kcal · 蛋白 5g · 碳水 0g · 脂肪 0g'), findsOneWidget);
        await _type(tester, weight, '125.5');
        expect(
          find.text('251 kcal · 蛋白 12.5g · 碳水 0g · 脂肪 0g'),
          findsOneWidget,
        );
        await _tap(tester, find.text('贴进${slot.label}'));
        await _wait(
          tester,
          () => find.byType(FoodLookupPanel).evaluate().isEmpty,
          '记餐返回日记',
        );
        var sourceGroup = _group(await repo.getSummary(sourceDate), slot);
        final stamped = sourceGroup.entries.singleWhere(
          (e) => e.foodId == food.id,
        );
        expect(
          [stamped.grams, stamped.calories, stamped.protein],
          [125.5, 251, 12.5],
        );
        expect(snapshot().recentFoods.first.id, food.id);
        await controller.updateFood(
          food.id,
          FoodPatchPayload(name: '$name-编辑', calories: 50),
        );
        expect(
          _group(await repo.getSummary(sourceDate), slot).entries.single.name,
          name,
        );
        await controller.deleteFood(food.id);
        sourceGroup = _group(await repo.getSummary(sourceDate), slot);
        final old = sourceGroup.entries.single;
        expect([old.name, old.foodId, old.calories], [name, null, 251]);
        await _journalReveal(tester, find.text(name));
        await _tap(tester, find.text(name));
        expect(find.byTooltip('删除记录'), findsOneWidget);
        await _tap(tester, find.byIcon(Icons.edit_rounded));
        expect(find.text('保存克数'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await _tap(tester, find.byTooltip('返回'));
        completed('库食物 125.5g 入账、编辑及删除后保留快照');

        // Use a synthetic bundled sticker for the real photo API. No camera or gallery access.
        final image = await rootBundle.load('assets/stickers/bun.png');
        final photo = await repo.uploadMealPhoto(
          date: sourceDate,
          mealType: slot,
          requestId: repo.newRequestId(),
          bytes: image.buffer.asUint8List(
            image.offsetInBytes,
            image.lengthInBytes,
          ),
          filename: 'slice-a-fixture.png',
          mimeSubtype: 'png',
        );
        expect(
          _group(
            await repo.getSummary(sourceDate),
            slot,
          ).photos.map((p) => p.id),
          contains(photo.id),
        );
        await controller.selectDate(date);
        await tester.pumpAndSettle();
        final source = snapshot().recentMeals.singleWhere(
          (meal) => meal.mealType == slot && meal.date == sourceDate,
        );
        final quickCard = find.byWidgetPredicate(
          (w) =>
              w is MealReuseCard &&
              w.source.date == sourceDate &&
              w.target == slot &&
              w.onOpenHistory != null,
        );
        await _journalReveal(tester, quickCard);
        probe.loseOneCopyAcknowledgement = true;
        await _tap(
          tester,
          find.descendant(of: quickCard, matching: find.text('复用')),
        );
        await _wait(
          tester,
          () =>
              snapshot().uncertainMealCopy != null && !snapshot().mealCopyBusy,
          '丢失响应后显示待核对',
        );
        final verify = find.text('刷新核对');
        await _journalReveal(tester, verify);
        await _tap(tester, verify);
        await _wait(
          tester,
          () =>
              snapshot().uncertainMealCopy?.summaryChecked == true &&
              !snapshot().mealCopyBusy,
          '读取核对',
        );
        await _tap(tester, find.text('用原编号重试'));
        await _wait(
          tester,
          () =>
              snapshot().uncertainMealCopy == null && !snapshot().mealCopyBusy,
          '原编号重试',
        );
        expect(probe.copyBodies.length, 2);
        expect(probe.copyBodies.first, equals(probe.copyBodies.last));
        expect(probe.copyCodes, [201, 200]);
        final otherSlot = MealType.values.firstWhere((type) => type != slot);
        await expectLater(
          repo.copyMeal(
            date: date,
            mealType: otherSlot,
            sourceDate: sourceDate,
            sourceMealType: slot,
            requestId: probe.copyBodies.first['requestId'] as String,
          ),
          throwsA(
            isA<ApiException>().having(
              (error) => error.statusCode,
              'HTTP',
              409,
            ),
          ),
        );
        final copied = _group(await repo.getSummary(date), slot);
        expect(copied.entries.single.name, name);
        expect(
          [
            copied.entries.single.grams,
            copied.entries.single.calories,
            copied.entries.single.foodId,
          ],
          [125.5, 251, null],
        );
        expect(copied.photos, isEmpty);
        completed('空餐快捷复用、有源照片无目标照片、真实 201/200 幂等重放及 409 冲突');

        await _openLookup(tester, slot);
        await _tap(tester, find.text('复用历史'));
        final sameDayCards = find.byWidgetPredicate(
          (widget) => widget is MealReuseCard && widget.source.date == date,
        );
        expect(sameDayCards, findsNothing);
        await _tap(tester, find.widgetWithText(ChoiceChip, otherSlot.label));
        await _tap(tester, find.text('全部餐次'));
        final sameDaySource = find.byWidgetPredicate(
          (w) =>
              w is MealReuseCard &&
              w.source.date == date &&
              w.source.mealType == slot &&
              w.target == otherSlot,
        );
        expect(sameDaySource, findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is MealReuseCard &&
                w.source.date == date &&
                w.source.mealType == otherSlot,
          ),
          findsNothing,
        );
        await _tap(
          tester,
          find.descendant(of: sameDaySource, matching: find.text('复用')),
        );
        await _wait(
          tester,
          () =>
              find.byType(MealReusePanel).evaluate().isEmpty &&
              !snapshot().mealCopyBusy,
          '同日跨餐复用',
        );
        expect(
          _group(
            await repo.getSummary(date),
            otherSlot,
          ).entries.where((e) => e.name == name),
          hasLength(1),
        );
        // Simulate another client deleting the only source entry; the saved suggestion becomes stale.
        await repo.deleteMeal(stamped.id);
        await expectLater(
          controller.copyMeal(source: source, targetMealType: slot),
          throwsA(isA<ApiException>().having((e) => e.statusCode, 'HTTP', 404)),
        );
        expect(
          snapshot().recentMeals.any(
            (it) => it.date == sourceDate && it.mealType == slot,
          ),
          isFalse,
        );
        completed('同餐/全部筛选、同日跨餐复用、来源删除后真实 404 恢复');

        await _openLookup(tester, slot);
        final search = _searchIn(find.byType(FoodLookupPanel));
        await _tap(tester, search);
        final lookups = probe.referenceQueries.length;
        _replaceText(tester, search, '鸡');
        _replaceText(tester, search, '鸡蛋');
        await _wait(
          tester,
          () => find.text('+ 100g 入账').evaluate().isNotEmpty,
          '真实参考库结果',
        );
        expect(probe.referenceQueries.skip(lookups), ['鸡蛋']);
        await _tap(tester, find.byTooltip('清空搜索'));
        expect(find.text('+ 100g 入账'), findsNothing);
        await tester.pump(const Duration(milliseconds: 350));
        expect(probe.referenceQueries.length, lookups + 1);
        await _type(tester, search, '鸡蛋');
        await _wait(
          tester,
          () => find.text('+ 100g 入账').evaluate().isNotEmpty,
          '清空后重新搜索',
        );
        await _hideIme(tester);
        final refs = await controller.searchReferenceFoods('鸡蛋');
        final ref = refs.first;
        expect(
          find.text('[${ref.foodCode}] · ${ref.category}'),
          findsOneWidget,
        );
        if (ref.edible != null) {
          expect(find.text('可食部 ${ref.edible}%'), findsWidgets);
        }
        final copiesBefore = (await repo.searchFoods(
          query: ref.name,
        )).where((food) => findReferenceCopy([food], ref) != null).length;
        await _tap(tester, find.text('+ 100g 入账').first);
        await _wait(
          tester,
          () =>
              find.byType(FoodLookupPanel).evaluate().isEmpty &&
              !snapshot().foodWriteBusy,
          '参考库转存记餐',
        );
        final converted = findReferenceCopy(snapshot().foods, ref)!;
        await controller.logReferenceFood(
          reference: ref,
          mealType: slot,
          grams: 100,
        );
        final copiesAfter = (await repo.searchFoods(
          query: ref.name,
        )).where((food) => findReferenceCopy([food], ref) != null).length;
        expect(copiesAfter, copiesBefore == 0 ? 1 : copiesBefore);
        final referenceMeals = _group(
          await repo.getSummary(date),
          slot,
        ).entries.where((e) => e.foodId == converted.id);
        expect(referenceMeals, hasLength(2));
        completed('真机搜索参考库、可食部、同一官方副本连续记餐不重复建库');

        // A write through the repository models another client while the phone's catalog stays cached.
        final catalog = await repo.searchFoods();
        final externalRef =
            [
              ...refs.skip(1),
              ...await repo.searchReferenceFoods('燕麦'),
            ].firstWhere(
              (candidate) => findReferenceCopy(catalog, candidate) == null,
              orElse: () => fail('需要一个专用账号尚未转存的参考库条目。'),
            );
        final externalFood = await repo.createFood(
          referenceFoodValues(externalRef),
        );
        expect(findReferenceCopy(snapshot().foods, externalRef), isNull);
        final createdFoodCount = probe.foods.length;
        await controller.logReferenceFood(
          reference: externalRef,
          mealType: slot,
          grams: 100,
        );
        expect(probe.foods.length, createdFoodCount);
        expect(
          findReferenceCopy(snapshot().foods, externalRef)?.id,
          externalFood.id,
        );
        final externalMeals = _group(
          await repo.getSummary(date),
          slot,
        ).entries.where((entry) => entry.foodId == externalFood.id);
        expect(externalMeals, hasLength(1));
        completed('缓存外转存官方食物，手机记餐复查服务器并使用同一 foodId');

        if (_clear) {
          final foodIds = (await repo.searchFoods()).map((e) => e.id).toSet();
          verifyClearSession();
          await controller.clearAllRecords();
          expect(snapshot().recentFoods, isEmpty);
          expect(snapshot().recentMeals, isEmpty);
          expect(snapshot().uncertainMealCopy, isNull);
          expect((await repo.getRecentFoods()), isEmpty);
          expect((await repo.getSummary(date)).allEntries, isEmpty);
          expect((await repo.searchFoods()).map((e) => e.id).toSet(), foodIds);
          completed('明确授权清空专用账号历史后，最近列表为空且保留全部个人食物');
        }
        expect(tester.takeException(), isNull);
      } finally {
        if (snapshot().mode == AppSessionMode.live &&
            snapshot().user?.id == userId &&
            snapshot().baseUrl == _server) {
          await probe.cleanup(repo);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        dio.close(force: true);
      }
    },
    skip: !_write,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

MealGroup _group(DailySummary summary, MealType type) =>
    summary.byMeal.singleWhere((group) => group.mealType == type);

Future<(String, MealType)> _chooseEmptyMeals(
  BodyTraceRepository repo,
  String today,
) async {
  var target = await repo.getSummary(today);
  for (var i = 0; i < 13; i++) {
    final source = await repo.getSummary(BizDate.shift(target.date, -1));
    for (final type in MealType.values) {
      final a = _group(target, type);
      final b = _group(source, type);
      if (a.entries.isEmpty &&
          a.photos.isEmpty &&
          b.entries.isEmpty &&
          b.photos.isEmpty) {
        return (target.date, type);
      }
    }
    target = source;
  }
  fail('专用账号需要近两周内至少一对相邻日期的同餐次为空。');
}

Future<void> _wait(
  WidgetTester tester,
  bool Function() ready,
  String step,
) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed > const Duration(seconds: 50)) fail('等待超时：$step');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _wait(tester, () => finder.evaluate().isNotEmpty, '出现可点击的控件 $finder');
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.45);
  await tester.pump();
  // A floating SnackBar can cover the dock until its real dismissal timer fires.
  await _wait(
    tester,
    () => finder.hitTestable().evaluate().isNotEmpty,
    '控件中心可点击 $finder',
  );
  expect(finder.hitTestable(), findsOneWidget, reason: '控件应可点击：$finder');
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _journalReveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final scroll = find
        .descendant(
          of: find.byType(JournalScreen),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pump();
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 240, scrollable: scroll);
    }
  }
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.4);
  await tester.pumpAndSettle();
}

Finder _field({required String label}) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Finder _searchIn(Finder page) => find.descendant(
  of: page,
  matching: find.descendant(
    of: find.byType(FoodSearchField),
    matching: find.byType(TextField),
  ),
);

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await _tap(tester, field);
  _replaceText(tester, field, text);
  await tester.pump();
}

void _replaceText(WidgetTester tester, Finder field, String text) {
  final edit = find.descendant(of: field, matching: find.byType(EditableText));
  tester
      .state<EditableTextState>(edit)
      .updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
}

Future<void> _hideIme(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await _wait(tester, () => tester.view.viewInsets.bottom == 0, '键盘收起');
}

Future<void> _openLookup(WidgetTester tester, MealType type) async {
  await _tap(
    tester,
    find.descendant(
      of: find.byType(FloatingDock),
      matching: find.byIcon(Icons.add_rounded),
    ),
  );
  await _tap(tester, find.text('输入'));
  await _tap(tester, find.widgetWithText(ChoiceChip, type.label));
  await _tap(tester, find.text('查库记餐'));
  await tester.pumpAndSettle();
}

class _DeviceRequests extends Interceptor {
  final foods = <String>{};
  final meals = <String>{};
  final photos = <String>{};
  final copyBodies = <Map<String, dynamic>>[];
  final copyCodes = <int?>[];
  final referenceQueries = <String>[];
  Map<String, dynamic>? favoritePatch;
  bool loseOneCopyAcknowledgement = false;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.path == '/api/v1/foods/reference') {
      referenceQueries.add(options.queryParameters['q'] as String);
    }
    if (options.path == '/api/v1/records' && options.method == 'DELETE') {
      debugPrint('[Slice A] 已发起本次授权的历史清空');
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final request = response.requestOptions;
    final body = response.data;
    if (request.method == 'PATCH' &&
        request.path.startsWith('/api/v1/foods/')) {
      if ((request.data as Map).containsKey('isFavorite')) {
        favoritePatch = Map<String, dynamic>.from(request.data as Map);
      }
    } else if (request.method == 'POST' && body is Map) {
      switch (request.path) {
        case '/api/v1/foods':
          if (response.statusCode == 201) {
            foods.add(body['food']['id'] as String);
          }
        case '/api/v1/meals':
          meals.add(body['entry']['id'] as String);
        case '/api/v1/meal-photos':
          photos.add(body['photo']['id'] as String);
        case '/api/v1/meals/copy':
          copyCodes.add(response.statusCode);
          copyBodies.add(Map<String, dynamic>.from(request.data as Map));
          meals.addAll((body['entries'] as List).map((e) => e['id'] as String));
          if (loseOneCopyAcknowledgement) {
            loseOneCopyAcknowledgement = false;
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.receiveTimeout,
              ),
            );
            return;
          }
      }
    } else if (request.method == 'DELETE') {
      final id = request.uri.pathSegments.last;
      if (request.path.startsWith('/api/v1/foods/')) foods.remove(id);
      if (request.path.startsWith('/api/v1/meals/')) meals.remove(id);
      if (request.path.startsWith('/api/v1/meal-photos/')) photos.remove(id);
      if (request.path == '/api/v1/records') {
        meals.clear();
        photos.clear();
      }
    }
    handler.next(response);
  }

  Future<void> cleanup(BodyTraceRepository repo) async {
    for (final id in photos.toList()) {
      await repo.deleteMealPhoto(id);
    }
    for (final id in meals.toList()) {
      await repo.deleteMeal(id);
    }
    for (final id in foods.toList()) {
      await repo.deleteFood(id);
    }
  }
}
