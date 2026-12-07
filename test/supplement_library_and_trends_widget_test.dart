import 'dart:async';

import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:bodytrace_flutter/features/trends/diet_trends_chart.dart';
import 'package:bodytrace_flutter/features/trends/diet_trends_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() => registerD1Scenarios();

class _DelayedDateController extends BodyTraceController {
  _DelayedDateController()
    : super(secureStore: MemoryKeyValueStore(), autoBootstrap: false);
  final loaded = Completer<void>();
  int selections = 0;

  @override
  Future<void> selectDate(String ymd) async {
    selections++;
    await loaded.future;
    await super.selectDate(ymd);
  }
}

void registerD1Scenarios({bool device = false}) {
  Future<BodyTraceController> open(
    WidgetTester t,
    Widget home, {
    BodyTraceController? controller,
  }) async {
    if (!device) {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
    }
    final ctrl =
        (controller ??
              BodyTraceController(
                secureStore: MemoryKeyValueStore(),
                autoBootstrap: false,
              ))
          ..enterDemoMode();
    final scope = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    addTearDown(scope.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: SafeArea(child: home)),
        ),
      ),
    );
    await t.pumpAndSettle();
    return ctrl;
  }

  Future<void> enter(WidgetTester t, Finder field, String value) async {
    await Scrollable.ensureVisible(t.element(field), alignment: .35);
    await t.pumpAndSettle();
    final controller = t.widget<TextField>(field).controller!;
    if (!device) {
      await t.enterText(field, value);
    } else {
      final edit = t.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      edit.requestKeyboard();
      await t.pump();
      final watch = Stopwatch()..start();
      while (t.view.viewInsets.bottom == 0 &&
          watch.elapsed < const Duration(seconds: 4)) {
        await t.pump(const Duration(milliseconds: 80));
      }
      expect(t.view.viewInsets.bottom, greaterThan(0), reason: '输入时系统软键盘应已弹出');
      expect(edit.mounted, isTrue, reason: '键盘弹出后应保留编辑中的字段');
      edit.updateEditingValue(
        TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.pumpAndSettle();
    expect(controller.text, value);
  }

  Future<void> tap(WidgetTester t, String label, {bool last = false}) async {
    final found = find.text(label);
    if (['补剂库', '今日打卡', '+ 新建', '习惯月历'].contains(label)) {
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await t.pumpAndSettle();
    }
    if (found.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        found,
        280,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 22,
      );
    }
    final f = last ? found.last : found.first;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Finder labeledField(String label) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is BodyTraceLabeledField && w.label == label,
    ),
    matching: find.byType(TextField),
  );

  testWidgets('D1 补剂模板、软键盘保存、快记撤销、暂停恢复与快照删除', (t) async {
    final ctrl = await open(t, const SupplementsScreen());
    await tap(t, '补剂库');
    await tap(t, '+ 新建');
    await tap(t, '维生素 C');
    final name = labeledField('名称');
    await enter(t, name, 'D1 测试补剂');
    await t.pumpAndSettle();
    if (!device) {
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pumpAndSettle();
    }
    await tap(t, '保存补剂');
    if (!device) {
      t.view.resetViewInsets();
      await t.pumpAndSettle();
    }
    expect(ctrl.state.supplements!.supplements.last.name, 'D1 测试补剂');
    await tap(t, '今日打卡');
    await tap(t, '+ 记一次');
    await tap(t, '+ 记一次');
    final id = ctrl.state.supplements!.supplements.last.id;
    expect(
      ctrl.state.supplements!.intakes.where((e) => e.supplementId == id).length,
      2,
    );
    await tap(t, '撤销', last: true);
    expect(
      ctrl.state.supplements!.intakes.where((e) => e.supplementId == id).length,
      1,
    );
    final list = find.byType(ListView).first;
    Future<void> top() async {
      final scroll = t.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
    }

    await top();
    await tap(t, '习惯月历');
    await tap(t, '30 天');
    expect(find.text('近 30 天服用规律点阵'), findsOneWidget);
    await top();
    await tap(t, '补剂库');
    Future<void> action(String label) async {
      final name = find.text('D1 测试补剂');
      if (name.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          name,
          250,
          scrollable: find.byType(Scrollable).first,
        );
      }
      final row = find.ancestor(
        of: name,
        matching: find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'supplement-library-row-',
              ),
        ),
      );
      final btn = find.descendant(of: row, matching: find.text(label));
      await t.ensureVisible(btn);
      await t.pumpAndSettle();
      await t.tap(btn);
      await t.pumpAndSettle();
    }

    await action('暂停');
    expect(ctrl.state.supplements!.supplements.last.isActive, isFalse);
    await action('恢复');
    await tap(t, 'D1 测试补剂');
    await tap(t, '删除补剂');
    await tap(t, '确认删除');
    final old = ctrl.state.supplements!.intakes.singleWhere(
      (e) => e.name == 'D1 测试补剂',
    );
    expect(old.supplementId, isNull);
    expect(old.spec, '500mg');
    expect(t.takeException(), isNull);
  });
  testWidgets('D1 常规补剂多时段份数、星期频率与输入精度', (t) async {
    final ctrl = await open(t, const SupplementsScreen());
    await tap(t, '补剂库');
    await tap(t, '+ 新建');
    await tap(t, '复合维生素');
    Future<void> type(String label, String value) async {
      final f = labeledField(label);
      await enter(t, f, value);
    }

    await type('名称', 'D1 分时补剂');
    await type('默认数量', '1.234');
    await tap(t, '保存补剂');
    expect(find.text('份数须为 0.01–100，最多两位小数。'), findsOneWidget);
    await type('默认数量', '1');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await tap(t, '睡前');
    await type('睡前份数', '2');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await tap(t, '自定义星期');
    await tap(t, '周一');
    await tap(t, '周三');
    await tap(t, '周五');
    await tap(t, '保存补剂');
    final item = ctrl.state.supplements!.supplements.last;
    expect(item.weekdays, [0, 2, 4]);
    expect(item.schedule.map((s) => (s.slot.apiValue, s.quantity)), [
      ('breakfast', 1.0),
      ('bedtime', 2.0),
    ]);
    expect(t.takeException(), isNull);
  });
  testWidgets('方案B 临时服用快捷填充、常规明细折叠展开与月历点阵查日期', (t) async {
    final ctrl = await open(t, const SupplementsScreen());
    // Ad-hoc sheet header shows clean date copy (never tab label "今日打卡").
    await tap(t, '临时');
    expect(find.text('记录临时服用'), findsOneWidget);
    expect(find.text('今天 · 不改动常规计划清单'), findsOneWidget);
    await tap(t, '维 C 泡腾片');
    await tap(t, '记录本次服用');
    expect(find.text('今日补充记录'), findsOneWidget);
    expect(find.text('维 C 泡腾片'), findsOneWidget);

    // Collapsible regular check-in drawer expands and shows details cleanly.
    await tap(t, '展开核对');
    expect(find.text('收起'), findsOneWidget);

    // Habit calendar displays visual legend and supports inspecting a dot date.
    await tap(t, '习惯月历');
    expect(find.text('轻点圆点查日期'), findsOneWidget);
    expect(find.text('未开始/休息'), findsOneWidget);
    await tap(t, '30 天');
    expect(find.text('近 30 天服用规律点阵'), findsOneWidget);
    expect(ctrl.state.supplements, isNotNull);
    expect(t.takeException(), isNull);
  });
  testWidgets('多选提示清晰且已打卡补剂改时段后自动迁移今日打卡无重复', (t) async {
    final ctrl = await open(t, const SupplementsScreen());
    final dash = ctrl.state.supplements!;
    // Find a scheduled supplement already checked in today (single slot).
    final checkedIntake = dash.intakes.firstWhere(
      (e) => e.supplementId != null && !e.isAdhoc,
    );
    final targetSupp = dash.supplements.firstWhere(
      (s) => s.id == checkedIntake.supplementId,
    );
    final oldSlot = checkedIntake.slot;
    final newSlot = oldSlot == SupplementSlot.dinner
        ? SupplementSlot.bedtime
        : SupplementSlot.dinner;

    await tap(t, '补剂库');
    await tap(t, targetSupp.name);
    expect(find.text('每日 1 次'), findsOneWidget);

    // Add a second slot -> multi-select warning pill appears immediately.
    await tap(t, newSlot.label);
    expect(find.text('每日 2 次 · 点已选可取消'), findsOneWidget);

    // Remove the old slot -> migration toggle appears automatically.
    await tap(t, oldSlot.label);
    expect(
      find.text('同步将今日已打卡记录移至「${newSlot.label}」'),
      findsOneWidget,
    );

    await tap(t, '保存补剂');
    await tap(t, '今日打卡');

    final updatedIntakes = ctrl.state.supplements!.intakes
        .where((e) => e.supplementId == targetSupp.id)
        .toList();
    expect(updatedIntakes, hasLength(1));
    expect(updatedIntakes.single.slot, newSlot);
    expect(find.text('今日补充记录'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('D1 日记进入趋势、切换三个周期、滑选日期并回看餐卡', (t) async {
    final ctrl = await open(
      t,
      JournalScreen(
        onOpenSupplements: () {},
        onOpenBody: () {},
        onOpenCapture: () {},
      ),
    );
    await tap(t, '趋势');
    expect(find.text('营养趋势'), findsOneWidget);
    await tap(t, '90天');
    await tap(t, '宏量对比');
    await tap(t, '仅热量');
    await tap(t, '7天');
    await tap(t, '热量+蛋白');
    final chart = find
        .descendant(
          of: find.byType(DietTrendsChart),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter != null,
          ),
        )
        .first;
    await t.ensureVisible(chart);
    final rect = t.getRect(chart);
    await t.dragFrom(rect.center, Offset(-rect.width * .48, 0));
    await t.pumpAndSettle();
    await tap(t, '查看当日');
    expect(ctrl.state.selectedDate, BizDate.shift(ctrl.state.today, -6));
    expect(ctrl.state.summary!.allEntries.single.name, '白水');
    expect(t.takeException(), isNull);
  });

  for (final covered in [false, true]) {
    testWidgets(covered ? '趋势加载完成后保留新打开的页面' : '连点查看当日只返回一次', (t) async {
      final ctrl = _DelayedDateController();
      await open(
        t,
        JournalScreen(
          onOpenSupplements: () {},
          onOpenBody: () {},
          onOpenCapture: () {},
        ),
        controller: ctrl,
      );
      await tap(t, '趋势');
      final day = find.text('查看当日');
      await t.ensureVisible(day);
      await t.tap(day);
      await t.tap(day);
      await t.pump();
      expect(ctrl.selections, 1);
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, '查看当日')).onPressed,
        isNull,
      );
      if (covered) {
        final nav = Navigator.of(t.element(find.byType(DietTrendsScreen)));
        unawaited(
          nav.push<void>(
            MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('其他页面')),
            ),
          ),
        );
        await t.pumpAndSettle();
      }
      ctrl.loaded.complete();
      await t.pumpAndSettle();
      expect(find.text(covered ? '其他页面' : '趋势'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
