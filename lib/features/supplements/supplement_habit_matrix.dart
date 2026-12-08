import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/supplement_helper.dart';
import '../../core/models/supplement_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';

class SupplementHabitMatrix extends StatefulWidget {
  const SupplementHabitMatrix({
    super.key,
    required this.dashboard,
    this.onSelectDate,
  });

  final SupplementDashboard dashboard;
  final ValueChanged<String>? onSelectDate;

  @override
  State<SupplementHabitMatrix> createState() => _MatrixState();
}

class _MatrixState extends State<SupplementHabitMatrix> {
  int _days = 14;
  ({String suppId, String suppName, String date, String status})? _selected;

  @override
  void didUpdateWidget(covariant SupplementHabitMatrix oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = _selected;
    if (selected == null) return;
    final todayChanged = oldWidget.dashboard.today != widget.dashboard.today;
    final stillExists = widget.dashboard.supplements.any(
      (s) => s.id == selected.suppId,
    );
    if (todayChanged || !stillExists) {
      _selected = null;
    }
  }

  static const _statusLabels = {
    HabitStatus.full: '全部完成',
    HabitStatus.partial: '部分完成',
    HabitStatus.missed: '未记录',
    HabitStatus.extra: '计划外服用',
    HabitStatus.offDay: '休息日',
    HabitStatus.beforeStart: '计划开始前',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final rows = buildHabitMatrix(widget.dashboard, _days);
    final dates = windowDates(widget.dashboard.today, _days);
    final full = rows.fold<int>(0, (v, r) => v + r.fullDays);
    final planned = rows.fold<int>(0, (v, r) => v + r.plannedDays);

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '近 $_days 天服用规律点阵',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${dates.first} 至 ${dates.last}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SegmentedPill<int>(
                style: SegmentedPillStyle.onCard,
                compact: true,
                items: const [(14, '14 天'), (30, '30 天')],
                selected: _days,
                onChanged: (v) => setState(() {
                  _days = v;
                  _selected = null;
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Interactive summary / inspected dot banner.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(14),
            ),
            child: _selected != null
                ? Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_selected!.date} · ${_selected!.suppName} · ${_selected!.status}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                      if (widget.onSelectDate != null &&
                          !BizDate.isFuture(
                            _selected!.date,
                            referenceToday: widget.dashboard.today,
                          )) ...[
                        const SizedBox(width: 8),
                        BodyTraceSoftChip(
                          key: const ValueKey('habit-matrix-jump-date'),
                          label: _selected!.date == widget.dashboard.today
                              ? '去打卡 ›'
                              : '去补记 ›',
                          backgroundColor: tokens.charcoal,
                          foregroundColor: tokens.inkOnDark,
                          fontSize: 11.5,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4.5,
                          ),
                          onTap: () => widget.onSelectDate!(_selected!.date),
                        ),
                      ],
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => setState(() => _selected = null),
                        behavior: HitTestBehavior.opaque,
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.inkSecondary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                            children: [
                              const TextSpan(text: '完成 '),
                              TextSpan(
                                text: '$full / $planned',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              const TextSpan(text: ' 个补剂计划日'),
                            ],
                          ),
                        ),
                      ),
                      Text(
                        '轻点圆点查日期',
                        style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                      ),
                    ],
                  ),
          ),

          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  '这段时间还没有可展示的服用计划或记录。',
                  style: TextStyle(fontSize: 13, color: tokens.inkMuted),
                ),
              ),
            )
          else ...[
            const SizedBox(height: 12),
            for (var rIdx = 0; rIdx < rows.length; rIdx++) ...[
              _HabitRowBlock(
                row: rows[rIdx],
                days: _days,
                dates: dates,
                selected: _selected,
                onPick: (date, status) {
                  HapticFeedback.selectionClick();
                  final label = _statusLabels[status] ?? '';
                  final id = rows[rIdx].item.id;
                  setState(() {
                    if (_selected?.suppId == id && _selected?.date == date) {
                      _selected = null;
                    } else {
                      _selected = (
                        suppId: id,
                        suppName: rows[rIdx].item.name,
                        date: date,
                        status: label,
                      );
                    }
                  });
                },
              ),
              if (rIdx < rows.length - 1) const SizedBox(height: 10),
            ],
          ],

          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendDot(color: tokens.honey, label: '全部完成'),
              _LegendDot(
                color: tokens.honey.withValues(alpha: 0.45),
                label: '部分完成',
              ),
              _LegendDot(color: tokens.habitMissed, label: '未记录'),
              _LegendDot(color: tokens.sage, label: '计划外'),
              _LegendDot(
                color: tokens.inkMuted.withValues(alpha: 0.4),
                label: '未开始/休息',
                pinhole: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HabitRowBlock extends StatelessWidget {
  const _HabitRowBlock({
    required this.row,
    required this.days,
    required this.dates,
    required this.selected,
    required this.onPick,
  });

  final HabitRow row;
  final int days;
  final List<String> dates;
  final ({String suppId, String suppName, String date, String status})?
  selected;
  final void Function(String date, HabitStatus status) onPick;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isAsNeeded = row.item.mode == SupplementMode.asNeeded;
    final rate = row.plannedDays > 0
        ? (row.fullDays * 100 / row.plannedDays).round()
        : 0;
    final statText = isAsNeeded
        ? '服用 ${row.takenDays} 天'
        : '${row.fullDays} / ${row.plannedDays} 天 ($rate%)';

    // 14 days => 1 clean row of 14; 30 days => 2 crisp rows of 15.
    final perRow = days == 14 ? 14 : 15;
    final rowCount = (days / perRow).ceil();

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                statText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkSecondary,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          for (var line = 0; line < rowCount; line++) ...[
            if (line > 0) const SizedBox(height: 6),
            Row(
              children: [
                for (var col = 0; col < perRow; col++)
                  Expanded(
                    child: _buildCell(
                      context,
                      index: line * perRow + col,
                      isToday: line * perRow + col == days - 1,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCell(
    BuildContext context, {
    required int index,
    required bool isToday,
  }) {
    if (index >= days) return const SizedBox.shrink();
    final tokens = context.tokens;
    final status = row.cells[index];
    final date = dates[index];
    final isInactive =
        status == HabitStatus.beforeStart || status == HabitStatus.offDay;
    final color = switch (status) {
      HabitStatus.full => tokens.honey,
      HabitStatus.partial => tokens.honey.withValues(alpha: 0.45),
      HabitStatus.missed => tokens.habitMissed,
      HabitStatus.extra => tokens.sage,
      HabitStatus.offDay ||
      HabitStatus.beforeStart => tokens.inkMuted.withValues(alpha: 0.36),
    };
    final isSelected =
        selected?.suppId == row.item.id && selected?.date == date;
    final dotSize = isInactive ? 4.5 : (days == 14 ? 11.5 : 10.5);

    return GestureDetector(
      key: ValueKey('habit-dot-${row.item.id}-$date'),
      onTap: () => onPick(date, status),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: 18,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: isSelected ? dotSize + 4 : (isToday ? dotSize + 3 : dotSize),
            height: isSelected
                ? dotSize + 4
                : (isToday ? dotSize + 3 : dotSize),
            padding: EdgeInsets.all(isSelected ? 1.5 : (isToday ? 1.2 : 0)),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: isSelected
                  ? Border.all(color: tokens.charcoal, width: 1.4)
                  : isToday
                  ? Border.all(
                      color: tokens.charcoal.withValues(alpha: 0.38),
                      width: 1.1,
                    )
                  : null,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    this.pinhole = false,
  });

  final Color color;
  final String label;
  final bool pinhole;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 10,
          height: 10,
          child: Center(
            child: Container(
              width: pinhole ? 4.5 : 9,
              height: pinhole ? 4.5 : 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(fontSize: 11, color: tokens.inkMuted)),
      ],
    );
  }
}
