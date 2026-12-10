import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/journal/journal_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'meal_copy_state_test.dart' show CopyApi, CopyController, date, source;

class _MealsController extends CopyController {
  _MealsController(super.api) {
    state = state.copyWith(
      recentMeals: [
        RecentMealSummary(
          date: date,
          mealType: MealType.lunch,
          label: '午餐',
          itemCount: 1,
          totals: source.totals,
          items: source.items,
        ),
        source,
      ],
    );
  }
}

Future<void> _openJournal(
  WidgetTester tester,
  CopyController controller,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => controller)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: JournalScreen(
            onOpenCapture: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('390×844 饮食首页不显示横滑复用条，点「复用历史」进独立二级页整餐复用并返回日记', (tester) async {
    final api = CopyApi();
    final controller = _MealsController(api);
    await _openJournal(tester, controller);
    expect(find.text('今日饮食'), findsOneWidget);
    expect(find.text('复用昨天午餐'), findsNothing);
    await tester.tap(find.text('复用历史'));
    await tester.pumpAndSettle();
    // 独立二级页不应包含拍记容器的「相机」「输入」或「返回输入台」
    expect(find.text('相机'), findsNothing);
    expect(find.text('输入'), findsNothing);
    expect(find.text('返回输入台'), findsNothing);
    expect(find.text('复用到今日'), findsOneWidget);
    await tester.tap(find.byTooltip('午餐'));
    await tester.pumpAndSettle();
    expect(find.text('历史米饭 125.5g'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, '复用'));
    await tester.tap(find.widgetWithText(FilledButton, '复用'));
    await tester.pumpAndSettle();
    expect(api.posts.single['mealType'], 'lunch');
    expect(
      find.byKey(const ValueKey('journal-date-picker-trigger')),
      findsOneWidget,
    );
    expect(find.text('历史米饭'), findsOneWidget);
    expect(controller.current.summary!.allEntries.single.foodId, isNull);
    expect(controller.current.summary!.byMeal.expand((g) => g.photos), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('历史面板分餐次筛选，超时保留横幅，原号重试后返回日记', (tester) async {
    final api = CopyApi()..dropNextResponse = true;
    final controller = _MealsController(api);
    await _openJournal(tester, controller);
    await tester.tap(find.text('复用历史'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('午餐'));
    await tester.pumpAndSettle();
    expect(find.text('昨天 · 午餐'), findsOneWidget);
    expect(find.text('今天 · 午餐'), findsNothing);
    await tester.tap(find.text('全部餐次'));
    await tester.pumpAndSettle();
    expect(find.text('今天 · 午餐'), findsNothing);
    await tester.tap(find.byTooltip('晚餐'));
    await tester.pumpAndSettle();
    expect(find.text('今天 · 午餐'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '复用').first);
    await tester.pumpAndSettle();
    expect(find.text('用原编号重试'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '复用').first)
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('刷新核对'));
    await tester.pumpAndSettle();
    expect(api.posts, hasLength(1));
    expect(find.text('确认已入账，关闭提醒'), findsOneWidget);
    await tester.tap(find.text('用原编号重试'));
    await tester.pumpAndSettle();
    expect(api.posts.last, api.posts.first);
    expect(
      find.byKey(const ValueKey('journal-date-picker-trigger')),
      findsOneWidget,
    );
    expect(
      controller.current.summary!.allEntries.single.mealType,
      MealType.dinner,
    );
    expect(tester.takeException(), isNull);
  });
}
