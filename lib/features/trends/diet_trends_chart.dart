import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_config.dart';
import '../../core/models/trend_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';

enum TrendChartMode { combined, calories, macros }

/// Interactive diet trend chart matching the Sticker Journal v2 aesthetic:
/// hairline horizontal guides, top-rounded slender calorie capsules, gap-aware
/// smooth macro curves with white-ringed dots, and center-aligned date ticks.
class DietTrendsChart extends StatelessWidget {
  const DietTrendsChart({
    super.key,
    required this.points,
    required this.selected,
    required this.mode,
    required this.onSelect,
  });

  final List<TrendPoint> points;
  final int selected;
  final TrendChartMode mode;
  final ValueChanged<int> onSelect;

  static const double _chartHeight = 198;
  static const double _padLeft = 34;
  static const double _padTop = 18;
  static const double _padBottom = 26;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    final tokens = context.tokens;
    final showBars = mode != TrendChartMode.macros;
    final showProtein = mode != TrendChartMode.calories;
    final showAllMacros = mode == TrendChartMode.macros;
    final padRight = mode == TrendChartMode.combined ? 34.0 : 10.0;

    final rawKcalMax = points.fold<double>(
      1000,
      (v, p) => math.max(v, math.max(p.totals.calories, p.goalCalories)),
    );
    final kcalMax = _niceMax(rawKcalMax, 500);

    final rawGramsMax = points.fold<double>(40, (v, p) {
      if (!p.hasMealEntries) return v;
      if (showAllMacros) {
        return math.max(
          v,
          math.max(p.totals.protein, math.max(p.totals.carbs, p.totals.fat)),
        );
      }
      return math.max(v, p.totals.protein);
    });
    final gramsMax = _niceMax(rawGramsMax, 40);

