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
  test('零热量记录参与均值，未记日不进入分母或达标天数', () {
    TrendPoint point(int kcal, bool recorded) => TrendPoint.fromJson({
      'date': '2026-12-01',
      'calories': kcal,
      'protein': kcal / 10,
      'carbs': kcal / 5,
      'fat': kcal / 20,
      'hasMealEntries': recorded,
      'goalCalories': 100,
    });
    final stats = DietTrendsSummary([
      point(200, true),
      point(0, true),
      point(0, false),
    ]);
    expect(stats.recordedDays, 2);
    expect(stats.withinGoalDays, 1);
    expect(
      [
        stats.averages!.calories,
        stats.averages!.protein,
        stats.averages!.carbs,
        stats.averages!.fat,
      ],
      [100, 10, 20, 5],
    );
    expect(DietTrendsSummary([point(0, false)]).averages, isNull);
  });
}
