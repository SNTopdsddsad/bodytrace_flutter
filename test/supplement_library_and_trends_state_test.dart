import 'dart:async';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/supplement_helper.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends BodyTraceApiClient {
  _Api() : super(baseUrl: 'https://fixture.example');
  final library = <String, Map<String, dynamic>>{},
      posts = <Map<String, dynamic>>[],
      patches = <Map<String, dynamic>>[];
  final trends = <int, List<Completer<dynamic>>>{};
  bool lose = false;
  bool losePatch = false;
  Completer<void>? createGate;
  String user = 'user';
  final intakes = <String, Map<String, dynamic>>{};
  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': user},
      };
    }
    if (path == '/api/v1/trends') {
      final reply = Completer<dynamic>();
      (trends[queryParameters!['days']] ??= []).add(reply);
      return reply.future;
    }
    if (path == '/api/v1/supplements') {
      return {
        'date': queryParameters!['date'],
        'today': BizDate.today(),
        'supplements': library.values.toList(),
        'intakes': intakes.values.toList(),
      };
    }
    if (path == '/api/v1/goals') return {'goals': <String, dynamic>{}};
    if (path == '/api/v1/profile') return {'profile': <String, dynamic>{}};
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/sign-out') return {};
    final values = data as Map<String, dynamic>;
    posts.add(values);
    final id = values['requestId'] as String;
    if (path.endsWith('/intakes')) {
      final saved = intakes.putIfAbsent(
        id,
        () => {
          'id': 'intake-${intakes.length + 1}',
          ...values['intake'] as Map<String, dynamic>,
          'version': 1,
        },
      );
      if (lose) throw const ApiException(statusCode: 408, message: '响应超时');
      return {'entry': saved};
    }
    final saved = library.putIfAbsent(id, () => {'id': id, ...values});
    if (createGate != null) await createGate!.future;
    if (lose) throw const ApiException(statusCode: 503, message: '响应丢失');
    return {'supplement': saved};
  }

  @override
  Future<dynamic> patch(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final values = data as Map<String, dynamic>;
    patches.add(values);
    if (path.contains('/intakes/')) {
      final id = path.split('/').last;
      final entry = intakes.values.firstWhere((e) => e['id'] == id);
      final intake = values['intake'] as Map<String, dynamic>;
      entry
        ..addAll(intake)
        ..['version'] = (values['version'] as int) + 1;
      return {'entry': entry};
    }
    final saved = library[path.split('/').last]!..addAll(values);
    if (losePatch) throw const ApiException(statusCode: 503, message: '响应丢失');
    return {'supplement': saved};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    if (path != '/api/v1/records') throw StateError(path);
    final count = intakes.length;
    intakes.clear();
    return {
      'ok': true,
      'cleared': {'supplementIntakes': count},
    };
  }
}

SupplementCreatePayload _dose(double quantity) => SupplementCreatePayload(
  name: '维生素 C',
  unit: '片',
  mode: SupplementMode.asNeeded,
  defaultQuantity: quantity,
  spec: '500mg',
);

