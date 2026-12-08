import 'dart:async';

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _slot = SupplementSlot.breakfast;
const _supplement = SupplementItem(
  id: 'item',
  name: '维 C',
  defaultQuantity: 1,
  unit: '片',
  mode: SupplementMode.scheduled,
  status: 'active',
  schedule: [SupplementScheduleItem(slot: _slot, quantity: 1)],
);

class _Api extends BodyTraceApiClient {
  _Api() : super(baseUrl: 'https://api.example.test');
  final requests = <Map<String, dynamic>>[];
  final entries = <String, Map<String, dynamic>>{};
  Completer<void>? holdWrite;
  bool loseResponse = false;
  bool failDashboard = false;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': 'account'},
      };
    }
    if (path == '/api/v1/goals') return {'goals': <String, dynamic>{}};
    if (path == '/api/v1/profile') return {'profile': <String, dynamic>{}};
    if (path != '/api/v1/supplements') return <String, dynamic>{};
    if (failDashboard) throw const ApiException(message: '刷新失败');
    final date = queryParameters!['date'];
    return {
      'date': date,
      'today': BizDate.today(),
      'supplements': [
        {
          'id': 'item',
          'name': '维 C',
          'schedule': [
            {'slot': 'breakfast', 'quantity': 1},
          ],
        },
      ],
      'intakes': entries.values.where((e) => e['date'] == date).toList(),
    };
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/sign-out') return <String, dynamic>{};
    final body = data! as Map<String, dynamic>;
    final batch = path.endsWith('/batch');
    final items = batch
        ? (body['items'] as List).cast<Map<String, dynamic>>()
        : [body];
    final result = <Map<String, dynamic>>[];
    for (final item in items) {
      requests.add(item);
      final id = item['requestId'] as String;
      result.add(
        entries.putIfAbsent(
          id,
          () => {
            ...item['intake'] as Map<String, dynamic>,
            'id': id,
            'version': 1,
          },
        ),
      );
    }
    await holdWrite?.future;
    if (loseResponse) throw const ApiException(message: '响应超时');
    return batch ? {'entries': result} : {'entry': result.single};
  }
}

Future<BodyTraceController> _live(_Api api) async {
  final store = MemoryKeyValueStore();
  await store.write(StorageKeys.authToken, 'token');
  final controller = BodyTraceController(
    secureStore: store,
    stickerCache: StickerCacheStore.memory(),
    snapshotCache: LocalSnapshotCache.memory(),
    prefs: AppPreferences(null),
    apiClient: api,
    autoBootstrap: false,
  );
  await controller.bootstrap();
  return controller;
}

Future<void> _toggle(BodyTraceController controller, String date) =>
    controller.toggleSupplementCheckIn(
      date: date,
      supplement: _supplement,
      slot: _slot,
      quantity: 1,
    );

Future<void> _batch(BodyTraceController controller, String date) =>
    controller.completeSlotSupplements(_slot, [(_supplement, 1.0)], date: date);

void main() {
  test(
    'slow batch blocks single and batch taps, retry can use the same item ID',
    () async {
      final api = _Api();
      final controller = await _live(api);
      addTearDown(controller.dispose);
      final date = BizDate.today();

      api.holdWrite = Completer<void>();
      api.loseResponse = true;
      final first = _batch(controller, date);
      await _toggle(controller, date);
      await _batch(controller, date);
      expect(api.requests, hasLength(1));
      api.holdWrite!.complete();
      await expectLater(first, throwsA(isA<ApiException>()));

      api.loseResponse = false;
      await _toggle(controller, date);
      expect(api.requests, hasLength(2));
      expect(api.requests.first['requestId'], api.requests.last['requestId']);
      expect(api.entries, hasLength(1));
    },
  );

  test('successful write followed by failed refresh stays checked', () async {
    final api = _Api();
    final controller = await _live(api);
    addTearDown(controller.dispose);
    final date = BizDate.today();
    api.failDashboard = true;
    await expectLater(_toggle(controller, date), throwsA(isA<ApiException>()));
    await _batch(controller, date);
    expect(api.requests, hasLength(1));
    api.failDashboard = false;
    await controller.refreshAll();
    await _toggle(controller, date);
    expect(api.requests, hasLength(1));
  });

  test('session change stops the remaining chunks of an old batch', () async {
    final api = _Api();
    final controller = await _live(api);
    addTearDown(controller.dispose);
    api.holdWrite = Completer<void>();
    final pending = controller.completeSlotSupplements(_slot, [
      for (var i = 0; i < 31; i++)
        (
          SupplementItem(
            id: 'item-$i',
            name: '补剂 $i',
            defaultQuantity: 1,
            unit: '片',
            mode: SupplementMode.scheduled,
            status: 'active',
            schedule: _supplement.schedule,
          ),
          1.0,
        ),
    ], date: BizDate.today());
    expect(api.requests, hasLength(30));
    await controller.signOut();
    api.holdWrite!.complete();
    await pending;
    expect(api.requests, hasLength(30));
  });

  testWidgets('historical check-in displays and submits the same date', (
    tester,
  ) async {
    final api = _Api();
    final controller = await _live(api);
    final yesterday = BizDate.shift(BizDate.today(), -1);
    await controller.selectDate(yesterday);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith((ref) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SupplementsScreen()),
        ),
      ),
    );
    final label = '${BizDate.displayMonthDay(yesterday)}补记';
    expect(find.text(label), findsOneWidget);
    expect(find.text('今日打卡'), findsNothing);
    final button = find.text('打完本段 (1)');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(api.requests.single['intake']['date'], yesterday);
  });
}
