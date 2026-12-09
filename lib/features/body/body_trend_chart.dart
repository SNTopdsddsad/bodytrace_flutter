import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_config.dart';
import '../../core/models/measurement_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';

enum BpChartFilter {
  all('全部'),
  morning('晨间'),
  evening('夜间');

  const BpChartFilter(this.label);
  final String label;
}

/// Interactive gap-aware measurement trend chart matching Sticker Journal v2:
/// - Strictly breaks line segments across missing dates (never zero-fills).
/// - Renders subtle Y-axis bounds and weight target reference dashed line.
/// - Supports tap & horizontal scrub inspection with haptic feedback.
/// - Preserves same-day morning & evening BP readings in `all` mode.
class BodyTrendChart extends StatelessWidget {
  const BodyTrendChart({
    super.key,
    required this.today,
    required this.range,
    required this.kind,
    required this.entries,
    required this.accentColor,
    required this.accentSoftColor,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onRangeChanged,
    required this.onCreateFirst,
    this.targetWeightKg,
    this.rangeBusy = false,
    this.bpFilter = BpChartFilter.all,
    this.onBpFilterChanged,
  });

  final String today;
  final String range;
  final MeasurementKind kind;
  final List<MeasurementEntry> entries;
  final Color accentColor;
  final Color accentSoftColor;
  final String? selectedDate;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<String> onRangeChanged;
  final VoidCallback onCreateFirst;
  final double? targetWeightKg;
  final bool rangeBusy;
  final BpChartFilter bpFilter;
  final ValueChanged<BpChartFilter>? onBpFilterChanged;

  static const double _chartHeight = 132;
  static const double _padLeft = 36;
  static const double _padRight = 10;
  static const double _padTop = 14;
  static const double _padBottom = 22;