    return LayoutBuilder(
      builder: (context, box) {
        final plotWidth = math.max(1.0, box.maxWidth - _padLeft - padRight);
        void pick(Offset localPosition) {
          final rel = (localPosition.dx - _padLeft) / plotWidth;
          final i = (rel * points.length).floor().clamp(0, points.length - 1);
          if (i != selected) {
            HapticFeedback.selectionClick();
            onSelect(i);
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => pick(d.localPosition),
              onHorizontalDragStart: (d) => pick(d.localPosition),
              onHorizontalDragUpdate: (d) => pick(d.localPosition),
              child: CustomPaint(
                size: Size(box.maxWidth, _chartHeight),
                painter: _DietTrendPlotPainter(
                  points: points,
                  selected: selected.clamp(0, points.length - 1),
                  mode: mode,
                  tokens: tokens,
                  kcalMax: kcalMax,
                  gramsMax: gramsMax,
                  padLeft: _padLeft,
                  padRight: padRight,
                  padTop: _padTop,
                  padBottom: _padBottom,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Divider(color: tokens.hairline, height: 1, thickness: 1),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 16,
              runSpacing: 6,
              children: [
                if (showBars) ...[
                  _LegendChip(
                    color: mode == TrendChartMode.combined
                        ? tokens.calorieInRange.withValues(alpha: 0.42)
                        : tokens.calorieInRange,
                    label: '达标区间',
                    isLine: false,
                  ),
                  _LegendChip(
                    color: Color.lerp(tokens.pillMuted, tokens.inkMuted, 0.45)!,
                    label: '偏低/未满',
                    isLine: false,
                  ),
                  _LegendChip(
                    color: tokens.calorieOver,
                    label: '超出目标',
                    isLine: false,
                  ),
                ],
                if (showProtein && !showAllMacros)
                  _LegendChip(
                    color: tokens.macroProtein,
                    label: '蛋白质 (g)',
                    isLine: true,
                  ),
                if (showAllMacros) ...[
                  _LegendChip(
                    color: tokens.macroCarbs,
                    label: '碳水',
                    isLine: true,
                  ),
                  _LegendChip(
                    color: tokens.macroProtein,
                    label: '蛋白质',
                    isLine: true,
                  ),
                  _LegendChip(
                    color: tokens.macroFat,
                    label: '脂肪',
                    isLine: true,
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }

  static double _niceMax(double raw, double minStep) {
    if (raw <= 0) return minStep;
    final padded = raw * 1.18;
    final mag = math.pow(10, (math.log(padded) / math.ln10).floor()).toDouble();
    final norm = padded / mag;
    final double mult;
    if (norm <= 1.2) {
      mult = 1.2;
    } else if (norm <= 1.6) {
      mult = 1.6;
    } else if (norm <= 2.0) {
      mult = 2.0;
    } else if (norm <= 2.4) {
      mult = 2.4;
    } else if (norm <= 3.0) {
      mult = 3.0;
    } else if (norm <= 4.0) {
      mult = 4.0;
    } else if (norm <= 5.0) {
      mult = 5.0;
    } else if (norm <= 6.0) {
      mult = 6.0;
    } else if (norm <= 8.0) {
      mult = 8.0;
    } else {
      mult = 10.0;
    }
    return math.max(minStep, (mult * mag).ceilToDouble());
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({
    required this.color,
    required this.label,
    required this.isLine,
  });

  final Color color;
  final String label;
  final bool isLine;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isLine)
          Container(
            width: 14,
            height: 2.5,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(999),
            ),
          )
        else
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w400,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _DietTrendPlotPainter extends CustomPainter {
  const _DietTrendPlotPainter({
    required this.points,
    required this.selected,
    required this.mode,
    required this.tokens,
    required this.kcalMax,
    required this.gramsMax,
    required this.padLeft,
    required this.padRight,
    required this.padTop,
    required this.padBottom,
  });

  final List<TrendPoint> points;
  final int selected;
  final TrendChartMode mode;
  final BodyTraceTokens tokens;
  final double kcalMax;
  final double gramsMax;
  final double padLeft;
  final double padRight;
  final double padTop;
  final double padBottom;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final plotWidth = math.max(1.0, size.width - padLeft - padRight);
    final plotHeight = math.max(1.0, size.height - padTop - padBottom);
    final baseY = padTop + plotHeight;
    final step = plotWidth / points.length;

    double cx(int i) => padLeft + step * (i + 0.5);
    double yKcal(double v) =>
        (baseY - (v / kcalMax) * plotHeight).clamp(padTop, baseY);
    double yGrams(double v) =>
        (baseY - (v / gramsMax) * plotHeight).clamp(padTop, baseY);

    final showBars = mode != TrendChartMode.macros;
    final showProtein = mode != TrendChartMode.calories;
    final showAllMacros = mode == TrendChartMode.macros;

    // 1. Subtle vertical guide + charcoal top anchor dot for selected day.
    final selX = cx(selected);
    _drawDashedLine(
      canvas,
      Offset(selX, padTop - 4),
      Offset(selX, baseY),
      Paint()
        ..color = tokens.pillMuted
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
      dash: 3,
      gap: 3,
    );
    canvas.drawCircle(
      Offset(selX, padTop - 6),
      2.8,
      Paint()..color = tokens.charcoal,
    );

    // 2. Hairline horizontal guides & muted Y-axis ticks.
    final gridPaint = Paint()
      ..color = tokens.hairline
      ..strokeWidth = 1;
    final rightTickColor = tokens.macroProtein.withValues(alpha: 0.82);
    for (final level in const [0.0, 0.5, 1.0]) {
      final y = baseY - level * plotHeight;
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(size.width - padRight, y),
        gridPaint,
      );

      final leftVal = (showBars ? kcalMax : gramsMax) * level;
      final leftLabel = _formatAxisNumber(leftVal.round());
      _paintText(
        canvas,
        leftLabel,
        Offset(padLeft - 6, y),
        alignRight: true,
        color: tokens.inkMuted,
        fontSize: 10.5,
      );

      if (mode == TrendChartMode.combined && level > 0) {
        final rightLabel = '${(gramsMax * level).round()}g';
        _paintText(
          canvas,
          rightLabel,
          Offset(size.width - padRight + 6, y),
          alignRight: false,
          color: rightTickColor,
          fontSize: 10.5,
        );
      }
    }

    // 3. Calorie bars + step-wise dashed goal line matching each day's goal.
    if (showBars) {
      final maxBarW = points.length <= 7
          ? 18.0
          : (points.length <= 30 ? 6.5 : 2.6);
      final barW = math.min(maxBarW, math.max(1.8, step * 0.52));
      final barRadius = math.min(6.0, barW / 2);
      final combinedMode = mode == TrendChartMode.combined;

      for (var i = 0; i < points.length; i++) {
        final p = points[i];
        final x = cx(i);
        final isSelected = i == selected;
        if (!p.hasMealEntries) {
          final dotR = points.length >= 60 ? 1.1 : 2.2;
          canvas.drawCircle(
            Offset(x, baseY - 3),
            dotR,
            Paint()..color = isSelected ? tokens.inkMuted : tokens.pillMuted,
          );
          continue;
        }
        final top = math.min(baseY - 4, yKcal(p.totals.calories));
        final over = p.isOverGoal;
        final under = p.isUnderGoalBand;
        final Color baseColor;
        if (over) {
          baseColor = tokens.calorieOver;
        } else if (under) {
          baseColor = Color.lerp(tokens.pillMuted, tokens.inkMuted, 0.52)!;
        } else {
          baseColor = tokens.calorieInRange;
        }
        final double alpha;
        if (combinedMode) {
          alpha = over
              ? (isSelected ? 0.88 : 0.42)
              : under
              ? (isSelected ? 0.78 : 0.40)
              : (isSelected ? 0.48 : 0.24);
        } else {
          alpha = under
              ? (isSelected ? 0.92 : 0.55)
              : (isSelected ? 1.0 : 0.44);
        }
        final barPaint = Paint()..color = baseColor.withValues(alpha: alpha);
        final rect = Rect.fromLTRB(x - barW / 2, top, x + barW / 2, baseY);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            rect,
            topLeft: Radius.circular(barRadius),
            topRight: Radius.circular(barRadius),
          ),
          barPaint,
        );
      }

      final goalPaint = Paint()
        ..color = tokens.inkMuted.withValues(alpha: 0.65)
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;

      final segments = <({int start, int end, double goal})>[];
      for (var i = 0; i < points.length; i++) {
        final g = points[i].goalCalories;
        if (g <= 0) continue;
        if (segments.isNotEmpty &&
            segments.last.end == i - 1 &&
            (segments.last.goal - g).abs() <= 0.01) {
          final prev = segments.removeLast();
          segments.add((start: prev.start, end: i, goal: prev.goal));
        } else {
          segments.add((start: i, end: i, goal: g));
        }
      }

      for (var s = 0; s < segments.length; s++) {
        final seg = segments[s];
        final x0 = seg.start == 0 ? padLeft : padLeft + step * seg.start;
        final x1 = seg.end == points.length - 1
            ? size.width - padRight
            : padLeft + step * (seg.end + 1);
        final gy = yKcal(seg.goal);
        if (s > 0 && segments[s - 1].end == seg.start - 1) {
          final prevY = yKcal(segments[s - 1].goal);
          _drawDashedLine(
            canvas,
            Offset(x0, prevY),
            Offset(x0, gy),
            goalPaint,
            dash: 3,
            gap: 3,
          );
        }
        _drawDashedLine(
          canvas,
          Offset(x0, gy),
          Offset(x1, gy),
          goalPaint,
          dash: 4,
          gap: 4,
        );
      }

      if (segments.isNotEmpty) {
        final hasMultipleGoals = segments.any(
          (s) => (s.goal - segments.first.goal).abs() > 0.01,
        );
        final selectedGoal = points[selected].goalCalories;
        final tagGoal = selectedGoal > 0 ? selectedGoal : segments.last.goal;
        final goalY = yKcal(tagGoal);
        final goalLabel = '目标 ${NutritionMath.formatNumber(tagGoal)}';
        final tp = _layoutText(
          goalLabel,
          color: tokens.inkSecondary,
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
        );
        final pillW = tp.width + 12;
        final pillH = tp.height + 4;
        final maxPillX = math.max(
          padLeft + 4,
          size.width - padRight - pillW - 4,
        );
        final pillX = hasMultipleGoals
            ? (cx(selected) - pillW / 2).clamp(padLeft + 4, maxPillX).toDouble()
            : padLeft + 4;
        final pillY = math.max(padTop - 10, goalY - pillH - 3);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(pillX, pillY, pillW, pillH),
            const Radius.circular(999),
          ),
          Paint()..color = tokens.canvas.withValues(alpha: 0.92),
        );
        tp.paint(canvas, Offset(pillX + 6, pillY + 2));
      }
    }

    // 4. Gap-aware smooth macro lines with white-ringed markers.
    void drawSeries(
      double Function(TrendPoint) valueOf,
      Color color, {
      bool withFill = false,
    }) {
      final segment = <(int, Offset)>[];
      void flush() {
        if (segment.isEmpty) return;
        if (segment.length >= 2) {
          final path = _buildSmoothPath(
            segment.map((e) => e.$2).toList(),
            minY: padTop,
            maxY: baseY,
          );
          if (withFill) {
            final fillPath = Path.from(path)
              ..lineTo(segment.last.$2.dx, baseY)
              ..lineTo(segment.first.$2.dx, baseY)
              ..close();
            canvas.drawPath(
              fillPath,
              Paint()..color = color.withValues(alpha: 0.08),
            );
          }
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        }

        for (final (idx, pos) in segment) {
          final isSel = idx == selected;
          final showDot = points.length <= 14 || segment.length == 1 || isSel;
          if (!showDot) continue;
          if (isSel) {
            canvas.drawCircle(
              pos,
              7.5,
              Paint()..color = color.withValues(alpha: 0.18),
            );
            canvas.drawCircle(pos, 5.4, Paint()..color = tokens.card);
            canvas.drawCircle(pos, 3.8, Paint()..color = color);
          } else {
            canvas.drawCircle(pos, 4.4, Paint()..color = tokens.card);
            canvas.drawCircle(pos, 3.0, Paint()..color = color);
          }
        }
        segment.clear();
      }

      for (var i = 0; i < points.length; i++) {
        final p = points[i];
        if (!p.hasMealEntries) {
          flush();
          continue;
        }
        segment.add((i, Offset(cx(i), yGrams(valueOf(p)))));
      }
      flush();
    }

    if (showAllMacros) {
      drawSeries((p) => p.totals.carbs, tokens.macroCarbs, withFill: true);
      drawSeries((p) => p.totals.fat, tokens.macroFat);
      drawSeries((p) => p.totals.protein, tokens.macroProtein);
    } else if (showProtein) {
      drawSeries((p) => p.totals.protein, tokens.macroProtein);
    }

    // 5. X-axis date ticks aligned strictly to column centers.
    final tickIndices = points.length <= 7
        ? [for (var i = 0; i < points.length; i++) i]
        : <int>{
            0,
            points.length ~/ 3,
            (2 * points.length) ~/ 3,
            points.length - 1,
          }.toList();

    for (final idx in tickIndices) {
      final isSel = idx == selected;
      final label = points.length <= 7
          ? _shortSlashDate(points[idx].date)
          : points[idx].date.substring(5);
      final tp = _layoutText(
        label,
        color: isSel ? tokens.inkPrimary : tokens.inkMuted,
        fontSize: 10.5,
        fontWeight: isSel ? FontWeight.w600 : FontWeight.w400,
      );
      final rawLeft = cx(idx) - tp.width / 2;
      final clampedLeft = rawLeft
          .clamp(0.0, math.max(0.0, size.width - tp.width))
          .toDouble();
      tp.paint(canvas, Offset(clampedLeft, size.height - tp.height - 2));
    }
  }

  Path _buildSmoothPath(
    List<Offset> coords, {
    required double minY,
    required double maxY,
  }) {
    final path = Path()..moveTo(coords.first.dx, coords.first.dy);
    if (coords.length == 2) {
      path.lineTo(coords[1].dx, coords[1].dy);
      return path;
    }
    for (var i = 0; i < coords.length - 1; i++) {
      final p0 = coords[math.max(0, i - 1)];
      final p1 = coords[i];
      final p2 = coords[i + 1];
      final p3 = coords[math.min(coords.length - 1, i + 2)];
      final cp1x = p1.dx + (p2.dx - p0.dx) / 6;
      final cp1y = (p1.dy + (p2.dy - p0.dy) / 6).clamp(minY, maxY);
      final cp2x = p2.dx - (p3.dx - p1.dx) / 6;
      final cp2y = (p2.dy - (p3.dy - p1.dy) / 6).clamp(minY, maxY);
      path.cubicTo(cp1x, cp1y, cp2x, cp2y, p2.dx, p2.dy);
    }
    return path;
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist <= 0) return;
    final ux = dx / dist;
    final uy = dy / dist;
    for (double d = 0; d < dist; d += dash + gap) {
      final segEnd = math.min(d + dash, dist);
      canvas.drawLine(
        Offset(start.dx + ux * d, start.dy + uy * d),
        Offset(start.dx + ux * segEnd, start.dy + uy * segEnd),
        paint,
      );
    }
  }

  TextPainter _layoutText(
    String text, {
    required Color color,
    required double fontSize,
    FontWeight fontWeight = FontWeight.w400,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          fontFeatures: AppTheme.tabularNums,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp;
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset anchor, {
    required bool alignRight,
    required Color color,
    required double fontSize,
  }) {
    final tp = _layoutText(text, color: color, fontSize: fontSize);
    final dx = alignRight ? anchor.dx - tp.width : anchor.dx;
    final dy = anchor.dy - tp.height / 2;
    tp.paint(canvas, Offset(dx, dy));
  }

  static String _formatAxisNumber(int value) {
    if (value >= 1000) {
      final k = value / 1000.0;
      if (value % 1000 == 0) return '${k.round()}k';
      if (value % 100 == 0) return '${k.toStringAsFixed(1)}k';
      return '${k.toStringAsFixed(2)}k';
    }
    return value.toString();
  }

  static String _shortSlashDate(String ymd) {
    final dt = BizDate.parse(ymd);
    return '${dt.month}/${dt.day}';
  }

  @override
  bool shouldRepaint(_DietTrendPlotPainter old) =>
      old.selected != selected ||
      old.points != points ||
      old.mode != mode ||
      old.tokens != tokens ||
      old.kcalMax != kcalMax ||
      old.gramsMax != gramsMax;
}
