import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/workouts/workout_exercise_chart.dart';
import 'package:bodytrace_flutter/features/workouts/workout_set_editor_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() => registerWorkoutScenarios();
void registerWorkoutScenarios({bool device = false}) {
  Future<BodyTraceController> open(WidgetTester t) async {
    if (!device) {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
    }
    final ctrl = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      autoBootstrap: false,
    )..enterDemoMode();
    final scope = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    addTearDown(scope.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: BodyScreen(
              selectedKind: MeasurementKind.weight,
              onKindChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('力量训练'));
    await t.pumpAndSettle();
    return ctrl;
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> type(WidgetTester t, Finder field, String value) async {
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    if (!device) {
      await t.enterText(field, value);
    } else {
      final edit = t.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      edit.requestKeyboard();
      final watch = Stopwatch()..start();
      while (t.view.viewInsets.bottom == 0 &&
          watch.elapsed < const Duration(seconds: 4)) {
        await t.pump(const Duration(milliseconds: 80));
      }
      expect(t.view.viewInsets.bottom, greaterThan(0));
      edit.updateEditingValue(
        TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        ),
      );
    }
    await t.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  testWidgets('D2 小屏从身体进入，历史空白日逐组补录、复制、走势与撤销', (t) async {
    final ctrl = await open(t);
    final monday = getWeekRange(ctrl.state.today).start,
        day = BizDate.shift(monday, -26);
    await tap(t, find.text('周复盘'));
    for (var i = 0; i < 4; i++) {
      await tap(t, find.byTooltip('上一周'));
    }
    await tap(t, find.byKey(ValueKey('workout-date-$day')));
    final ex = (await ctrl.loadWorkoutDashboard(day, day)).exercises.first;
    final row = find.ancestor(
      of: find.text(ex.name).first,
      matching: find.byType(ListTile),
    );
    await tap(t, find.descendant(of: row, matching: find.text('打卡')));
    await type(t, field('重量 kg').first, '62.5');
    await type(t, field('次数').first, '8');
    await tap(t, find.text('+ 复制上一组'));
    expect(find.textContaining('总容量 1,000 kg'), findsOneWidget);
    if (!device) {
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pumpAndSettle();
    }
    expect(find.text('保存打卡').hitTestable(), findsOneWidget);
    await tap(t, find.text('保存打卡'));
    if (!device) {
      t.view.resetViewInsets();
      await t.pumpAndSettle();
    }
    expect(find.byType(WorkoutSetEditorSheet), findsNothing);
    final saved = (await ctrl.loadWorkoutDashboard(day, day)).dayLogs.single;
    expect((saved.totalVolumeKg, saved.setCount), (1000.0, 2));
    await tap(t, find.text('走势 →'));
    await tap(t, find.text('最大重量').last);
    final chart = find.byType(WorkoutExerciseChart);
    final plot = find
        .descendant(of: chart, matching: find.byType(CustomPaint))
        .last;
    await t.ensureVisible(plot);
    await t.drag(plot, const Offset(-90, 0));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, find.text('撤销').first);
    await tap(t, find.text('撤销打卡'));
    expect((await ctrl.loadWorkoutDashboard(day, day)).dayLogs, isEmpty);
    expect(t.takeException(), isNull);
  });
  testWidgets('D2 带入上次替换正在输入的组，保存后按当日次数计数', (t) async {
    final ctrl = await open(t);
    final today = ctrl.state.today;
    final ex = await ctrl.createWorkoutExercise(
      WorkoutExerciseCreatePayload('带入训练', null),
    );
    await ctrl.createWorkoutLog(
      ex.id,
      BizDate.shift(today, -1),
      WorkoutLogUpdatePayload([
        const WorkoutSet(weightKg: 25.5, reps: 9),
        const WorkoutSet(weightKg: 20, reps: 12),
      ], null),
    );
    await t.pumpAndSettle();
    final tile = find.ancestor(
      of: find.text(ex.name),
      matching: find.byType(ListTile),
    );
    await tap(t, find.descendant(of: tile, matching: find.text('打卡')));
    await type(t, field('重量 kg').first, '60');
    await tap(t, find.text('带入上次（2 组）'));
    expect(t.widget<TextField>(field('次数').last).controller!.text, '12');
    await tap(t, find.text('保存打卡'));
    final entry = (await ctrl.loadWorkoutDashboard(
      today,
      today,
    )).dayLogs.singleWhere((e) => e.exerciseId == ex.id);
    expect(
      (entry.setCount, entry.totalReps, entry.totalVolumeKg),
      (2, 21, 469.5),
    );
    await ctrl.updateWorkoutExercise(
      ex,
      WorkoutExerciseCreatePayload('已改名训练', null),
    );
    final history = (await ctrl.loadWorkoutDetail(ex.id)).history;
    expect(history.length, 2);
    expect(history.first.id, entry.id);
    expect(history.every((log) => log.exerciseName == '已改名训练'), isTrue);
    expect(t.takeException(), isNull);
  });
  testWidgets('D2 从动作走势删除后回到动作库，已在别处删除时也可返回', (t) async {
    final ctrl = await open(t);
    await tap(t, find.text('动作库'));
    final today = ctrl.state.today;
    final exercises = (await ctrl.loadWorkoutDashboard(today, today)).exercises;
    Finder tile(String name) => find.widgetWithText(ListTile, name);

    await tap(t, tile(exercises.first.name));
    await tap(t, find.text('编辑动作'));
    await tap(t, find.text('删除动作'));
    await tap(t, find.text('取消'));
    expect(find.text('保存动作'), findsOneWidget);
    await tap(t, find.text('删除动作'));
    await tap(t, find.text('确认删除'));
    expect(find.text('动作走势'), findsNothing);
    expect(tile(exercises.first.name), findsNothing);

    final other = exercises[1];
    await tap(t, tile(other.name));
    await ctrl.deleteWorkoutExercise(other.id);
    await t.pumpAndSettle();
    expect(find.textContaining('点击重试'), findsNothing);
    await tap(t, find.text('动作已删除，返回训练页'));
    expect(find.text('+ 新建动作'), findsOneWidget);
    expect(tile(other.name), findsNothing);
  });
  testWidgets('D2 模板建动作、排序、归档恢复与删除', (t) async {
    final ctrl = await open(t);
    await tap(t, find.text('动作库'));
    await tap(t, find.text('+ 新建动作'));
    await tap(t, find.text('哑铃弯举').last);
    expect(t.widget<TextField>(field('动作名称')).controller!.text, '哑铃弯举');
    await type(t, field('动作名称'), 'D2 模板动作');
    await tap(t, find.text('保存动作'));
    Future<List<String>> names() async => (await ctrl.loadWorkoutDashboard(
      ctrl.state.today,
      ctrl.state.today,
    )).exercises.map((e) => e.name).toList();
    expect((await names()).last, 'D2 模板动作');
    await tap(t, find.byTooltip('上移动作').last);
    expect((await names())[(await names()).length - 2], 'D2 模板动作');
    await tap(t, find.text('归档').at((await names()).length - 2));
    expect(find.text('已归档'), findsOneWidget);
    await tap(t, find.text('恢复'));
    expect(find.text('已归档'), findsNothing);
    final tile = find.ancestor(
      of: find.text('D2 模板动作'),
      matching: find.byType(ListTile),
    );
    await tap(t, find.descendant(of: tile, matching: find.text('编辑')));
    await tap(t, find.text('删除动作'));
    await tap(t, find.text('确认删除'));
    expect(await names(), isNot(contains('D2 模板动作')));
    expect(t.takeException(), isNull);
  });
}