  int _resolveWindowDays(List<MeasurementEntry> filtered) {
    if (range == 'all') {
      if (filtered.isEmpty) return 30;
      var earliest = filtered.first.date;
      for (final e in filtered) {
        if (e.date.compareTo(earliest) < 0) earliest = e.date;
      }
      final span =
          BizDate.parse(today).difference(BizDate.parse(earliest)).inDays + 1;
      return span.clamp(7, 3650);
    }
    return switch (range) {
      '7' => 7,
      '90' => 90,
      _ => 30,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final filtered =
        kind == MeasurementKind.bloodPressure && bpFilter != BpChartFilter.all
        ? entries
              .where(
                (e) => bpFilter == BpChartFilter.morning
                    ? e.period == BpPeriod.morning
                    : e.period == BpPeriod.evening,
              )
              .toList()
        : entries;

    final days = _resolveWindowDays(filtered);
    final dates = [
      for (var i = -(days - 1); i <= 0; i++) BizDate.shift(today, i),
    ];

    final byDate = <String, MeasurementEntry>{};
    final bpMorningByDate = <String, MeasurementEntry>{};
    final bpEveningByDate = <String, MeasurementEntry>{};
    for (final entry in filtered) {
      byDate.putIfAbsent(entry.date, () => entry);
      if (kind == MeasurementKind.bloodPressure) {
        if (entry.period == BpPeriod.morning) {
          bpMorningByDate.putIfAbsent(entry.date, () => entry);
        } else if (entry.period == BpPeriod.evening) {
          bpEveningByDate.putIfAbsent(entry.date, () => entry);
        }
      }
    }

    final activeDates = [
      for (final d in dates)
        if (byDate.containsKey(d)) d,
    ];
    final effectiveSelected =
        (selectedDate != null && byDate.containsKey(selectedDate))
        ? selectedDate
        : (activeDates.isNotEmpty ? activeDates.last : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '${kind.label}走势',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
            if (rangeBusy) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: tokens.inkMuted,
                ),
              ),
            ],
            const Spacer(),
            _RangeCapsule(
              selected: range,
              onChanged: onRangeChanged,
            ),
          ],
        ),
        if (kind == MeasurementKind.bloodPressure &&
            onBpFilterChanged != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              _LegendItem(color: tokens.blue, label: '收缩压'),
              const SizedBox(width: 12),
              _LegendItem(
                color: tokens.blue.withValues(alpha: 0.45),
                label: '舒张压',
              ),
              const Spacer(),
              _BpFilterCapsule(
                selected: bpFilter,
                onChanged: onBpFilterChanged!,
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (activeDates.isEmpty)
          _EmptyChartState(
            kind: kind,
            range: range,
            days: days,
            accentColor: accentColor,
            accentSoftColor: accentSoftColor,
            onCreateFirst: onCreateFirst,
          )
        else ...[
          _SelectedDayReadout(
            date: effectiveSelected!,
            kind: kind,
            bpFilter: bpFilter,
            entry: byDate[effectiveSelected]!,
            morningEntry: bpMorningByDate[effectiveSelected],
            eveningEntry: bpEveningByDate[effectiveSelected],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final plotWidth = math.max(1.0, width - _padLeft - _padRight);

              void pickAt(double dx) {
                if (activeDates.isEmpty) return;
                final rel = ((dx - _padLeft) / plotWidth).clamp(0.0, 1.0);
                final rawIdx = (rel * (dates.length - 1)).round();
                // Snap to nearest active date so scrubbing feels effortless.
                String? nearest;
                var bestDist = 1 << 20;
                for (var i = 0; i < dates.length; i++) {
                  if (!byDate.containsKey(dates[i])) continue;
                  final dist = (i - rawIdx).abs();
                  if (dist < bestDist) {
                    bestDist = dist;
                    nearest = dates[i];
                  }
                }
                if (nearest != null && nearest != effectiveSelected) {
                  HapticFeedback.selectionClick();
                  onSelectDate(nearest);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pickAt(d.localPosition.dx),
                onHorizontalDragStart: (d) => pickAt(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => pickAt(d.localPosition.dx),
                child: SizedBox(
                  height: _chartHeight,
                  width: width,
                  child: CustomPaint(
                    painter: _GapAwareBodyChartPainter(
                      dates: dates,
                      kind: kind,
                      byDate: byDate,
                      bpMorningByDate: bpMorningByDate,
                      bpEveningByDate: bpEveningByDate,
                      showDualBpPairs:
                          kind == MeasurementKind.bloodPressure &&
                          bpFilter == BpChartFilter.all,
                      selectedDate: effectiveSelected,
                      targetWeightKg: kind == MeasurementKind.weight
                          ? targetWeightKg
                          : null,
                      lineColor: accentColor,
                      lineSoftColor: accentSoftColor,
                      secondaryLineColor: tokens.blue.withValues(alpha: 0.45),
                      gridColor: tokens.hairline,
                      labelColor: tokens.inkMuted,
                      charcoalColor: tokens.charcoal,
                      cardColor: tokens.card,
                      padLeft: _padLeft,
                      padRight: _padRight,
                      padTop: _padTop,
                      padBottom: _padBottom,
                    ),
                  ),
                ),
              );
            },
          ),
          if (activeDates.length == 1) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '已记录首日基准，再记 1 天即可连成走势曲线',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '缺日自动断开',
                    style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _RangeCapsule extends StatelessWidget {
  const _RangeCapsule({required this.selected, required this.onChanged});

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    const options = [
      ('7', '7天'),
      ('30', '30天'),
      ('90', '90天'),
      ('all', '全部'),
    ];

    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: tokens.pill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, label) in options)
            _MiniPillOption(
              label: label,
              active: selected == value,
              darkActive: true,
              onTap: () {
                if (value != selected) {
                  HapticFeedback.selectionClick();
                  onChanged(value);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _BpFilterCapsule extends StatelessWidget {
  const _BpFilterCapsule({required this.selected, required this.onChanged});

  final BpChartFilter selected;
  final ValueChanged<BpChartFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.pill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in BpChartFilter.values)
            _MiniPillOption(
              label: option.label,
              active: selected == option,
              darkActive: false,
              onTap: () {
                if (option != selected) {
                  HapticFeedback.selectionClick();
                  onChanged(option);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _MiniPillOption extends StatelessWidget {
  const _MiniPillOption({
    required this.label,
    required this.active,
    required this.darkActive,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool darkActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final activeBg = darkActive ? tokens.charcoal : tokens.card;
    final activeFg = darkActive ? tokens.inkOnDark : tokens.inkPrimary;
    return Semantics(
      button: true,
      selected: active,
      excludeSemantics: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4),
          decoration: BoxDecoration(
            color: active ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            boxShadow: active && !darkActive
                ? BodyTraceTokens.activePillShadow
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? activeFg : tokens.inkSecondary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 2.5,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(fontSize: 11, color: tokens.inkSecondary)),
      ],
    );
  }
}

class _EmptyChartState extends StatelessWidget {
  const _EmptyChartState({
    required this.kind,
    required this.range,
    required this.days,
    required this.accentColor,
    required this.accentSoftColor,
    required this.onCreateFirst,
  });

  final MeasurementKind kind;
  final String range;
  final int days;
  final Color accentColor;
  final Color accentSoftColor;
  final VoidCallback onCreateFirst;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final emptyCopy = range == 'all'
        ? '还没有${kind.label}记录'
        : '近 $days 天还没有${kind.label}记录';
    return SizedBox(
      height: 128,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              emptyCopy,
              style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
            ),
            const SizedBox(height: 10),
            Material(
              color: accentSoftColor,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onCreateFirst,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Text(
                    '记下第一笔',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: accentColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedDayReadout extends StatelessWidget {
  const _SelectedDayReadout({
    required this.date,
    required this.kind,
    required this.bpFilter,
    required this.entry,
    this.morningEntry,
    this.eveningEntry,
  });

  final String date;
  final MeasurementKind kind;
  final BpChartFilter bpFilter;
  final MeasurementEntry entry;
  final MeasurementEntry? morningEntry;
  final MeasurementEntry? eveningEntry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final String summary;
    if (kind == MeasurementKind.bloodPressure &&
        bpFilter == BpChartFilter.all &&
        morningEntry != null &&
        eveningEntry != null) {
      summary =
          '晨 ${morningEntry!.displayPrimaryValue} · 夜 ${eveningEntry!.displayPrimaryValue} mmHg';
    } else {
      final parts = <String>[
        '${entry.displayPrimaryValue} ${kind.unit}',
        if (entry.period != null) entry.period!.label,
        if (entry.note != null && entry.note!.isNotEmpty) entry.note!,
      ];
      summary = parts.join(' · ');
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(
            BizDate.displayMonthDay(date),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tokens.inkSecondary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              summary,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GapAwareBodyChartPainter extends CustomPainter {
  const _GapAwareBodyChartPainter({
    required this.dates,
    required this.kind,
    required this.byDate,
    required this.bpMorningByDate,
    required this.bpEveningByDate,
    required this.showDualBpPairs,
    required this.selectedDate,
    required this.targetWeightKg,
    required this.lineColor,
    required this.lineSoftColor,
    required this.secondaryLineColor,
    required this.gridColor,
    required this.labelColor,
    required this.charcoalColor,
    required this.cardColor,
    required this.padLeft,
    required this.padRight,
    required this.padTop,
    required this.padBottom,
  });

  final List<String> dates;
  final MeasurementKind kind;
  final Map<String, MeasurementEntry> byDate;
  final Map<String, MeasurementEntry> bpMorningByDate;
  final Map<String, MeasurementEntry> bpEveningByDate;
  final bool showDualBpPairs;
  final String? selectedDate;
  final double? targetWeightKg;
  final Color lineColor;
  final Color lineSoftColor;
  final Color secondaryLineColor;
  final Color gridColor;
  final Color labelColor;
  final Color charcoalColor;
  final Color cardColor;
  final double padLeft;
  final double padRight;
  final double padTop;
  final double padBottom;

  @override
  void paint(Canvas canvas, Size size) {
    final plotWidth = math.max(1.0, size.width - padLeft - padRight);
    final plotHeight = math.max(1.0, size.height - padTop - padBottom);

    final primaryValues = <double?>[
      for (final d in dates)
        kind == MeasurementKind.bloodPressure
            ? byDate[d]?.systolic?.toDouble()
            : byDate[d]?.numericValue,
    ];
    final secondaryValues = <double?>[
      for (final d in dates)
        kind == MeasurementKind.bloodPressure
            ? byDate[d]?.diastolic?.toDouble()
            : null,
    ];

    final allNums = <double>[
      ...primaryValues.whereType<double>(),
      ...secondaryValues.whereType<double>(),
    ];
    if (showDualBpPairs) {
      for (final d in dates) {
        final m = bpMorningByDate[d];
        final e = bpEveningByDate[d];
        if (m?.systolic != null) allNums.add(m!.systolic!.toDouble());
        if (m?.diastolic != null) allNums.add(m!.diastolic!.toDouble());
        if (e?.systolic != null) allNums.add(e!.systolic!.toDouble());
        if (e?.diastolic != null) allNums.add(e!.diastolic!.toDouble());
      }
    }
    if (allNums.isEmpty) return;

    final rawMin = allNums.reduce(math.min);
    final rawMax = allNums.reduce(math.max);
    final targetInScale =
        targetWeightKg != null &&
        (rawMin - targetWeightKg!).abs() <= 6 &&
        (rawMax - targetWeightKg!).abs() <= 10;

    final effMin = targetInScale ? math.min(rawMin, targetWeightKg!) : rawMin;
    final effMax = targetInScale ? math.max(rawMax, targetWeightKg!) : rawMax;
    final minPad = kind == MeasurementKind.bloodPressure ? 10.0 : 0.7;
    final pad = math.max((effMax - effMin) * 0.25, minPad);
    final minVal = effMin - pad;
    final maxVal = effMax + pad;

    double xAt(int idx) => dates.length <= 1
        ? padLeft + plotWidth / 2
        : padLeft + (idx / (dates.length - 1)) * plotWidth;

    double yAt(double value) {
      final norm = ((value - minVal) / math.max(0.0001, maxVal - minVal)).clamp(
        0.0,
        1.0,
      );
      return padTop + plotHeight * (1 - norm);
    }

    // Subtle hairline grid + Y-axis labels
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final midVal = (minVal + maxVal) / 2;
    String formatY(double v) => kind == MeasurementKind.bloodPressure
        ? v.round().toString()
        : v.toStringAsFixed(1);

    for (final (ratio, val) in [(0.0, maxVal), (0.5, midVal), (1.0, minVal)]) {
      final y = padTop + plotHeight * ratio;
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(size.width - padRight, y),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: formatY(val),
          style: TextStyle(
            fontSize: 10,
            color: labelColor,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(math.max(0, padLeft - tp.width - 6), y - tp.height / 2));
    }

    // Target weight dashed reference guide (in-scale or pinned subtle indicator)
    if (targetWeightKg != null) {
      final target = targetWeightKg!;
      final y = targetInScale
          ? yAt(target)
          : (target < rawMin ? padTop + plotHeight - 3 : padTop + 3);
      _drawDashedLine(
        canvas,
        Offset(padLeft, y),
        Offset(size.width - padRight, y),
        Paint()
          ..color = lineColor.withValues(alpha: targetInScale ? 0.48 : 0.34)
          ..strokeWidth = 1.15,
      );
      final tagText = targetInScale
          ? '目标 ${target.toStringAsFixed(1)}'
          : '${target < rawMin ? '↓' : '↑'} 目标 ${target.toStringAsFixed(1)}';
      final tp = TextPainter(
        text: TextSpan(
          text: tagText,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: lineColor,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          padLeft + 3,
          math.max(0, y - tp.height - 5),
          tp.width + 10,
          tp.height + 3,
        ),
        const Radius.circular(999),
      );
      canvas.drawRRect(pillRect, Paint()..color = lineSoftColor);
      tp.paint(canvas, Offset(pillRect.left + 5, pillRect.top + 1.5));
    }

    // Selected-day vertical dashed cursor
    final selIndex = selectedDate == null ? -1 : dates.indexOf(selectedDate!);
    if (selIndex >= 0) {
      final sx = xAt(selIndex);
      _drawDashedLine(
        canvas,
        Offset(sx, padTop),
        Offset(sx, padTop + plotHeight),
        Paint()
          ..color = charcoalColor.withValues(alpha: 0.14)
          ..strokeWidth = 1,
        dash: 3,
        gap: 3,
      );
    }

    void drawSeries(List<double?> series, Color color, double strokeWidth, bool primary) {
      final stroke = Paint()
        ..color = color
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      Path? segment;
      var segCount = 0;
      for (var i = 0; i < series.length; i++) {
        final v = series[i];
        if (v == null) {
          if (segment != null && segCount >= 2) {
            canvas.drawPath(segment, stroke);
          }
          segment = null;
          segCount = 0;
          continue;
        }
        final pt = Offset(xAt(i), yAt(v));
        if (segment == null) {
          segment = Path()..moveTo(pt.dx, pt.dy);
          segCount = 1;
        } else {
          segment.lineTo(pt.dx, pt.dy);
          segCount++;
        }
      }
      if (segment != null && segCount >= 2) {
        canvas.drawPath(segment, stroke);
      }

      final haloPaint = Paint()..color = cardColor;
      final denseMode = dates.length > 90;
      for (var i = 0; i < series.length; i++) {
        final v = series[i];
        if (v == null) continue;
        final pt = Offset(xAt(i), yAt(v));
        final isSelected = i == selIndex;
        final prevNull = i == 0 || series[i - 1] == null;
        final nextNull = i == series.length - 1 || series[i + 1] == null;
        final isEndpointOrIsolated = prevNull || nextNull;
        if (isSelected && primary) {
          canvas.drawCircle(
            pt,
            7.5,
            Paint()..color = color.withValues(alpha: 0.18),
          );
        }
        if (denseMode && !isSelected && !isEndpointOrIsolated) {
          canvas.drawCircle(pt, 2.0, Paint()..color = color);
          continue;
        }
        canvas.drawCircle(pt, isSelected ? 5.2 : 4.3, haloPaint);
        canvas.drawCircle(
          pt,
          isSelected ? 3.5 : 2.9,
          Paint()..color = isSelected && primary ? charcoalColor : color,
        );
      }
    }

    if (kind == MeasurementKind.bloodPressure) {
      drawSeries(secondaryValues, secondaryLineColor, 2.0, false);
    }
    drawSeries(primaryValues, lineColor, 2.4, true);

    // In BP 'all' mode, paint secondary same-day period dots on top with a subtle
    // horizontal offset so morning & evening readings never occlude each other.
    if (showDualBpPairs) {
      for (var i = 0; i < dates.length; i++) {
        final d = dates[i];
        final m = bpMorningByDate[d];
        final e = bpEveningByDate[d];
        if (m == null || e == null) continue;
        final other = identical(byDate[d], m) ? e : m;
        final baseX = xAt(i);
        final offsetX = (baseX - 4.0 >= padLeft) ? baseX - 4.0 : baseX + 4.0;
        if (other.systolic != null && other.diastolic != null) {
          final pSys = Offset(offsetX, yAt(other.systolic!.toDouble()));
          final pDia = Offset(offsetX, yAt(other.diastolic!.toDouble()));
          canvas.drawLine(
            pSys,
            pDia,
            Paint()
              ..color = lineColor.withValues(alpha: 0.28)
              ..strokeWidth = 1.8,
          );
          canvas.drawCircle(pSys, 3.4, Paint()..color = cardColor);
          canvas.drawCircle(
            pSys,
            3.4,
            Paint()
              ..color = lineColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.7,
          );
          canvas.drawCircle(pDia, 2.9, Paint()..color = cardColor);
          canvas.drawCircle(
            pDia,
            2.9,
            Paint()
              ..color = secondaryLineColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6,
          );
        }
      }
    }

    // Date ticks (start, mid, today)
    final crossesYear =
        BizDate.parse(dates.first).year != BizDate.parse(dates.last).year;
    final tickIndices = [0, dates.length ~/ 2, dates.length - 1];
    for (var t = 0; t < tickIndices.length; t++) {
      final idx = tickIndices[t];
      final dt = BizDate.parse(dates[idx]);
      final tickText = crossesYear
          ? '${dt.year % 100}/${dt.month}/${dt.day}'
          : '${dt.month}/${dt.day}';
      final tp = TextPainter(
        text: TextSpan(
          text: tickText,
          style: TextStyle(
            fontSize: 10,
            color: labelColor,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double x;
      if (t == 0) {
        x = padLeft;
      } else if (t == tickIndices.length - 1) {
        x = size.width - padRight - tp.width;
      } else {
        x = (xAt(idx) - tp.width / 2).clamp(
          padLeft,
          size.width - padRight - tp.width,
        );
      }
      tp.paint(canvas, Offset(x, size.height - 14));
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    double dash = 4,
    double gap = 3,
  }) {
    final total = (end - start).distance;
    if (total <= 0) return;
    final dir = (end - start) / total;
    var dist = 0.0;
    while (dist < total) {
      final next = math.min(dist + dash, total);
      canvas.drawLine(start + dir * dist, start + dir * next, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_GapAwareBodyChartPainter oldDelegate) =>
      oldDelegate.dates != dates ||
      oldDelegate.kind != kind ||
      oldDelegate.byDate != byDate ||
      oldDelegate.bpMorningByDate != bpMorningByDate ||
      oldDelegate.bpEveningByDate != bpEveningByDate ||
      oldDelegate.selectedDate != selectedDate ||
      oldDelegate.targetWeightKg != targetWeightKg ||
      oldDelegate.showDualBpPairs != showDualBpPairs ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.labelColor != labelColor;
}
