import '../config/app_config.dart';
import '../models/supplement_models.dart';

const supplementUnits = ['粒', '片', '勺', '袋', '滴', 'ml', 'g'];
const weekdayLabels = ['一', '二', '三', '四', '五', '六', '日'];
String formatWeekdaysLabel(List<int>? days) =>
    days == null || days.isEmpty || days.length == 7
    ? '每天'
    : '每周${(days.toSet().toList()..sort()).map((i) => weekdayLabels[i]).join('·')}';
String formatQuantity(double q) =>
    q.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
String formatSupplementDose(double q, String unit, String? spec) {
  final base = '${formatQuantity(q)} $unit', detail = spec?.trim() ?? '';
  if (detail.isEmpty) return base;
  return RegExp(r'^\d+(?:\.\d+)?\s*[a-zA-Zµμ%]+$').hasMatch(detail)
      ? '$base × $detail'
      : '$base · $detail';
}

SupplementCreatePayload _template(
  String name,
  double qty,
  String unit,
  SupplementSlot slot, {
  String? spec,
  String? note,
}) => SupplementCreatePayload(
  name: name,
  defaultQuantity: qty,
  unit: unit,
  spec: spec,
  note: note,
  mode: SupplementMode.scheduled,
  schedule: [SupplementScheduleItem(slot: slot, quantity: qty)],
);
final supplementTemplates = [
  _template('复合维生素', 1, '片', SupplementSlot.breakfast),
  _template(
    '维生素 D3 + K2',
    1,
    '粒',
    SupplementSlot.breakfast,
    spec: 'D3 2000IU + K2 100mcg',
    note: '随含油脂餐吸收更好',
  ),
  _template(
    '深海鱼油',
    2,
    '粒',
    SupplementSlot.breakfast,
    spec: '1000mg',
    note: '随餐服用',
  ),
  _template('甘氨酸镁', 2, '粒', SupplementSlot.bedtime, spec: '200mg'),
  _template('一水肌酸', 1, '勺', SupplementSlot.workout, spec: '5g'),
  _template('益生菌', 1, '粒', SupplementSlot.morningEmpty, note: '温凉水送服'),
  _template('维生素 B 族', 1, '片', SupplementSlot.breakfast),
  const SupplementCreatePayload(
    name: '维生素 C',
    defaultQuantity: 1,
    unit: '片',
    spec: '500mg',
    mode: SupplementMode.asNeeded,
  ),
];

enum HabitStatus { full, partial, missed, extra, offDay, beforeStart }

class HabitRow {
  HabitRow(this.item, this.cells, this.takenDays);
  final SupplementItem item;
  final List<HabitStatus> cells;
  final int takenDays;
  int get fullDays => cells.where((s) => s == HabitStatus.full).length;
  int get plannedDays => cells
      .where(
        (s) =>
            s == HabitStatus.full ||
            s == HabitStatus.partial ||
            s == HabitStatus.missed,
      )
      .length;
}

List<String> windowDates(String today, int days) =>
    List.generate(days, (i) => BizDate.shift(today, i + 1 - days));
bool plannedOnDate(SupplementItem s, String date) =>
    (s.startDate == null || s.startDate!.compareTo(date) <= 0) &&
    s.schedule.isNotEmpty &&
    s.isScheduledOnWeekday(BizDate.weekdayMonday0(date));
List<HabitRow> buildHabitMatrix(SupplementDashboard dash, int days) {
  final dates = windowDates(dash.today, days);
  final taken = <(String?, String), Set<SupplementSlot>>{};
  for (final intake in dash.windowIntakes) {
    (taken[(intake.supplementId, intake.date)] ??= {}).add(intake.slot);
  }
  final active = dash.supplements.where((s) => s.isActive);
  final scheduled = active.where((s) => s.mode == SupplementMode.scheduled);
  final targets = scheduled.isNotEmpty
      ? scheduled
      : active.where((s) => dates.any((day) => taken.containsKey((s.id, day))));
  final rows = <HabitRow>[];
  for (final item in targets) {
    var takenDays = 0;
    final cells = <HabitStatus>[];
    for (final date in dates) {
      final slots = taken[(item.id, date)] ?? {};
      if (slots.isNotEmpty) takenDays++;
      if (!plannedOnDate(item, date)) {
        cells.add(
          slots.isNotEmpty
              ? HabitStatus.extra
              : (item.startDate?.compareTo(date) ?? 0) > 0
              ? HabitStatus.beforeStart
              : HabitStatus.offDay,
        );
      } else {
        final count = item.schedule.where((s) => slots.contains(s.slot)).length;
        cells.add(
          count == 0
              ? HabitStatus.missed
              : count == item.schedule.length
              ? HabitStatus.full
              : HabitStatus.partial,
        );
      }
    }
    rows.add(HabitRow(item, cells, takenDays));
  }
  return rows;
}
