import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/workouts/workout_exercise_chart.dart';
import 'package:bodytrace_flutter/features/workouts/workout_set_editor_sheet.dart';
import 'package:bodytrace_flutter/features/workouts/workout_widgets.dart';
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

  Finder labeledField(String label) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is BodyTraceLabeledField && w.label == label,
    ),
    matching: find.byType(TextField),
  );

  Finder setField(String semanticLabel) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == semanticLabel,
    ),
    matching: find.byType(TextField),
  );

  testWidgets('D2 小屏从身体进入，历史空白日逐组补录、复制、加一组快调、走势与撤销', (t) async {
    final ctrl = await open(t);
    final monday = getWeekRange(ctrl.state.today).start;
    final day = BizDate.shift(monday, -26);
    await tap(t, find.text('周复盘'));
    for (var i = 0; i < 4; i++) {
      await tap(t, find.byTooltip('上一周'));
    }
    await tap(t, find.byKey(ValueKey('workout-date-$day')));
    final ex = (await ctrl.loadWorkoutDashboard(day, day)).exercises.first;
    final pendingRow = find.byKey(ValueKey('workout-pending-${ex.id}'));
    await tap(t, find.descendant(of: pendingRow, matching: find.text('打卡')));
    await type(t, setField('重量 kg').first, '62.5');
    await type(t, setField('次数').first, '8');
    await tap(t, find.text('+ 复制上一组'));
    expect(find.text('1,000'), findsOneWidget);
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

    // Proposal B quick-append set + one-handed stepper bar
    await tap(t, find.text('+ 加一组').first);
    await tap(t, find.text('+2.5kg'));
    await tap(t, find.text('+1次'));
    await tap(t, find.text('保存修改'));
    final updated = (await ctrl.loadWorkoutDashboard(day, day)).dayLogs.single;
    expect(updated.setCount, 3);
    expect(updated.sets.last, const WorkoutSet(weightKg: 65, reps: 9));

    await tap(t, find.text('走势'));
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
    final row = find.byKey(ValueKey('workout-pending-${ex.id}'));
    await tap(t, find.descendant(of: row, matching: find.text('打卡')));
    await type(t, setField('重量 kg').first, '60');
    await tap(t, find.text('带入上次（2 组）'));
    expect(t.widget<TextField>(setField('重量 kg').last).controller!.text, '20');
    expect(t.widget<TextField>(setField('次数').last).controller!.text, '12');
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

    Finder libRow(String id) => find.byKey(ValueKey('workout-lib-$id'));

    await tap(
      t,
      find.descendant(
        of: libRow(exercises.first.id),
        matching: find.text(exercises.first.name),
      ),
    );
    await tap(t, find.text('编辑动作'));
    await tap(t, find.text('删除动作'));
    await tap(t, find.text('取消'));
    expect(find.text('保存动作'), findsOneWidget);
    await tap(t, find.text('删除动作'));
    await tap(t, find.text('确认删除'));
    expect(find.text('动作走势'), findsNothing);
    expect(libRow(exercises.first.id), findsNothing);

    final other = exercises[1];
    await tap(
      t,
      find.descendant(of: libRow(other.id), matching: find.text(other.name)),
    );
    await ctrl.deleteWorkoutExercise(other.id);
    await t.pumpAndSettle();
    expect(find.textContaining('点击重试'), findsNothing);
    await tap(t, find.text('动作已删除，返回训练页'));
    expect(find.text('+ 新建动作'), findsOneWidget);
    expect(libRow(other.id), findsNothing);
  });

  testWidgets('D2 模板建动作、排序模式、归档恢复与删除', (t) async {
    final ctrl = await open(t);
    await tap(t, find.text('动作库'));
    await tap(t, find.text('+ 新建动作'));
    await tap(t, find.text('哑铃弯举').last);
    expect(
      t.widget<TextField>(labeledField('动作名称')).controller!.text,
      '哑铃弯举',
    );
    await type(t, labeledField('动作名称'), 'D2 模板动作');
    await tap(t, find.text('保存动作'));
    Future<List<WorkoutExercise>> listEx() async =>
        (await ctrl.loadWorkoutDashboard(
          ctrl.state.today,
          ctrl.state.today,
        )).exercises;
    Future<List<String>> names() async =>
        (await listEx()).map((e) => e.name).toList();
    expect((await names()).last, 'D2 模板动作');

    // Toggle sort mode, move up, and finish sorting
    await tap(t, find.text('调整顺序'));
    await tap(t, find.byTooltip('上移动作').last);
    expect((await names())[(await names()).length - 2], 'D2 模板动作');
    await tap(t, find.text('完成排序'));

    final created = (await listEx()).singleWhere((e) => e.name == 'D2 模板动作');
    final createdRow = find.byKey(ValueKey('workout-lib-${created.id}'));
    await tap(t, find.descendant(of: createdRow, matching: find.text('归档')));
    expect(find.text('已归档'), findsOneWidget);
    await tap(t, find.text('恢复'));
    expect(find.text('已归档'), findsNothing);
    await tap(t, find.descendant(of: createdRow, matching: find.text('编辑')));
    await tap(t, find.text('删除动作'));
    await tap(t, find.text('确认删除'));
    expect(await names(), isNot(contains('D2 模板动作')));
    expect(t.takeException(), isNull);
  });

  testWidgets('D2 边界回归：全归档不误报达成、30 组折叠、超长备注与矮屏键盘安全', (t) async {
    final ctrl = await open(t);
    final today = ctrl.state.today;
    final initial = (await ctrl.loadWorkoutDashboard(today, today)).exercises;
    for (final ex in initial) {
      await ctrl.setWorkoutArchived(ex.id, true);
    }
    await t.pumpAndSettle();
    expect(find.text('今日常练已全部达成 ✦'), findsNothing);
    expect(find.text('当前没有启用中的常练动作'), findsOneWidget);
    await tap(t, find.text('去动作库恢复'));
    expect(find.text('已归档'), findsOneWidget);

    await tap(t, find.text('今日打卡'));
    final longNote = List.filled(16, '杠铃总重注意事项').join('，');
    final ex = await ctrl.createWorkoutExercise(
      WorkoutExerciseCreatePayload('极限边界卧推', longNote),
    );
    await ctrl.createWorkoutLog(
      ex.id,
      today,
      WorkoutLogUpdatePayload(
        List.filled(30, const WorkoutSet(weightKg: 50, reps: 8)),
        null,
      ),
    );
    await t.pumpAndSettle();
    final maxSetCard = find.ancestor(
      of: find.text('极限边界卧推'),
      matching: find.byType(WorkoutEntryCard),
    );
    expect(
      find.descendant(of: maxSetCard, matching: find.text('+22 组')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: maxSetCard, matching: find.text('+ 加一组')),
      findsNothing,
    );
    // Hero numerator only counts active exercises, never > denominator (e.g. 3/1)
    expect(find.text('1/1', findRichText: true), findsOneWidget);

    // Trigger validation error in a compact viewport + keyboard, then verify clearing on edit
    final ex2 = await ctrl.createWorkoutExercise(
      WorkoutExerciseCreatePayload('矮屏测试动作', longNote),
    );
    await t.pumpAndSettle();
    if (!device) {
      t.view.physicalSize = const Size(390, 520);
      await t.pumpAndSettle();
    }
    final pendingRow = find.byKey(ValueKey('workout-pending-${ex2.id}'));
    await tap(t, find.descendant(of: pendingRow, matching: find.text('打卡')));
    if (!device) {
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pumpAndSettle();
    }
    await tap(t, find.text('保存打卡'));
    expect(find.textContaining('0.01–1000'), findsOneWidget);
    await tap(t, find.text('+2.5kg'));
    expect(find.textContaining('0.01–1000'), findsNothing);
    await tap(t, find.text('+1次'));
    await tap(t, find.text('保存打卡'));
    if (!device) {
      t.view.resetViewInsets();
      await t.pumpAndSettle();
    }
    expect(find.byType(WorkoutSetEditorSheet), findsNothing);
    expect(t.takeException(), isNull);
  });
}
