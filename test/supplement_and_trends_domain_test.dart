import 'package:bodytrace_flutter/core/domain/supplement_helper.dart';
import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/models/trend_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('模板、精度、模式归一和 PATCH 显式清空', () {
    expect(supplementTemplates.length, 8);
    final regular = supplementTemplates[3], needed = supplementTemplates.last;
    expect(regular.toJson()['schedule'], [
      {'slot': 'bedtime', 'quantity': 2.0},
    ]);
    expect(needed.changesFrom(regular), containsPair('weekdays', null));
    expect(needed.changesFrom(regular), containsPair('schedule', []));
    expect(needed.changesFrom(needed), isEmpty);
    expect(formatSupplementDose(1.25, '片', '500mg'), '1.25 片 × 500mg');
    expect(formatSupplementDose(2, '粒', '混合规格'), '2 粒 · 混合规格');
    expect(formatWeekdaysLabel([4, 0, 2]), '每周一·三·五');
    for (final n in [0.0, 1.234, 101.0, double.nan]) {
      expect(
        () => SupplementCreatePayload(
          name: '片剂',
          defaultQuantity: n,
          unit: '片',
          mode: SupplementMode.asNeeded,
        ).toJson(),
        throwsFormatException,
      );
    }
  });
  test('矩阵使用服务端今日、区分各时段、未开始与计划外服用', () {
    final regular = SupplementItem.fromJson({
      'id': 'a',
      ...supplementTemplates.first.toJson(),
      'startDate': '2026-11-30',
      'schedule': [
        {'slot': 'breakfast', 'quantity': 1},
        {'slot': 'bedtime', 'quantity': 2},
      ],
      'weekdays': [0, 1, 2],
    });
    final needed = SupplementItem.fromJson({
      'id': 'b',
      ...supplementTemplates.last.toJson(),
    });
    SupplementIntake log(String id, String day, SupplementSlot slot) =>
        SupplementIntake(
          id: '$id$day$slot',
          supplementId: id,
          date: day,
          slot: slot,
          name: '快照',
          quantity: 1,
          unit: '片',
          version: 1,
        );
    final intakes = [
      log('a', '2026-11-30', SupplementSlot.breakfast),
      log('a', '2026-11-30', SupplementSlot.breakfast),
      log('a', '2026-12-01', SupplementSlot.breakfast),
      log('a', '2026-12-01', SupplementSlot.bedtime),
      log('a', '2026-12-03', SupplementSlot.anytime),
      log('b', '2026-12-03', SupplementSlot.anytime),
    ];
    SupplementDashboard dash(List<SupplementItem> items) => SupplementDashboard(
      date: '2026-10-01',
      today: '2026-12-04',
      supplements: items,
      intakes: [],
      windowIntakes: intakes,
      recentDays: [],
    );
    for (final days in [14, 30]) {
      final row = buildHabitMatrix(dash([regular, needed]), days).single;
      expect(row.cells.length, days);
      expect(row.cells.sublist(days - 6), [
        HabitStatus.beforeStart,
        HabitStatus.partial,
        HabitStatus.full,
        HabitStatus.missed,
        HabitStatus.extra,
        HabitStatus.offDay,
      ]);
      expect((row.fullDays, row.plannedDays, row.takenDays), (1, 3, 3));
      expect(buildHabitMatrix(dash([needed]), days).single.takenDays, 1);
    }
  });
  test('零热量与 50 kcal 极低记录参与均值但不算达标，70%–100% 区间与目标虚线严格对齐', () {
    TrendPoint point(int kcal, bool recorded, {int goal = 2000}) =>
        TrendPoint.fromJson({
          'date': '2026-12-01',
          'calories': kcal,
          'protein': kcal / 10,
          'carbs': kcal / 5,
          'fat': kcal / 20,
          'hasMealEntries': recorded,
          'goalCalories': goal,
        });
    final pZero = point(0, true); // 0 kcal 白水：有记录，低于 70% 不算达标
    final pLow = point(50, true); // 50 kcal 美式：有记录，低于 70% 不算达标
    final pMin = point(1400, true); // 恰好 70%：达标
    final pExact = point(2000, true); // 恰好 100%（对齐目标虚线）：达标
    final pSlightlyOver = point(2040, true); // 102%（高于 100% 虚线变红）：超标不算达标
    final pUnrecorded = point(0, false); // 未记日：不计入分母，也不算达标

    expect(pZero.isUnderGoalBand, isTrue);
    expect(pZero.isWithinGoalRange, isFalse);
    expect(pLow.isUnderGoalBand, isTrue);
    expect(pLow.isWithinGoalRange, isFalse);
    expect(pMin.isWithinGoalRange, isTrue);
    expect(pExact.isWithinGoalRange, isTrue);
    expect(pExact.isOverGoal, isFalse);
    expect(pSlightlyOver.isOverGoal, isTrue);
    expect(pSlightlyOver.isWithinGoalRange, isFalse);
    expect(pUnrecorded.isWithinGoalRange, isFalse);

    final stats = DietTrendsSummary([
      pZero,
      pLow,
      pMin,
      pExact,
      pSlightlyOver,
      pUnrecorded,
    ]);
    expect(stats.recordedDays, 5);
    expect(stats.withinGoalDays, 2);
    expect(stats.averages!.calories, (0 + 50 + 1400 + 2000 + 2040) / 5);
    expect(DietTrendsSummary([pUnrecorded]).averages, isNull);
  });
}
