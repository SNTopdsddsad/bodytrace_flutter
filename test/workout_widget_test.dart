import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/domain/workout_helper.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/workout_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/workouts/workout_entry_cards.dart';
import 'package:bodytrace_flutter/features/workouts/workout_exercise_chart.dart';
import 'package:bodytrace_flutter/features/workouts/workout_rest_timer.dart';
import 'package:bodytrace_flutter/features/workouts/workout_set_editor_sheet.dart';
import 'package:bodytrace_flutter/features/workouts/workout_widgets.dart';
import 'package:bodytrace_flutter/features/workouts/workouts_screen.dart';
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
    expect(find.text('今日动作库已全部记录 ✦'), findsNothing);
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
    // Hero displays open-air count without a misleading "/totalLibrary" denominator
    expect(find.text('1/1', findRichText: true), findsNothing);
    expect(find.text('1 项', findRichText: true), findsOneWidget);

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
    expect(find.textContaining('0–1000'), findsOneWidget);
    await tap(t, find.text('+2.5kg'));
    expect(find.textContaining('0–1000'), findsNothing);
    await tap(t, find.text('+1次'));
    await tap(t, find.text('保存打卡'));
    if (!device) {
      t.view.resetViewInsets();
      await t.pumpAndSettle();
    }
    expect(find.byType(WorkoutSetEditorSheet), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Step 07：无全库分母、0 kg 自重全链路、纯自重走势、分化筛选与组间计时器', (t) async {
    final ctrl = await open(t);
    final today = ctrl.state.today;
    final yesterday = BizDate.shift(today, -1);

    // Verify no "/N" library denominator in hero when only a subset is trained
    final initialExercises = (await ctrl.loadWorkoutDashboard(
      today,
      today,
    )).exercises;
    expect(
      find.textContaining('/${initialExercises.length}', findRichText: true),
      findsNothing,
    );

    // Split filter: switch to 自重 and verify Pull-up appears while Bench Press hides
    await tap(t, find.byKey(const ValueKey('workout-split-bodyweight')));
    expect(find.text('引体向上'), findsOneWidget);
    expect(find.text('杠铃平板卧推'), findsNothing);

    final pullUp = initialExercises.singleWhere((e) => e.name == '引体向上');
    // Seed an earlier 0 kg session so trend chart has 2 points and compares reps
    await ctrl.createWorkoutLog(
      pullUp.id,
      yesterday,
      WorkoutLogUpdatePayload(const [
        WorkoutSet(weightKg: 0, reps: 8),
        WorkoutSet(weightKg: 0, reps: 8),
      ], null),
    );
    await t.pumpAndSettle();

    // Check in today with 0 kg × 10 (3 sets) via bodyweight auto-fill + copy-last-set
    final pullUpRow = find.byKey(ValueKey('workout-pending-${pullUp.id}'));
    await tap(t, find.descendant(of: pullUpRow, matching: find.text('打卡')));
    expect(t.widget<TextField>(setField('重量 kg').first).controller!.text, '0');
    await type(t, setField('次数').first, '10');
    await tap(t, find.text('+ 复制上一组'));
    // Auto rest timer starts when adding a set
    expect(find.textContaining('休息 '), findsOneWidget);
    await tap(
      t,
      find.descendant(
        of: find.byType(WorkoutSetEditorSheet),
        matching: find.text('+15s'),
      ),
    );
    await tap(t, find.text('+ 复制上一组'));
    await tap(t, find.text('保存打卡'));
    expect(find.byType(WorkoutSetEditorSheet), findsNothing);

    // Floating rest timer persists on WorkoutsScreen and supports pause / reset
    expect(find.byType(WorkoutRestTimerFloatingBar), findsOneWidget);
    await tap(t, find.text('暂停'));
    expect(find.text('继续'), findsOneWidget);
    await tap(t, find.byTooltip('重置计时'));
    await tap(t, find.byTooltip('收起计时器'));

    // Card renders 自重 × 10 instead of 0 × 10 and reps delta instead of 0 kg
    final pullUpCard = find.ancestor(
      of: find.text('引体向上'),
      matching: find.byType(WorkoutEntryCard),
    );
    expect(
      find.descendant(
        of: pullUpCard,
        matching: find.text('自重 × 10', findRichText: true),
      ),
      findsNWidgets(3),
    );
    expect(
      find.descendant(of: pullUpCard, matching: find.text('↑ +14 次')),
      findsOneWidget,
    );

    // Open single-exercise detail: auto-switches to total reps / single-set peak reps
    await tap(
      t,
      find.descendant(of: pullUpCard, matching: find.text('走势')),
    );
    expect(find.text('历史最高总次数'), findsOneWidget);
    expect(find.text('单组最多次数'), findsOneWidget);
    expect(find.text('总次数'), findsOneWidget);
    expect(find.text('单组最高'), findsOneWidget);
    await tap(t, find.text('单组最高'));
    expect(find.text('10 次'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('Step 07：BodyScreen 与 JournalScreen 动态展示实时力量训练摘要', (t) async {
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
    expect(find.byKey(const ValueKey('body-workout-entry-card')), findsOneWidget);
    expect(find.textContaining('本周已练'), findsOneWidget);

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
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
      ),
    );
    await t.pumpAndSettle();
    final strip = find.byKey(const ValueKey('journal-workout-strip'));
    await t.scrollUntilVisible(
      strip,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(strip, findsOneWidget);
    expect(find.textContaining('力量训练'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('Step 07 回归：360×800 与 1.3x 大字号下零溢出、历史补录不自动弹计时、退页自动清理计时器', (
    t,
  ) async {
    if (!device) {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 800);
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    BodyWorkoutEntryCard(onTap: () => openWorkouts(context)),
                    const JournalWorkoutStrip(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await tap(t, find.byKey(const ValueKey('body-workout-entry-card')));
    // Switch to a past date and verify "+ 复制上一组" does not auto-trigger timer
    final pastDay = BizDate.shift(ctrl.state.today, -1);
    await tap(t, find.byKey(ValueKey('workout-date-$pastDay')));
    final ex = (await ctrl.loadWorkoutDashboard(
      pastDay,
      pastDay,
    )).exercises.first;
    final pastRow = find.byKey(ValueKey('workout-pending-${ex.id}'));
    await tap(t, find.descendant(of: pastRow, matching: find.text('打卡')));
    await type(t, setField('重量 kg').first, '60');
    await type(t, setField('次数').first, '8');
    await tap(t, find.text('+ 复制上一组'));
    expect(find.textContaining('休息 '), findsNothing);

    // Manually start timer inside sheet and verify zero overflow at 360px + 1.3x
    await tap(
      t,
      find.descendant(
        of: find.byType(WorkoutSetEditorSheet),
        matching: find.text('90s'),
      ),
    );
    expect(find.textContaining('休息 '), findsOneWidget);
    expect(t.takeException(), isNull);

    await tap(t, find.text('保存打卡'));
    expect(find.byType(WorkoutRestTimerFloatingBar), findsOneWidget);

    // Switch to 动作库 tab while timer chip is active in 360px + 1.3x header
    await tap(t, find.text('动作库'));
    expect(find.text('+ 新建动作'), findsOneWidget);
    expect(t.takeException(), isNull);

    // Pop WorkoutsScreen: autoDispose timer cleans up cleanly with no leak
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(scope.read(workoutRestTimerProvider).isActive, isFalse);
    expect(t.takeException(), isNull);
  });
}
