import 'dart:async';
import 'dart:convert';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/features/workouts/workout_exercise_editor_sheet.dart';
import 'package:bodytrace_flutter/features/workouts/workout_set_editor_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutLogUpdatePayload sets(int n, {double weight = 50, String? note}) =>
    WorkoutLogUpdatePayload(
      List.filled(n, WorkoutSet(weightKg: weight, reps: 8)),
      note,
    );

class _Api extends BodyTraceApiClient {
  _Api() : super(baseUrl: 'https://fixture.example');
  String user = 'one';
  final today = BizDate.today(),
      exercises = <String, WorkoutJson>{},
      logs = <String, WorkoutJson>{};
  final requests = <WorkoutJson>[],
      patches = <WorkoutJson>[],
      originals = <String, String>{};
  Completer<void>? postGate, clearGate, readGate;
  bool losePost = false, losePatch = false, loseClear = false, missPost = false;
  String? conflict;
  final deletedVersions = <String, int>{};
  bool loseDelete = false;
  static const timeout = ApiException(statusCode: 408, message: '响应超时。');
  WorkoutJson get summary => {
    'weekStart': today,
    'weekEnd': today,
    'trainingDays': 0,
    'exerciseCheckins': 0,
    'totalSets': 0,
    'totalVolumeKg': 0,
    'prCount': 0,
  };
  @override
  Future<dynamic> get(String path, {WorkoutJson? queryParameters}) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': user},
      };
    }
    if (path == '/api/v1/workouts/exercises') {
      return {'exercises': exercises.values.toList()};
    }
    if (path == '/api/v1/workouts') {
      final date = queryParameters!['date'];
      final result = {
        'date': date,
        'today': today,
        'timeZone': 'Asia/Shanghai',
        'exercises': exercises.values.toList(),
        'dayLogs': logs.values.where((e) => e['date'] == date).toList(),
        'previousByExercise': {},
        'recentDays': [],
        'weekReview': {
          'weekStart': getWeekRange(
            queryParameters['weekStart'] as String,
          ).start,
          'weekEnd': today,
          'previousWeekStart': today,
          'previousWeekEnd': today,
          'current': summary,
          'previous': summary,
          'entries': [],
        },
      };
      final gate = readGate;
      readGate = null;
      if (gate != null) await gate.future;
      return jsonDecode(jsonEncode(result));
    }
    if (path == '/api/v1/supplements') {
      return {'date': queryParameters!['date'], 'today': today};
    }
    if (path == '/api/v1/goals') return {'goals': {}};
    if (path == '/api/v1/profile') return {'profile': {}};
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    WorkoutJson? queryParameters,
  }) async {
    final p = data as WorkoutJson;
    requests.add(p);
    if (path.endsWith('/reorder')) {
      final order = (p['exerciseIds'] as List).cast<String>();
      if (order.any((id) => !exercises.containsKey(id))) {
        throw const ApiException(statusCode: 404, message: '动作不存在');
      }
      final sorted = {
        for (final id in order) id: exercises[id]!,
        for (final entry in exercises.entries)
          if (!order.contains(entry.key)) entry.key: entry.value,
      };
      exercises
        ..clear()
        ..addAll(sorted);
      return {'ok': true};
    }
    final id = p['requestId'] as String;
    if (postGate != null) await postGate!.future;
    if (missPost) throw timeout;
    if (originals[id] != null && originals[id] != jsonEncode(p)) {
      throw const ApiException(statusCode: 409, message: '编号载荷冲突');
    }
    if (path.endsWith('/exercises')) {
      originals[id] = jsonEncode(p);
      final ex = exercises.putIfAbsent(
        id,
        () => {
          'id': id,
          'status': 'active',
          'sortOrder': 0,
          'createdAt': today,
          'updatedAt': today,
          ...p,
        },
      );
      if (losePost) throw timeout;
      return {'exercise': ex};
    }
    if (conflict != null) {
      throw ApiException(statusCode: 409, message: conflict!);
    }
    final log = p['log'] as WorkoutJson;
    if (!logs.containsKey(id) &&
        logs.values.any(
          (e) =>
              e['date'] == log['date'] && e['exerciseId'] == log['exerciseId'],
        )) {
      throw const ApiException(statusCode: 409, message: '该动作当天已打卡');
    }
    originals[id] = jsonEncode(p);
    final row = logs.putIfAbsent(
      id,
      () => {
        'id': id,
        'exerciseName': '卧推',
        'exerciseArchived': false,
        'timeZone': 'Asia/Shanghai',
        'setCount': 1,
        'totalReps': 8,
        'maxWeightKg': 50,
        'totalVolumeKg': 400,
        'version': 1,
        'createdAt': today,
        'updatedAt': today,
        'comparison': {
          'isFirstRecord': true,
          'isVolumePr': false,
          'isMaxWeightPr': false,
        },
        ...log,
      },
    );
    if (losePost) throw timeout;
    return {'entry': row};
  }

  @override
  Future<dynamic> patch(
    String path, {
    Object? data,
    WorkoutJson? queryParameters,
  }) async {
    final p = data as WorkoutJson;
    patches.add(p);
    final id = path.split('/').last;
    if (path.contains('/exercises/')) {
      final row = exercises[id]!..addAll(p);
      if (losePatch) throw timeout;
      return {'exercise': row};
    }
    final row = logs[id]!;
    if (row['version'] == p['version']) {
      row.addAll(p['log']);
      row['version']++;
    } else if (row['version'] != p['version'] + 1 ||
        jsonEncode(row['sets']) != jsonEncode(p['log']['sets']) ||
        row['note'] != p['log']['note']) {
      throw const ApiException(statusCode: 409, message: '版本冲突');
    }
    if (losePatch) throw timeout;
    return {'entry': row};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    if (path.contains('/workouts/logs/')) {
      final id = path.split('/').last,
          version = (data as WorkoutJson)['version'] as int;
      if (deletedVersions[id] == version) return {'ok': true};
      if (logs[id]?['version'] != version) {
        throw const ApiException(statusCode: 409, message: '记录已修改');
      }
      logs.remove(id);
      deletedVersions[id] = version;
      if (loseDelete) throw timeout;
      return {'ok': true};
    }
    if (path != '/api/v1/records') throw StateError(path);
    if (clearGate != null) await clearGate!.future;
    logs.clear();
    deletedVersions.clear();
    originals.removeWhere((k, v) => !exercises.containsKey(k));
    if (loseClear) throw timeout;
    return {'ok': true, 'cleared': <String, dynamic>{}};
  }
}

