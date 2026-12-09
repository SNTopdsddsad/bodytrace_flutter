import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/repositories/bodytrace_repository.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import '../test/workout_widget_test.dart' as demo;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  demo.registerWorkoutScenarios(device: true);
  if (!const bool.fromEnvironment('BODYTRACE_E2E_WRITE')) return;
  testWidgets('D2 正式专用账号打卡与清理本轮记录', (t) async {
    final originalPrint = debugPrint;
    debugPrint = (msg, {wrapWidth}) {
      if (msg?.startsWith('[BodyTrace-API]') != true) {
        originalPrint(msg, wrapWidth: wrapWidth);
      }
    };
    addTearDown(() => debugPrint = originalPrint);
    final api = BodyTraceApiClient(baseUrl: AppConfig.defaultBaseUrl()),
        repo = BodyTraceRepository(api);
    final ctrl = BodyTraceController(
      secureStore: FlutterSecureKeyValueStore(),
      apiClient: api,
      autoBootstrap: false,
    );
    addTearDown(ctrl.dispose);
    await ctrl.bootstrap();
    if (ctrl.state.mode != AppSessionMode.live ||
        Uri.parse(ctrl.state.baseUrl).origin != 'https://www.aigcwe.com') {
      fail('请在日常版本登录正式服务端的专用测试账号。');
    }
    final owner = ctrl.sessionGeneration,
        uuid = repo.newRequestId(),
        name = 'D2 真机验收-$uuid',
        bwUuid = repo.newRequestId(),
        bwName = 'Step07 自重验收-$bwUuid';
    final create = WorkoutExerciseCreatePayload(name, '本轮测试'),
        bwCreate = WorkoutExerciseCreatePayload(bwName, '自重'),
        today = BizDate.today();
    final first = BizDate.shift(getWeekRange(today).start, -28),
        second = BizDate.shift(first, 2);
    final ids = <String>{};
    WorkoutLogUpdatePayload set(double kg) =>
        WorkoutLogUpdatePayload([WorkoutSet(weightKg: kg, reps: 8)], null);
    WorkoutLogUpdatePayload bwSet(int reps) => WorkoutLogUpdatePayload([
      WorkoutSet(weightKg: 0, reps: reps),
      WorkoutSet(weightKg: 0, reps: reps),
    ], null);
    String? exerciseId;
    String? bwExerciseId;
    try {
      final ex = await repo.createWorkoutExercise(create, uuid);
      exerciseId = ex.id;
      expect((await repo.createWorkoutExercise(create, uuid)).id, ex.id);
      final p = WorkoutLogCreatePayload(ex.id, first, set(50)),
          logUuid = repo.newRequestId();
      final a = await repo.createWorkoutLog(p, logUuid);
      ids.add(a.id);
      expect((await repo.createWorkoutLog(p, logUuid)).id, a.id);
      final b = await ctrl.createWorkoutLog(ex.id, second, set(55));
      ids.add(b.id);
      expect(
        (b.comparison.isVolumePr, b.comparison.isMaxWeightPr),
        (true, true),
      );
      final changed = await ctrl.updateWorkoutLog(b, set(45));
      expect(changed.version, b.version + 1);
      expect(
        (await ctrl.loadWorkoutDetail(ex.id)).summary.bestVolume!.valueKg,
        400,
      );
      await ctrl.updateWorkoutExercise(
        ex,
        WorkoutExerciseCreatePayload(name, '已修改'),
      );
      await ctrl.setWorkoutArchived(ex.id, true);
      await ctrl.setWorkoutArchived(ex.id, false);
      await ctrl.deleteWorkoutExercise(ex.id);
      final day = await ctrl.loadWorkoutDashboard(second, first);
      final snapshot = day.dayLogs.singleWhere((e) => e.id == b.id);
      expect(snapshot.exerciseId, isNull);
      expect(snapshot.exerciseName, name);
      expect(day.weekReview.entries.where((e) => ids.contains(e.id)).length, 2);
      await ctrl.updateWorkoutLog(snapshot, set(60));

      // Step 07 live verification: 0 kg bodyweight create, comparison, update & detail
      final bwEx = await repo.createWorkoutExercise(bwCreate, bwUuid);
      bwExerciseId = bwEx.id;
      final bwLog1 = await ctrl.createWorkoutLog(bwEx.id, first, bwSet(10));
      ids.add(bwLog1.id);
      expect(
        (
          bwLog1.totalVolumeKg,
          bwLog1.maxWeightKg,
          bwLog1.totalReps,
          bwLog1.comparison.isFirstRecord,
          bwLog1.comparison.isVolumePr,
          bwLog1.comparison.isMaxWeightPr,
        ),
        (0.0, 0.0, 20, true, false, false),
      );
      final bwLog2 = await ctrl.createWorkoutLog(bwEx.id, second, bwSet(12));
      ids.add(bwLog2.id);
      expect(
        (
          bwLog2.totalVolumeKg,
          bwLog2.maxWeightKg,
          bwLog2.totalReps,
          bwLog2.comparison.volumeDeltaPct,
          bwLog2.comparison.repsDelta,
          bwLog2.comparison.isVolumePr,
          bwLog2.comparison.isMaxWeightPr,
        ),
        (0.0, 0.0, 24, null, 4, false, false),
      );
      final bwUpdated = await ctrl.updateWorkoutLog(bwLog2, bwSet(15));
      expect(bwUpdated.version, bwLog2.version + 1);
      expect((bwUpdated.totalReps, bwUpdated.comparison.repsDelta), (30, 10));
      final bwDetail = await ctrl.loadWorkoutDetail(bwEx.id);
      expect(bwDetail.history.length, 2);
      expect(isPureBodyweightHistory(bwDetail.history), isTrue);
    } finally {
      if (ctrl.sessionGeneration != owner) fail('验收期间会话已切换，需核对本轮唯一动作 $name。');
      final testNames = {name, bwName};
      final owned = (await repo.getWorkoutExercises())
          .where(
            (e) =>
                e.id == exerciseId ||
                e.id == bwExerciseId ||
                testNames.contains(e.name),
          )
          .toList();
      final ownExerciseIds = {
        ?exerciseId,
        ?bwExerciseId,
        ...owned.map((e) => e.id),
      };
      for (final d in [first, second]) {
        final dash = await ctrl.loadWorkoutDashboard(d, first);
        for (final entry in dash.dayLogs.where(
          (e) =>
              ids.contains(e.id) ||
              ownExerciseIds.contains(e.exerciseId) ||
              testNames.contains(e.exerciseName),
        )) {
          await ctrl.deleteWorkoutLog(entry);
        }
      }
      for (final e in owned) {
        await ctrl.deleteWorkoutExercise(e.id);
      }
      expect(
        (await repo.getWorkoutExercises()).where(
          (e) => testNames.contains(e.name),
        ),
        isEmpty,
      );
      for (final d in [first, second]) {
        expect(
          (await ctrl.loadWorkoutDashboard(d, first)).dayLogs.where(
            (e) => ids.contains(e.id) || testNames.contains(e.exerciseName),
          ),
          isEmpty,
        );
      }
    }
    binding.reportData = {
      'liveWorkouts': true,
      'liveBodyweightZeroKg': true,
      'cleanupVerified': true,
    };
  });
}
