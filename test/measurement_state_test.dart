import 'dart:async';

import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMeasurementApi extends BodyTraceApiClient {
  _FakeMeasurementApi({required this.today})
    : super(baseUrl: 'https://api.example.test');

  final String today;
  final List<Map<String, dynamic>> serverEntries = [];
  Map<String, dynamic> profileJson = {
    'gender': 'male',
    'heightCm': 176.0,
    'weightKg': 88.8,
    'targetWeightKg': 75.0,
  };

  bool failGetMeasurements = false;
  bool failRange90Once = false;
  bool failNextCreateTimeout = false;
  bool failNextCreateBadRequest = false;
  bool failNextPatchConflict = false;
  Set<String> failDeleteIds = {};
  Completer<void>? holdDelete;
  final List<String> deletedIds = [];
  final List<String> createRequestIds = [];
  int rangeRequests = 0;

  Map<String, dynamic> _buildDashboardJson(String range) {
    final sorted = [...serverEntries]
      ..sort((a, b) {
        final dc = (b['date'] as String).compareTo(a['date'] as String);
        if (dc != 0) return dc;
        return (b['id'] as String).compareTo(a['id'] as String);
      });

    Map<String, dynamic>? latest(String kind) {
      for (final e in sorted) {
        if (e['kind'] == kind) return e;
      }
      return null;
    }

    Map<String, dynamic>? previous(String kind) {
      final first = latest(kind);
      if (first == null) return null;
      for (final e in sorted) {
        if (e['kind'] != kind || e['id'] == first['id']) continue;
        if (kind == 'bloodPressure' && e['period'] != first['period']) continue;
        return e;
      }
      return null;
    }

    final days = switch (range) {
      '7' => 7,
      '30' => 30,
      '90' => 90,
      _ => null,
    };
    final cutoff = days == null ? null : BizDate.shift(today, -(days - 1));
    final visible = cutoff == null
        ? sorted
        : sorted.where((e) => (e['date'] as String).compareTo(cutoff) >= 0).toList();

    return {
      'range': range,
      'entries': visible,
      'latest': {
        'weight': latest('weight'),
        'bodyFat': latest('bodyFat'),
        'bloodPressure': latest('bloodPressure'),
      },
      'previous': {
        'weight': previous('weight'),
        'bodyFat': previous('bodyFat'),
        'bloodPressure': previous('bloodPressure'),
      },
      'targetWeightKg': profileJson['targetWeightKg'],
      'legacyWeightKg': null,
      'today': today,
      'timeZone': 'Asia/Shanghai',
    };
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': 'u-1', 'name': '测试用户'},
      };
    }
    if (path == '/api/v1/summary') {
      return {
        'date': queryParameters?['date'] ?? today,
        'byMeal': const <dynamic>[],
        'totals': const {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
        'goals': const {'calories': 2000, 'protein': 120, 'carbs': 220, 'fat': 60},
      };
    }
    if (path == '/api/v1/supplements') {
      return {
        'date': queryParameters?['date'] ?? today,
        'today': today,
        'supplements': const <dynamic>[],
        'intakes': const <dynamic>[],
        'recentDays': const <dynamic>[],
      };
    }
    if (path == '/api/v1/goals') {
      return {
        'goals': const {'calories': 2000, 'protein': 120, 'carbs': 220, 'fat': 60},
      };
    }
    if (path == '/api/v1/profile') {
      return {'profile': Map<String, dynamic>.from(profileJson)};
    }
    if (path == '/api/v1/meals/recent') {
      return {'meals': const <dynamic>[]};
    }
    if (path == '/api/v1/measurements') {
      rangeRequests++;
      final range = (queryParameters?['range'] ?? '30').toString();
      if (failGetMeasurements) {
        throw const ApiException(statusCode: 503, message: '面板刷新失败');
      }
      if (failRange90Once && range == '90') {
        failRange90Once = false;
        throw const ApiException(statusCode: 503, message: '网络暂时不可用');
      }
      return _buildDashboardJson(range);
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/measurements') {
      final body = data! as Map<String, dynamic>;
      final reqId = body['requestId'] as String;
      createRequestIds.add(reqId);
      if (failNextCreateTimeout) {
        failNextCreateTimeout = false;
        throw const ApiException(statusCode: 503, message: '网络超时，结果未确认');
      }
      if (failNextCreateBadRequest) {
        failNextCreateBadRequest = false;
        throw const ApiException(statusCode: 400, message: '参数校验未通过');
      }
      final m = Map<String, dynamic>.from(
        body['measurement'] as Map<String, dynamic>,
      );
      final created = <String, dynamic>{
        'id': 'm-created-${serverEntries.length + 1}',
        ...m,
        'version': 1,
      };
      serverEntries.insert(0, created);
      if (m['kind'] == 'weight' && m['value'] != null) {
        profileJson['weightKg'] = double.tryParse(m['value'].toString());
      }
      return {'entry': created};
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> patch(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path.startsWith('/api/v1/measurements/')) {
      final id = path.split('/').last;
      final body = data! as Map<String, dynamic>;
      final version = body['version'] as int;
      final m = Map<String, dynamic>.from(
        body['measurement'] as Map<String, dynamic>,
      );
      final idx = serverEntries.indexWhere((e) => e['id'] == id);
      if (idx < 0) {
        throw const ApiException(statusCode: 404, message: '记录不存在');
      }
      if (failNextPatchConflict) {
        failNextPatchConflict = false;
        serverEntries[idx] = {
          ...serverEntries[idx],
          'value': '87.50',
          'version': (serverEntries[idx]['version'] as int) + 1,
        };
        throw const ApiException(statusCode: 409, message: '版本冲突');
      }
      final updated = <String, dynamic>{
        ...serverEntries[idx],
        ...m,
        'version': version + 1,
      };
      serverEntries[idx] = updated;
      return {'entry': updated};
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> put(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/profile') {
      final body = data! as Map<String, dynamic>;
      profileJson = {
        ...profileJson,
        'gender': body['gender'],
        'heightCm': body['heightCm'],
        'targetWeightKg': body['targetWeightKg'],
      };
      return {'profile': Map<String, dynamic>.from(profileJson)};
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> delete(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path.startsWith('/api/v1/measurements/')) {
      final id = path.split('/').last;
      if (holdDelete != null) {
        await holdDelete!.future;
      }
      if (failDeleteIds.contains(id)) {
        throw const ApiException(statusCode: 500, message: '服务端删除失败');
      }
      deletedIds.add(id);
      serverEntries.removeWhere((e) => e['id'] == id);
      return {'ok': true};
    }
    return {'ok': true};
  }
}

Future<BodyTraceController> _bootLiveController(
  _FakeMeasurementApi api, {
  Duration undoWindow = const Duration(milliseconds: 200),
}) async {
  final store = MemoryKeyValueStore();
  await store.write(StorageKeys.authToken, 'live-token');
  final ctrl = BodyTraceController(
    secureStore: store,
    prefs: AppPreferences(null),
    apiClient: api,
    stickerCache: StickerCacheStore.memory(),
    mealDeleteUndoWindow: undoWindow,
    autoBootstrap: false,
  );
  await ctrl.bootstrap();
  return ctrl;
}

void main() {
  test('MeasurementWritePayload.isValidOptionalTime 校验时间格式边界', () {
    expect(MeasurementWritePayload.isValidOptionalTime(''), isTrue);
    expect(MeasurementWritePayload.isValidOptionalTime('   '), isTrue);
    expect(MeasurementWritePayload.isValidOptionalTime('00:00'), isTrue);
    expect(MeasurementWritePayload.isValidOptionalTime('08:15'), isTrue);
    expect(MeasurementWritePayload.isValidOptionalTime('23:59'), isTrue);
    expect(MeasurementWritePayload.isValidOptionalTime('24:00'), isFalse);
    expect(MeasurementWritePayload.isValidOptionalTime('12:60'), isFalse);
    expect(MeasurementWritePayload.isValidOptionalTime('8:15'), isFalse);
    expect(MeasurementWritePayload.isValidOptionalTime('abc'), isFalse);
  });

  test('setMeasurementRange 失败时回滚量程并允许重试', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.addAll([
        {'id': 'w1', 'kind': 'weight', 'date': today, 'value': '88.80', 'version': 1},
        {
          'id': 'w2',
          'kind': 'weight',
          'date': BizDate.shift(today, -45),
          'value': '91.20',
          'version': 1,
        },
      ]);
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    expect(ctrl.state.measurementRange, '30');
    expect(ctrl.state.measurements!.entries.length, 1);

    api.failRange90Once = true;
    await expectLater(ctrl.setMeasurementRange('90'), throwsA(isA<ApiException>()));
    expect(ctrl.state.measurementRange, '30');
    expect(ctrl.state.measurementRangeBusy, isFalse);

    // Retry succeeds and loads the 45-day-old record.
    await ctrl.setMeasurementRange('90');
    expect(ctrl.state.measurementRange, '90');
    expect(ctrl.state.measurements!.entries.length, 2);
  });

  test('updateMeasurement 遇到 409 冲突时自动刷新最新记录并抛出友好提示', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.add({
        'id': 'w1',
        'kind': 'weight',
        'date': today,
        'value': '88.80',
        'version': 1,
      });
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    final existing = ctrl.state.measurements!.entries.single;
    api.failNextPatchConflict = true;

    await expectLater(
      ctrl.updateMeasurement(
        existing: existing,
        payload: MeasurementWritePayload.weight(date: today, kg: 88.20),
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.message, 'message', contains('刷新最新数据')),
      ),
    );
    expect(ctrl.state.measurements!.entries.single.value, '87.50');
    expect(ctrl.state.measurements!.entries.single.version, 2);
    expect(ctrl.state.measurementWriteBusy, isFalse);
  });

  test('写入成功后若刷新面板失败，仍保留已落库记录且不误报保存失败', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.add({
        'id': 'w1',
        'kind': 'weight',
        'date': BizDate.shift(today, -1),
        'value': '89.00',
        'version': 1,
      });
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    api.failGetMeasurements = true;
    final saved = await ctrl.recordMeasurement(
      MeasurementWritePayload.weight(date: today, kg: 88.40),
    );
    expect(saved.value, '88.40');
    expect(ctrl.state.measurements!.latestWeight?.value, '88.40');
    expect(ctrl.state.measurementNotice?.message, contains('面板刷新失败'));
    expect(ctrl.state.measurementWriteBusy, isFalse);
  });

  test('待删除冲刷期间 measurementWriteBusy 阻止并发重复写入', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.add({
        'id': 'w1',
        'kind': 'weight',
        'date': today,
        'value': '88.80',
        'version': 1,
      });
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    final entry = ctrl.state.measurements!.entries.single;
    expect(ctrl.stageDeleteMeasurement(entry), isTrue);

    api.holdDelete = Completer<void>();
    final firstWrite = ctrl.recordMeasurement(
      MeasurementWritePayload.weight(date: today, kg: 88.10),
    );
    // Busy flag must already be true synchronously before the delete completes.
    expect(ctrl.state.measurementWriteBusy, isTrue);
    await expectLater(
      ctrl.recordMeasurement(
        MeasurementWritePayload.weight(date: today, kg: 88.20),
      ),
      throwsA(isA<ApiException>()),
    );

    api.holdDelete!.complete();
    await firstWrite;
    expect(ctrl.state.measurementWriteBusy, isFalse);
    expect(ctrl.state.measurements!.entries.single.value, '88.10');
  });

  test('连续删除两条且首条失败回滚时，只恢复首条，不复活第二条已删记录', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.addAll([
        {'id': 'w1', 'kind': 'weight', 'date': today, 'value': '88.80', 'version': 1},
        {
          'id': 'w2',
          'kind': 'weight',
          'date': BizDate.shift(today, -1),
          'value': '89.10',
          'version': 1,
        },
      ]);
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    final w1 = ctrl.state.measurements!.entries[0];
    final w2 = ctrl.state.measurements!.entries[1];
    api.failDeleteIds = {'w1'};

    expect(ctrl.stageDeleteMeasurement(w1), isTrue);
    expect(ctrl.stageDeleteMeasurement(w2), isTrue);

    await ctrl.flushPendingMeasurementDeletion();

    final ids = ctrl.state.measurements!.entries.map((e) => e.id).toList();
    expect(ids, ['w1']);
    expect(api.deletedIds, ['w2']);
  });

  test('7天视图延迟删除最新记录时，撤销窗口内回退至区间外 previousWeight 而不闪空', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.addAll([
        {'id': 'w-today', 'kind': 'weight', 'date': today, 'value': '88.80', 'version': 1},
        {
          'id': 'w-old',
          'kind': 'weight',
          'date': BizDate.shift(today, -20),
          'value': '90.50',
          'version': 1,
        },
      ]);
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    await ctrl.setMeasurementRange('7');
    expect(ctrl.state.measurements!.entries.map((e) => e.id), ['w-today']);
    expect(ctrl.state.measurements!.latestWeight?.id, 'w-today');
    expect(ctrl.state.measurements!.previousWeight?.id, 'w-old');

    expect(
      ctrl.stageDeleteMeasurement(ctrl.state.measurements!.entries.single),
      isTrue,
    );
    expect(ctrl.state.measurements!.latestWeight?.id, 'w-old');

    // Undo restores today's weight cleanly.
    ctrl.undoPendingMeasurementDeletion();
    expect(ctrl.state.measurements!.latestWeight?.id, 'w-today');
    expect(ctrl.state.measurements!.previousWeight?.id, 'w-old');
  });

  test('删除后立即修改目标体重会先冲刷删除且不覆盖新目标体重', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.add({
        'id': 'w1',
        'kind': 'weight',
        'date': today,
        'value': '88.80',
        'version': 1,
      });
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    expect(
      ctrl.stageDeleteMeasurement(ctrl.state.measurements!.entries.single),
      isTrue,
    );
    await ctrl.saveProfile(ctrl.state.profile.copyWith(targetWeightKg: 72.5));

    expect(api.deletedIds, ['w1']);
    expect(ctrl.state.pendingMeasurementDeletion, isNull);
    expect(ctrl.state.profile.targetWeightKg, 72.5);
    expect(ctrl.state.measurements!.targetWeightKg, 72.5);
    expect(ctrl.state.measurements!.entries, isEmpty);
  });

  test('setMeasurementRange 支持 all 拉取 90 天前的全部历史记录', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today)
      ..serverEntries.addAll([
        {'id': 'w-now', 'kind': 'weight', 'date': today, 'value': '70.20', 'version': 1},
        {
          'id': 'w-60',
          'kind': 'weight',
          'date': BizDate.shift(today, -60),
          'value': '72.00',
          'version': 1,
        },
        {
          'id': 'w-180',
          'kind': 'weight',
          'date': BizDate.shift(today, -180),
          'value': '76.50',
          'version': 1,
        },
      ]);
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    expect(ctrl.state.measurements!.entries.map((e) => e.id), ['w-now']);
    await ctrl.setMeasurementRange('90');
    expect(ctrl.state.measurements!.entries.map((e) => e.id), ['w-now', 'w-60']);

    await ctrl.setMeasurementRange('all');
    expect(ctrl.state.measurementRange, 'all');
    expect(
      ctrl.state.measurements!.entries.map((e) => e.id),
      ['w-now', 'w-60', 'w-180'],
    );
  });

  test('recordMeasurement 超时或 5xx 重试同一载荷时自动复用 requestId 幂等重放', () async {
    final today = BizDate.today();
    final api = _FakeMeasurementApi(today: today);
    final ctrl = await _bootLiveController(api);
    addTearDown(ctrl.dispose);

    final payload = MeasurementWritePayload.weight(date: today, kg: 68.50);
    api.failNextCreateTimeout = true;
    await expectLater(
      ctrl.recordMeasurement(payload),
      throwsA(isA<ApiException>()),
    );
    expect(api.createRequestIds, hasLength(1));

    // Retry with identical payload -> reuses the exact same UUID requestId.
    final saved = await ctrl.recordMeasurement(payload);
    expect(saved.value, '68.50');
    expect(api.createRequestIds, hasLength(2));
    expect(api.createRequestIds[1], api.createRequestIds[0]);

    // Subsequent distinct measurement generates a fresh UUID requestId.
    await ctrl.recordMeasurement(
      MeasurementWritePayload.weight(
        date: BizDate.shift(today, -1),
        kg: 68.80,
      ),
    );
    expect(api.createRequestIds, hasLength(3));
    expect(api.createRequestIds[2], isNot(api.createRequestIds[0]));

    // Deterministic 4xx validation error clears pending requestId so retry mints a new one.
    final badThenFixedPayload = MeasurementWritePayload.weight(
      date: BizDate.shift(today, -2),
      kg: 69.10,
    );
    api.failNextCreateBadRequest = true;
    await expectLater(
      ctrl.recordMeasurement(badThenFixedPayload),
      throwsA(isA<ApiException>()),
    );
    expect(api.createRequestIds, hasLength(4));
    await ctrl.recordMeasurement(badThenFixedPayload);
    expect(api.createRequestIds, hasLength(5));
    expect(api.createRequestIds[4], isNot(api.createRequestIds[3]));
  });
}