void main() {
  late _Api api;
  late BodyTraceController ctrl;
  late ProviderContainer scope;
  final name = WorkoutExerciseCreatePayload('卧推', null);
  Future<void> tapText(WidgetTester t, String text) async {
    final button = find.text(text);
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Future<void> openEditor(
    WidgetTester t,
    void Function(BuildContext) open,
  ) async {
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('打开编辑器'),
              ),
            ),
          ),
        ),
      ),
    );
    await tapText(t, '打开编辑器');
  }

  setUp(() async {
    api = _Api();
    final store = MemoryKeyValueStore();
    await store.write(StorageKeys.authToken, 'fixture');
    ctrl = BodyTraceController(
      secureStore: store,
      stickerCache: StickerCacheStore.memory(),
      apiClient: api,
      prefs: AppPreferences(null),
      autoBootstrap: false,
    );
    scope = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    scope.read(bodyTraceControllerProvider);
    addTearDown(scope.dispose);
    await ctrl.bootstrap();
  });
  for (final committed in [true, false]) {
    test('建动作结果未知后用原编号核对并保存最终备注，首次落库 $committed', () async {
      api.losePost = committed;
      api.missPost = !committed;
      await expectLater(
        ctrl.createWorkoutExercise(name),
        throwsA(isA<ApiException>()),
      );
      api.losePost = false;
      api.missPost = false;
      final desired = WorkoutExerciseCreatePayload('卧推', '杠铃总重');
      ctrl.rememberExerciseDraft(desired);
      expect(ctrl.pendingExerciseDraft!.note, '杠铃总重');
      final ex = await ctrl.createWorkoutExercise(desired);
      expect(api.requests[0], api.requests[1]);
      expect(api.patches, [
        {'note': '杠铃总重'},
      ]);
      expect(api.exercises.length, 1);
      expect(ex.note, desired.note);
    });
  }
  testWidgets('从另一模板恢复待确认的动作，保存后备注仍为空', (t) async {
    api.losePost = true;
    await expectLater(
      ctrl.createWorkoutExercise(name),
      throwsA(isA<ApiException>()),
    );
    api.losePost = false;
    await openEditor(
      t,
      (context) =>
          showWorkoutExerciseEditor(context, template: ('哑铃弯举', '单只哑铃')),
    );
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.first.controller!.text, '卧推');
    expect(fields.last.controller!.text, isEmpty);
    await tapText(t, '保存动作');
    expect(api.exercises.values.single['note'], isNull);
    expect(api.patches, isEmpty);
  });
  testWidgets('确认组数冲突后保留另一端的备注，再次冲突时使用最新版本', (t) async {
    final ex = await ctrl.createWorkoutExercise(name);
    api.losePost = true;
    await expectLater(
      ctrl.createWorkoutLog(ex.id, api.today, sets(3)),
      throwsA(isA<ApiException>()),
    );
    api.losePost = false;
    ctrl.rememberWorkoutDraft(ex.id, api.today, sets(4));
    final remote = api.logs.values.single;
    remote.addAll(sets(5, note: '训练后拉伸').toJson());
    remote['version'] = 2;
    await openEditor(
      t,
      (context) => showWorkoutSetEditor(context, date: api.today, exercise: ex),
    );
    await tapText(t, '重试上次提交');
    expect(find.textContaining('训练后拉伸'), findsOneWidget);
    expect(api.patches, isEmpty);
    remote['note'] = '已完成拉伸';
    remote['version'] = 3;
    await tapText(t, '用当前草稿更新这条记录');
    expect(find.textContaining('已完成拉伸'), findsOneWidget);
    await tapText(t, '用当前草稿更新这条记录');
    expect(remote['sets'], hasLength(4));
    expect(remote['note'], '已完成拉伸');
    expect(api.patches.map((p) => p['version']), [2, 3]);
    expect(ctrl.pendingWorkoutDraft(ex.id, api.today), isNull);
  });
  test('编辑已有记录时确认清空备注，保留另一端修改的组数', () async {
    final ex = await ctrl.createWorkoutExercise(name);
    final original = await ctrl.createWorkoutLog(
      ex.id,
      api.today,
      sets(2, note: '原备注'),
    );
    final current = await ctrl.updateWorkoutLog(original, sets(3, note: '新备注'));
    await expectLater(
      ctrl.updateWorkoutLog(original, sets(2)),
      throwsA(isA<WorkoutLogConflict>()),
    );
    final saved = await ctrl.updateWorkoutLog(
      original,
      sets(2),
      reviewed: current,
    );
    expect(saved.sets.length, 3);
    expect(saved.note, isNull);
  });
  test('3 组已入账，重放后保存第 4 组并保留其他设备的备注', () async {
    final ex = await ctrl.createWorkoutExercise(name);
    api.losePost = true;
    await expectLater(
      ctrl.createWorkoutLog(ex.id, api.today, sets(3)),
      throwsA(isA<ApiException>()),
    );
    final server = api.logs.values.single;
    server['note'] = '其他设备';
    server['version'] = 2;
    api.losePost = false;
    final saved = await ctrl.createWorkoutLog(ex.id, api.today, sets(4));
    expect(api.requests[1], api.requests[2]);
    expect(api.patches.single['version'], 2);
    expect(saved.sets.length, 4);
    expect(saved.note, '其他设备');
    expect(api.logs.length, 1);
  });
  test('补写第 4 组又丢回包后可以改回 3 组', () async {
    final ex = await ctrl.createWorkoutExercise(name);
    api.losePost = true;
    await expectLater(
      ctrl.createWorkoutLog(ex.id, api.today, sets(3)),
      throwsA(isA<ApiException>()),
    );
    api.losePost = false;
    api.losePatch = true;
    await expectLater(
      ctrl.createWorkoutLog(ex.id, api.today, sets(4)),
      throwsA(isA<ApiException>()),
    );
    api.losePatch = false;
    final row = api.logs.values.single;
    row['note'] = '另一台设备的备注';
    row['version']++;
    final saved = await ctrl.createWorkoutLog(ex.id, api.today, sets(3));
    expect(saved.sets.length, 3);
    expect(saved.note, '另一台设备的备注');
  });
  test('同日冲突保留草稿，明确确认后按已有记录版本更新', () async {
    final ex = await ctrl.createWorkoutExercise(name);
    await ctrl.createWorkoutLog(ex.id, api.today, sets(2, note: '保留备注'));
    late WorkoutLogConflict conflict;
    try {
      await ctrl.createWorkoutLog(ex.id, api.today, sets(4));
      fail('应提示核对');
    } on WorkoutLogConflict catch (e) {
      conflict = e;
    }
    expect(api.patches, isEmpty);
    expect(conflict.current!.sets.length, 2);
    expect(ctrl.pendingWorkoutDraft(ex.id, api.today)!.sets.length, 4);
    final saved = await ctrl.createWorkoutLog(
      ex.id,
      api.today,
      sets(4),
      reviewed: conflict.current!,
    );
    expect(saved.sets.length, 4);
    expect(saved.note, '保留备注');
    expect(api.logs.length, 1);
    expect(ctrl.pendingWorkoutDraft(ex.id, api.today), isNull);
  });
  test('打卡编辑撤销传原版本，丢包重放一次，撤销后能重新打卡', () async {
    final ex = await ctrl.createWorkoutExercise(name);
    final original = await ctrl.createWorkoutLog(ex.id, api.today, sets(1));
    api.losePatch = true;
    await expectLater(
      ctrl.updateWorkoutLog(original, sets(2)),
      throwsA(isA<ApiException>()),
    );
    api.losePatch = false;
    final edited = await ctrl.updateWorkoutLog(original, sets(2));
    expect(edited.version, 2);
    await expectLater(
      ctrl.updateWorkoutLog(original, sets(3)),
      throwsA(isA<WorkoutLogConflict>()),
    );
    await expectLater(
      ctrl.deleteWorkoutLog(original),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'HTTP', 409)),
    );
    api.loseDelete = true;
    await expectLater(
      ctrl.deleteWorkoutLog(edited),
      throwsA(isA<ApiException>()),
    );
    api.loseDelete = false;
    await ctrl.deleteWorkoutLog(edited);
    expect(
      (await ctrl.createWorkoutLog(ex.id, api.today, sets(1))).id,
      isNot(original.id),
    );
  });
  test('排序发送完整目标顺序，404 后动作库重读服务端有效顺序', () async {
    final a = await ctrl.createWorkoutExercise(name),
        b = await ctrl.createWorkoutExercise(
          WorkoutExerciseCreatePayload('划船', null),
        );
    scope.listen(workoutExercisesProvider, (p, n) {});
    await ctrl.reorderWorkoutExercises([b.id, a.id]);
    expect(api.requests.last, {
      'exerciseIds': [b.id, a.id],
    });
    await scope.pump();
    expect((await scope.read(workoutExercisesProvider.future)).first.id, b.id);
    api.exercises.remove(a.id);
    await expectLater(
      ctrl.reorderWorkoutExercises([a.id, b.id]),
      throwsA(isA<ApiException>()),
    );
    await scope.pump();
    expect((await scope.read(workoutExercisesProvider.future)).single.id, b.id);
  });
  test('切周时旧查询迟到不覆盖当前周，切账号后旧读取失效', () async {
    final first = getWeekRange(api.today).start,
        prior = BizDate.shift(first, -7);
    final gate = api.readGate = Completer<void>();
    final old = workoutDashboardProvider((api.today, first)),
        fresh = workoutDashboardProvider((api.today, prior));
    scope.listen(old, (p, n) {});
    scope.listen(fresh, (p, n) {});
    expect((await scope.read(fresh.future)).weekReview.weekStart, prior);
    gate.complete();
    await scope.pump();
    expect((await scope.read(fresh.future)).weekReview.weekStart, prior);
    final readGate = api.readGate = Completer<void>();
    final result = ctrl.loadWorkoutDashboard(api.today, first);
    api.user = 'two';
    await ctrl.bootstrap();
    readGate.complete();
    await expectLater(result, throwsA(isA<ApiException>()));
  });
  for (final message in ['记录已撤销', '编号载荷冲突', '旧记录无法核对']) {
    test('明确冲突保留原因并停止重放：$message', () async {
      api.conflict = message;
      for (var i = 0; i < 2; i++) {
        await expectLater(
          ctrl.createWorkoutLog('id', api.today, sets(1)),
          throwsA(
            isA<WorkoutLogConflict>().having((e) => e.message, '原因', message),
          ),
        );
      }
      expect(api.requests.length, 1);
    });
  }
  for (final lose in [false, true]) {
    test('清空保留待核对的动作并作废打卡，清空结果未知 $lose', () async {
      final ex = await ctrl.createWorkoutExercise(name);
      api.losePost = true;
      await expectLater(
        ctrl.createWorkoutLog(ex.id, api.today, sets(2)),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        ctrl.createWorkoutExercise(WorkoutExerciseCreatePayload('划船', null)),
        throwsA(isA<ApiException>()),
      );
      api.losePost = false;
      api.loseClear = lose;
      final oldGeneration = ctrl.workoutLogGeneration;
      if (lose) {
        await expectLater(ctrl.clearAllRecords(), throwsA(isA<ApiException>()));
      } else {
        await ctrl.clearAllRecords();
      }
      expect(ctrl.workoutLogGeneration, greaterThan(oldGeneration));
      expect(ctrl.pendingWorkoutDraft(ex.id, api.today), isNull);
      expect(api.logs, isEmpty);
      await ctrl.createWorkoutExercise(ctrl.pendingExerciseDraft!);
      expect(api.exercises.length, 2);
    });
  }
  test('清空与写入双向互斥，账号切换取消后续 PATCH', () async {
    api.postGate = Completer<void>();
    final pending = ctrl.createWorkoutExercise(name);
    await expectLater(ctrl.clearAllRecords(), throwsA(isA<ApiException>()));
    api.user = 'two';
    await ctrl.bootstrap();
    api.postGate!.complete();
    await expectLater(pending, throwsA(isA<ApiException>()));
    expect(ctrl.pendingExerciseDraft, isNull);
    api.clearGate = Completer<void>();
    final clearing = ctrl.clearAllRecords();
    await expectLater(
      ctrl.createWorkoutExercise(name),
      throwsA(isA<ApiException>()),
    );
    api.clearGate!.complete();
    await clearing;
  });
  test('清空前的迟到读取不会恢复旧周报', () async {
    final ex = await ctrl.createWorkoutExercise(name);
    await ctrl.createWorkoutLog(ex.id, api.today, sets(1));
    final provider = workoutDashboardProvider((
      api.today,
      getWeekRange(api.today).start,
    ));
    final gate = api.readGate = Completer<void>();
    scope.listen(provider, (p, n) {});
    await ctrl.clearAllRecords();
    await scope.pump();
    expect((await scope.read(provider.future)).dayLogs, isEmpty);
    gate.complete();
    await scope.pump();
    expect((await scope.read(provider.future)).dayLogs, isEmpty);
  });
  test('历史空白周补录、双 PR、删动作后编辑旧快照及同名重建', () async {
    ctrl.enterDemoMode();
    final monday = getWeekRange(BizDate.shift(api.today, -35)).start,
        wednesday = BizDate.shift(monday, 2);
    final ex = await ctrl.createWorkoutExercise(name);
    await ctrl.createWorkoutLog(ex.id, monday, sets(1));
    final second = await ctrl.createWorkoutLog(
      ex.id,
      wednesday,
      sets(1, weight: 55),
    );
    var dash = await ctrl.loadWorkoutDashboard(api.today, monday);
    final week = dash.weekReview.current;
    expect(
      (
        week.trainingDays,
        week.exerciseCheckins,
        week.totalSets,
        week.totalVolumeKg,
        week.prCount,
      ),
      (2, 2, 2, 840.0, 1),
    );
    expect(
      (await ctrl.loadWorkoutDetail(ex.id)).summary.bestVolume!.date,
      wednesday,
    );
    expect(dash.dayLogs.any((e) => e.exerciseId == ex.id), isFalse);
    await ctrl.deleteWorkoutExercise(ex.id);
    final edited = await ctrl.updateWorkoutLog(second, sets(1, weight: 45));
    expect(edited.exerciseId, isNull);
    expect(edited.comparison.volumeDeltaKg, -40);
    dash = await ctrl.loadWorkoutDashboard(wednesday, monday);
    expect(dash.weekReview.current.prCount, 0);
    final fresh = await ctrl.createWorkoutExercise(name);
    expect(
      (await ctrl.createWorkoutLog(
        fresh.id,
        wednesday,
        sets(1, weight: 60),
      )).comparison.isFirstRecord,
      true,
    );
    await ctrl.deleteWorkoutLog(edited);
    expect(
      (await ctrl.loadWorkoutDashboard(wednesday, monday)).dayLogs.length,
      1,
    );
  });
  test('Demo 重放编辑和撤销沿用原版本，清空计数包含已撤销记录', () async {
    ctrl.enterDemoMode();
    final ex = await ctrl.createWorkoutExercise(name);
    final row = await ctrl.createWorkoutLog(ex.id, api.today, sets(1));
    final edited = await ctrl.updateWorkoutLog(row, sets(2));
    expect((await ctrl.updateWorkoutLog(row, sets(2))).version, edited.version);
    await ctrl.deleteWorkoutLog(edited);
    await ctrl.deleteWorkoutLog(edited);
    await ctrl.createWorkoutLog(ex.id, api.today, sets(1));
    expect((await ctrl.clearAllRecords()).workoutLogs, 9);
    expect(
      (await ctrl.loadWorkoutDashboard(api.today, api.today)).dayLogs,
      isEmpty,
    );
  });
}
