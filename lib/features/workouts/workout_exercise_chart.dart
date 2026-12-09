import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';

/// Interactive single-exercise trend chart aligned with `BodyTrendChart`:
/// - Adaptive Y-axis padding with subtle hairline gridlines & left ticks.
/// - Soft sage gradient area fill, dashed selection cursor, golden PR nodes.
/// - Tap & horizontal scrub inspection with haptic selection feedback.
class WorkoutExerciseChart extends StatefulWidget {
  const WorkoutExerciseChart({super.key, required this.history});
  final List<WorkoutLogEntry> history;

  @override
  State<WorkoutExerciseChart> createState() => _ChartState();
}

class _ChartState extends State<WorkoutExerciseChart> {
  static const double _chartHeight = 144;
  static const double _padLeft = 46;
  static const double _padRight = 12;
  static const double _padTop = 14;
  static const double _padBottom = 22;

  bool primaryMetric = true;
  String? selectedId;

  String _formatDate(String date, {required bool includeYear}) => includeYear
      ? '${date.substring(0, 4)}年${BizDate.displayMonthDay(date)}'
      : BizDate.displayMonthDay(date);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final points = widget.history.reversed.toList();
    if (points.isEmpty) {
      return AiryCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
        child: Center(
          child: Text(
            '还没有训练记录，打卡后自动生成走势曲线。',
            style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
          ),
        ),
      );
    }

    final bodyweightOnly = isPureBodyweightHistory(points);
    final chosen =
        points.where((e) => e.id == selectedId).firstOrNull ?? points.last;
    final values = <double>[
      for (final e in points)
        bodyweightOnly
            ? (primaryMetric ? e.totalReps.toDouble() : maxSetReps(e.sets).toDouble())
            : (primaryMetric ? e.totalVolumeKg : e.maxWeightKg),
    ];
    final prFlags = <bool>[];
    if (bodyweightOnly) {
      var bestSoFar = -1.0;
      for (var i = 0; i < values.length; i++) {
        final v = values[i];
        final isPr = i > 0 && v > bestSoFar;
        if (v > bestSoFar) bestSoFar = v;
        prFlags.add(isPr);
      }
    } else {
      for (final e in points) {
        prFlags.add(
          primaryMetric ? e.comparison.isVolumePr : e.comparison.isMaxWeightPr,
        );
      }
    }
    final chosenIndex = points.indexOf(chosen);
    final chosenVal = values[chosenIndex];
    final double? chosenDelta;
    if (bodyweightOnly) {
      chosenDelta = chosenIndex == 0
          ? null
          : values[chosenIndex] - values[chosenIndex - 1];
    } else {
      chosenDelta = primaryMetric
          ? chosen.comparison.volumeDeltaKg
          : chosen.comparison.maxWeightDeltaKg;
    }
    final isChosenPr = prFlags[chosenIndex];
    final crossYear =
        points.first.date.substring(0, 4) != points.last.date.substring(0, 4);

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '走势曲线',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              const Spacer(),
              SegmentedPill<bool>(
                selected: primaryMetric,
                style: SegmentedPillStyle.onCard,
                compact: true,
                items: bodyweightOnly
                    ? const [(true, '总次数'), (false, '单组最高')]
                    : const [(true, '单次总容量'), (false, '最大重量')],
                onChanged: (v) => setState(() => primaryMetric = v),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Selected session readout strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      _formatDate(chosen.date, includeYear: crossYear),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    if (isChosenPr) ...[
                      const SizedBox(width: 6),
                      Text(
                        '✦ 新高',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color.lerp(
                            tokens.honey,
                            tokens.inkPrimary,
                            0.42,
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text(
                      bodyweightOnly
                          ? '${chosenVal.round()} 次'
                          : '${formatKg(chosenVal)} kg',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      (bodyweightOnly
                              ? chosenIndex == 0
                              : chosen.comparison.isFirstRecord)
                          ? '首次基准'
                          : bodyweightOnly
                          ? formatSignedInt((chosenDelta ?? 0).round(), '次')
                          : formatSignedKg(chosenDelta ?? 0),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: (bodyweightOnly
                                ? chosenIndex == 0
                                : chosen.comparison.isFirstRecord)
                            ? tokens.inkMuted
                            : (chosenDelta ?? 0) > 0
                            ? tokens.sage
                            : (chosenDelta ?? 0) < 0
                            ? tokens.peach
                            : tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  formatSetsCompact(chosen.sets),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final plotW = math.max(1.0, width - _padLeft - _padRight);

              void pick(double x) {
                final i = points.length == 1
                    ? 0
                    : ((x - _padLeft) / plotW * (points.length - 1))
                          .round()
                          .clamp(0, points.length - 1);
                if (points[i].id != chosen.id) {
                  HapticFeedback.selectionClick();
                  setState(() => selectedId = points[i].id);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition.dx),
                onHorizontalDragStart: (d) => pick(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                child: SizedBox(
                  width: width,
                  height: _chartHeight,
                  child: CustomPaint(
                    painter: _ChartPainter(
                      values: values,
                      pr: prFlags,
                      selected: chosenIndex,
                      firstDateLabel: _formatDate(
                        points.first.date,
                        includeYear: crossYear,
                      ),
                      lastDateLabel: points.length > 1
                          ? _formatDate(
                              points.last.date,
                              includeYear: crossYear,
                            )
                          : null,
                      isVolume: !bodyweightOnly && primaryMetric,
                      isIntegerMetric: bodyweightOnly,
                      tokens: tokens,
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

          if (points.length == 1) ...[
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
                      '已记录首次基准，再练 1 次即可连成走势曲线',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '金点 = 新高',
                    style: TextStyle(fontSize: 10.5, color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter({
    required this.values,
    required this.pr,
    required this.selected,
    required this.firstDateLabel,
    required this.lastDateLabel,
    required this.isVolume,
    required this.isIntegerMetric,
    required this.tokens,
    required this.padLeft,
    required this.padRight,
    required this.padTop,
    required this.padBottom,
  });

  final List<double> values;
  final List<bool> pr;
  final int selected;
  final String firstDateLabel;
  final String? lastDateLabel;
  final bool isVolume;
  final bool isIntegerMetric;
  final BodyTraceTokens tokens;
  final double padLeft;
  final double padRight;
  final double padTop;
  final double padBottom;

  @override
  void paint(Canvas canvas, Size size) {
    final plotW = math.max(1.0, size.width - padLeft - padRight);
    final plotH = math.max(1.0, size.height - padTop - padBottom);

    final rawMin = values.reduce(math.min);
    final rawMax = values.reduce(math.max);
    final span = rawMax - rawMin;
    final minPad = isIntegerMetric
        ? math.max(2.0, rawMax * 0.12)
        : isVolume
        ? math.max(20.0, rawMax * 0.08)
        : math.max(2.0, rawMax * 0.06);
    final pad = math.max(span * 0.28, minPad);
    final minVal = math.max(0.0, rawMin - pad);
    final maxVal = rawMax + pad;

    Offset point(int i) {
      final x = values.length == 1
          ? padLeft + plotW / 2
          : padLeft + i * plotW / (values.length - 1);
      final norm = ((values[i] - minVal) / math.max(0.01, maxVal - minVal))
          .clamp(0.0, 1.0);
      final y = padTop + plotH * (1 - norm);
      return Offset(x, y);
    }

    // Subtle horizontal hairline gridlines + Y-axis labels
    final gridPaint = Paint()
      ..color = tokens.hairline
      ..strokeWidth = 1;
    final midVal = (minVal + maxVal) / 2;

    final range = maxVal - minVal;
    String formatTick(double v) {
      if (isIntegerMetric) return v.round().toString();
      if (v >= 1000 && range >= 300) {
        return '${(v / 1000).toStringAsFixed(1)}k';
      }
      if (isVolume || v >= 100) return v.round().toString();
      return formatKg(v);
    }

    for (final (ratio, val) in [(0.0, maxVal), (0.5, midVal), (1.0, minVal)]) {
      final y = padTop + plotH * ratio;
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(size.width - padRight, y),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: formatTick(val),
          style: TextStyle(
            fontSize: 10,
            color: tokens.inkMuted,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(math.max(0, padLeft - tp.width - 6), y - tp.height / 2),
      );
    }

    // Dashed vertical cursor at selected session
    if (selected >= 0 && selected < values.length) {
      final sx = point(selected).dx;
      final dashPaint = Paint()
        ..color = tokens.charcoal.withValues(alpha: 0.14)
        ..strokeWidth = 1;
      for (double y = padTop; y < padTop + plotH; y += 6) {
        canvas.drawLine(
          Offset(sx, y),
          Offset(sx, math.min(padTop + plotH, y + 3)),
          dashPaint,
        );
      }
    }

    // Soft area fill + crisp line
    if (values.length >= 2) {
      final linePath = Path()..moveTo(point(0).dx, point(0).dy);
      for (var i = 1; i < values.length; i++) {
        linePath.lineTo(point(i).dx, point(i).dy);
      }
      final areaPath = Path.from(linePath)
        ..lineTo(point(values.length - 1).dx, padTop + plotH)
        ..lineTo(point(0).dx, padTop + plotH)
        ..close();

      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              tokens.sage.withValues(alpha: 0.14),
              tokens.sage.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(padLeft, padTop, plotW, plotH)),
      );
      canvas.drawPath(
        linePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tokens.sage,
      );
    }

    // Data nodes with white halo and golden PR emphasis
    final haloPaint = Paint()..color = tokens.card;
    for (var i = 0; i < values.length; i++) {
      final pt = point(i);
      final nodeColor = pr[i] ? tokens.honey : tokens.sage;
      final isSel = i == selected;
      if (isSel) {
        canvas.drawCircle(
          pt,
          8.5,
          Paint()..color = nodeColor.withValues(alpha: 0.22),
        );
      }
      canvas.drawCircle(pt, isSel ? 6.2 : 4.8, haloPaint);
      canvas.drawCircle(pt, isSel ? 4.4 : 3.4, Paint()..color = nodeColor);
    }

    // X-axis boundary date labels
    void paintXLabel(String text, double x, {bool rightAlign = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 10,
            color: tokens.inkMuted,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = rightAlign ? x - tp.width : x;
      tp.paint(canvas, Offset(dx, size.height - tp.height - 1));
    }

    paintXLabel(firstDateLabel, padLeft);
    if (lastDateLabel != null) {
      paintXLabel(lastDateLabel!, size.width - padRight, rightAlign: true);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      !listEquals(old.values, values) ||
      !listEquals(old.pr, pr) ||
      old.selected != selected ||
      old.firstDateLabel != firstDateLabel ||
      old.lastDateLabel != lastDateLabel ||
      old.isVolume != isVolume ||
      old.isIntegerMetric != isIntegerMetric ||
      old.tokens != tokens;
}
