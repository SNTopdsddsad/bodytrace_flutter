import 'package:flutter/material.dart';
import '../../core/domain/supplement_helper.dart';
import '../../core/models/supplement_models.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';

class SupplementHabitMatrix extends StatefulWidget {
  const SupplementHabitMatrix({super.key, required this.dashboard});
  final SupplementDashboard dashboard;
  @override
  State<SupplementHabitMatrix> createState() => _MatrixState();
}

class _MatrixState extends State<SupplementHabitMatrix> {
  int days = 14;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens,
        rows = buildHabitMatrix(widget.dashboard, days),
        dates = windowDates(widget.dashboard.today, days);
    final full = rows.fold<int>(0, (v, r) => v + r.fullDays),
        planned = rows.fold<int>(0, (v, r) => v + r.plannedDays);
    final colors = {
      HabitStatus.full: t.honey,
      HabitStatus.partial: t.honey.withValues(alpha: .42),
      HabitStatus.missed: t.pillMuted,
      HabitStatus.extra: t.sage,
      HabitStatus.offDay: t.pill,
      HabitStatus.beforeStart: t.pill,
    };
    const labels = {
      HabitStatus.full: '全部完成',
      HabitStatus.partial: '部分完成',
      HabitStatus.missed: '未记录',
      HabitStatus.extra: '计划外服用',
      HabitStatus.offDay: '休息日',
      HabitStatus.beforeStart: '开始前',
    };
    return AiryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: SegmentedPill<int>(
              items: const [(14, '14 天'), (30, '30 天')],
              selected: days,
              onChanged: (v) => setState(() => days = v),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '近 $days 天服用规律点阵',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${dates.first} 至 ${dates.last}'),
          Text('完成 $full / $planned 个补剂计划日'),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('这段时间还没有可展示的服用计划或记录。'),
            ),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row.item.name} · ${row.item.mode == SupplementMode.asNeeded ? "服用 ${row.takenDays} 天" : "${row.fullDays} / ${row.plannedDays} 天"}',
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < days; i++)
                        Tooltip(
                          message: '${dates[i]} · ${labels[row.cells[i]]}',
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors[row.cells[i]],
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox.square(dimension: 13),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          const Text('金色为全部完成，浅金为部分完成，绿色为计划外服用。'),
        ],
      ),
    );
  }
}