void main() {
  late _Api api;
  late BodyTraceController ctrl;
  late ProviderContainer scope;
  setUp(() async {
    api = _Api();
    final store = MemoryKeyValueStore();
    await store.write(StorageKeys.authToken, 'fixture');
    ctrl = BodyTraceController(
      secureStore: store,
      prefs: AppPreferences(null),
      apiClient: api,
      stickerCache: StickerCacheStore.memory(),
      snapshotCache: LocalSnapshotCache.memory(),
      autoBootstrap: false,
    );
    scope = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    scope.read(bodyTraceControllerProvider);
    addTearDown(scope.dispose);
    await ctrl.bootstrap();
  });
  test('首次已建库，丢包再改份数先重放原载荷再局部编辑', () async {
    api.lose = true;
    final original = supplementTemplates.last;
    await expectLater(
      ctrl.createSupplement(original),
      throwsA(isA<ApiException>()),
    );
    api.lose = false;
    final edited = SupplementCreatePayload(
      name: original.name,
      unit: original.unit,
      mode: original.mode,
      defaultQuantity: 2,
      spec: original.spec,
    );
    await ctrl.createSupplement(edited);
    expect(api.posts, [
      original.toJson(requestId: api.library.keys.single),
      original.toJson(requestId: api.library.keys.single),
    ]);
    expect(api.patches, [
      {'defaultQuantity': 2.0},
    ]);
    expect(ctrl.state.supplements!.supplements.single.defaultQuantity, 2);
    expect(ctrl.pendingSupplementCreate, isNull);
    await ctrl.setSupplementPaused(
      ctrl.state.supplements!.supplements.single,
      true,
    );
    expect(api.patches.last, {'status': 'paused'});
  });
  test('切换账号后丢弃旧建库草稿与迟到回包', () async {
    api.createGate = Completer<void>();
    final old = ctrl.createSupplement(supplementTemplates.last);
    expect(ctrl.pendingSupplementCreate, isNotNull);
    api.library.clear();
    api.user = 'second-user';
    await ctrl.bootstrap();
    expect(ctrl.state.user!.id, 'second-user');
    expect(ctrl.pendingSupplementCreate, isNull);
    api.createGate!.complete();
    await expectLater(old, throwsA(isA<ApiException>()));
    expect(ctrl.state.supplements, isNotNull, reason: ctrl.state.errorMessage);
    expect(ctrl.state.supplements!.supplements, isEmpty);
    expect(ctrl.state.supplementWriteBusy, isFalse);
  });
  for (final creating in [false, true]) {
    test('${creating ? '建库后编辑' : '编辑已有补剂'}丢失回包后可改回原剂量，保留其他设备的备注', () async {
      final original = _dose(1);
      if (creating) {
        api.lose = true;
        await expectLater(
          ctrl.createSupplement(original),
          throwsA(isA<ApiException>()),
        );
        api.lose = false;
      } else {
        await ctrl.createSupplement(original);
      }
      final item = ctrl.state.supplements!.supplements.firstOrNull;
      Future<void> save(SupplementCreatePayload value) => creating
          ? ctrl.createSupplement(value)
          : ctrl.updateSupplement(item!, value);
      api.losePatch = true;
      await expectLater(save(_dose(2)), throwsA(isA<ApiException>()));
      final row = api.library.values.single;
      expect(row['defaultQuantity'], 2);
      row['note'] = '其他设备更新';
      api.losePatch = false;
      await save(original);
      expect(row['defaultQuantity'], 1);
      expect(row['note'], '其他设备更新');
      expect(api.patches.last, {'defaultQuantity': 1});
      expect(ctrl.state.supplements!.supplements.single.defaultQuantity, 1);
    });
  }
  test('清空历史保留未确认的建库编号并释放服用记录编号', () async {
    await ctrl.createSupplement(_dose(1));
    final item = ctrl.state.supplements!.supplements.single,
        date = ctrl.state.today;
    api.lose = true;
    await expectLater(
      ctrl.recordAsNeeded(item, date),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      ctrl.createSupplement(_dose(2)),
      throwsA(isA<ApiException>()),
    );
    final requestId = ctrl.pendingSupplementCreate!.requestId;
    final intakeRequestId = api.intakes.keys.single;
    api.lose = false;
    await ctrl.clearAllRecords();
    expect(ctrl.pendingSupplementCreate!.requestId, requestId);
    expect(ctrl.hasPendingAsNeeded(item.id, date), isFalse);
    await ctrl.createSupplement(_dose(2));
    expect(api.library.length, 2);
    expect(api.posts.last['requestId'], requestId);
    await ctrl.recordAsNeeded(item, date);
    expect(api.intakes.keys.single, isNot(intakeRequestId));
  });
  test('切换周期和账号后，迟到的趋势响应不会显示到新视图', () async {
    final p7 = dietTrendsProvider(scope.read(trendQueryProvider(7))),
        p90 = dietTrendsProvider(scope.read(trendQueryProvider(90)));
    final sub = scope.listen(p7, (p, n) {});
    scope.listen(p90, (p, n) {});
    sub.close();
    api.trends[90]!.single.complete({'days': 90, 'trends': []});
    expect((await scope.read(p90.future)).days, 90);
    api.trends[7]!.single.complete({'days': 7, 'trends': []});
    await ctrl.signOut();
    await scope.pump();
    final signedOut = dietTrendsProvider(scope.read(trendQueryProvider(90)));
    expect(signedOut, isNot(p90));
    expect(scope.read(signedOut).hasValue, isFalse);
  });
  test('按需丢包后刷新并改量，重试保留原剂量，下一次独立计数', () async {
    await ctrl.createSupplement(supplementTemplates.last);
    final item = ctrl.state.supplements!.supplements.single,
        date = ctrl.state.today;
    api.lose = true;
    await expectLater(
      ctrl.recordAsNeeded(item, date),
      throwsA(isA<ApiException>()),
    );
    api.lose = false;
    await ctrl.refreshAll();
    expect(ctrl.state.supplements!.intakes.length, 1);
    expect(ctrl.hasPendingAsNeeded(item.id, date), isTrue);
    await ctrl.updateSupplement(item, _dose(2));
    final updated = ctrl.state.supplements!.supplements.single;
    await expectLater(
      ctrl.recordAsNeeded(updated, date),
      throwsA(isA<ApiException>()),
    );
    await ctrl.recordAsNeeded(updated, date, retry: true);
    expect(ctrl.hasPendingAsNeeded(item.id, date), isFalse);
    expect(ctrl.state.supplements!.intakes.length, 1);
    await ctrl.recordAsNeeded(updated, date);
    final ids = api.posts.skip(1).map((p) => p['requestId']).toList();
    expect(ids[0], ids[1]);
    expect(ids[2], isNot(ids[1]));
    expect(api.intakes.length, 2);
    expect(api.posts[2]['intake'], api.posts[1]['intake']);
    expect(ctrl.state.supplements!.intakes.map((i) => i.quantity), [1, 2]);
  });
  testWidgets('按需项丢包并刷新后提示重试，核对成功后可新增第二次', (t) async {
    await ctrl.createSupplement(_dose(1));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SupplementsScreen()),
        ),
      ),
    );
    Future<void> press(String label) async {
      final button = find.text(label);
      await t.scrollUntilVisible(
        button,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
    }

    api.lose = true;
    await press('+ 记一次');
    expect(find.text('重试上次'), findsOneWidget);
    api.lose = false;
    await t.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await t.pumpAndSettle();
    expect(find.textContaining('已服 1 次'), findsOneWidget);
    await press('重试上次');
    expect(find.textContaining('已服 1 次'), findsOneWidget);
    await press('+ 记一次');
    expect(find.textContaining('已服 2 次'), findsOneWidget);
    expect(api.intakes.length, 2);
  });

  test('趋势反映新增、改克数、删除、改目标和清空，零热量记录仍算已记', () async {
    ctrl.enterDemoMode();
    final day = BizDate.shift(ctrl.state.today, -3);
    await ctrl.selectDate(day);
    final provider = dietTrendsProvider(scope.read(trendQueryProvider(7)));
    scope.listen(provider, (p, n) {});
    Future<({double kcal, bool logged, double goal})> readDay() async {
      await scope.pump();
      final d = (await scope.read(
        provider.future,
      )).trends.singleWhere((p) => p.date == day);
      return (
        kcal: d.totals.calories,
        logged: d.hasMealEntries,
        goal: d.goalCalories,
      );
    }

    expect((await readDay()).logged, isFalse);
    await ctrl.logQuickSnapshotMeal(
      mealType: MealType.lunch,
      name: '测试豆浆',
      grams: 250,
      caloriesPer100g: 40,
      proteinPer100g: 2,
      carbsPer100g: 1,
      fatPer100g: 1,
    );
    expect((await readDay()).kcal, 100);
    final entry = ctrl.state.summary!.allEntries.single;
    await ctrl.updateMealGrams(entry: entry, nextGrams: 125);
    expect((await readDay()).kcal, 50);
    await ctrl.saveGoals(
      const DailyGoals(calories: 2100, protein: 110, carbs: 230, fat: 55),
    );
    expect((await readDay()).goal, 2100);
    await ctrl.deleteMealEntry(entry.id);
    expect((await readDay()).logged, isFalse);
    await ctrl.clearAllRecords();
    await scope.pump();
    expect(
      (await scope.read(
        provider.future,
      )).trends.every((p) => !p.hasMealEntries),
      isTrue,
    );
  });
  test('按需同日多次、编辑暂停和删除保留原快照，清空后跨日无旧数据', () async {
    ctrl.enterDemoMode();
    final p = supplementTemplates.last;
    await ctrl.createSupplement(p);
    final item = ctrl.state.supplements!.supplements.last,
        today = ctrl.state.today;
    final prior = BizDate.shift(today, -2);
    await ctrl.selectDate(prior);
    await ctrl.recordAsNeeded(item, prior);
    await ctrl.recordAsNeeded(item, prior);
    final records = ctrl.state.supplements!.intakes
        .where((e) => e.supplementId == item.id)
        .toList();
    expect(records.length, 2);
    expect(records[0].id, isNot(records[1].id));
    await ctrl.selectDate(today);
    await ctrl.setSupplementPaused(item, true);
    await ctrl.deleteSupplement(item);
    await ctrl.selectDate(prior);
    final old = ctrl.state.supplements!.intakes.firstWhere(
      (e) => e.id == records.first.id,
    );
    expect(
      (old.name, old.quantity, old.unit, old.spec, old.supplementId),
      (p.name, 1.0, '片', '500mg', null),
    );
    await ctrl.undoSupplementIntake(old);
    expect(
      ctrl.state.supplements!.intakes.where((e) => e.name == p.name).length,
      1,
    );
    await ctrl.clearAllRecords();
    await ctrl.selectDate(today);
    expect(ctrl.state.supplements!.windowIntakes, isEmpty);
  });
  test('修改已打卡补剂时段时同步迁移今日打卡记录并严格匹配 PATCH 契约', () async {
    const initial = SupplementCreatePayload(
      name: '复合维生素',
      defaultQuantity: 1,
      unit: '片',
      mode: SupplementMode.scheduled,
      schedule: [
        SupplementScheduleItem(slot: SupplementSlot.morningEmpty, quantity: 1),
      ],
    );
    await ctrl.createSupplement(initial);
    final item = ctrl.state.supplements!.supplements.single;
    final today = ctrl.state.today;
    await ctrl.toggleSupplementCheckIn(
      date: today,
      supplement: item,
      slot: SupplementSlot.morningEmpty,
      quantity: 1,
    );
    final intake = ctrl.state.supplements!.intakes.single;
    expect(intake.slot, SupplementSlot.morningEmpty);

    const moved = SupplementCreatePayload(
      name: '复合维生素',
      defaultQuantity: 1,
      unit: '片',
      mode: SupplementMode.scheduled,
      schedule: [
        SupplementScheduleItem(slot: SupplementSlot.breakfast, quantity: 1),
      ],
    );
    await ctrl.updateSupplement(
      item,
      moved,
      migrateIntakes: [(intake: intake, targetSlot: SupplementSlot.breakfast)],
    );

    final intakePatch = api.patches.last;
    expect(intakePatch['version'], 1);
    expect(intakePatch['intake'], {
      'date': today,
      'slot': 'breakfast',
      'quantity': 1.0,
      'takenTime': null,
      'note': null,
    });
    expect(ctrl.state.supplements!.intakes, hasLength(1));
    expect(
      ctrl.state.supplements!.intakes.single.slot,
      SupplementSlot.breakfast,
    );
    expect(ctrl.state.supplements!.intakes.single.version, 2);
  });
}
