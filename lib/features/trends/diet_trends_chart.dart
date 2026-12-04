import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/models/trend_models.dart';
import '../../core/theme/bodytrace_tokens.dart';

enum TrendChartMode { combined, calories, macros }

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
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void pick(Offset p) {
        final i = (p.dx / box.maxWidth * points.length).floor().clamp(
          0,
          points.length - 1,
        );
        if (i != selected) {
          HapticFeedback.selectionClick();
          onSelect(i);
        }
      }

      final t = context.tokens, calories = mode != TrendChartMode.macros;
      final kcalMax = points
          .fold<double>(
            1,
            (v, p) => math.max(v, math.max(p.totals.calories, p.goalCalories)),
          )
          .ceilToDouble();
      final gramsMax = points
          .fold<double>(
            1,
            (v, p) => math.max(
              v,
              mode == TrendChartMode.macros
                  ? math.max(
                      p.totals.protein,
                      math.max(p.totals.carbs, p.totals.fat),
                    )
                  : p.totals.protein,
            ),
          )
          .ceilToDouble();
      return Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (calories) Text('0–${kcalMax.toInt()} kcal'),
              if (mode != TrendChartMode.calories)
                Text('0–${gramsMax.toInt()} g'),
            ],
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            child: CustomPaint(
              size: Size(box.maxWidth, 160),
              painter: _Plot(points, selected, mode, t, kcalMax, gramsMax),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final i in {
                0,
                if (points.length > 7) points.length ~/ 3,
                if (points.length > 7)
                  2 * points.length ~/ 3
                else
                  points.length ~/ 2,
                points.length - 1,
              })
                Text(
                  points[i].date.substring(5),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          Wrap(
            spacing: 12,
            children: [
              if (calories)
                Text('热量 · 目标 ${points.last.goalCalories.round()} kcal'),
              if (mode != TrendChartMode.calories)
                Text('蛋白质', style: TextStyle(color: t.blue)),
              if (!calories) ...[
                Text('碳水', style: TextStyle(color: t.sage)),
                Text('脂肪', style: TextStyle(color: t.coral)),
              ],
            ],
          ),
        ],
      );
    },
  );
}

class _Plot extends CustomPainter {
  _Plot(
    this.points,
    this.selected,
    this.mode,
    this.tokens,
    this.kcalMax,
    this.gramsMax,
  );
  final List<TrendPoint> points;
  final int selected;
  final TrendChartMode mode;
  final BodyTraceTokens tokens;
  final double kcalMax, gramsMax;
  @override
  void paint(Canvas c, Size size) {
    final step = size.width / points.length,
        bottom = size.height - 5,
        height = bottom - 6;
    double x(int i) => step * (i + .5);
    double y(double v, double max) => bottom - height * v / max;
    final paint = Paint();
    c.drawRect(
      Rect.fromLTWH(selected * step, 0, step, size.height),
      paint..color = tokens.pill,
    );
    if (mode != TrendChartMode.macros) {
      for (var i = 0; i < points.length; i++) {
        final p = points[i], v = p.totals.calories;
        final top = p.hasMealEntries
            ? math.min(bottom - 2, y(v, kcalMax))
            : bottom - 2;
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x(i) - step * .33, top, x(i) + step * .33, bottom),
            const Radius.circular(3),
          ),
          paint
            ..color = !p.hasMealEntries
                ? tokens.hairline
                : v > p.goalCalories
                ? tokens.coral
                : tokens.sage,
        );
      }
      final goalY = y(points.last.goalCalories, kcalMax);
      for (double n = 0; n < size.width; n += 8) {
        c.drawLine(
          Offset(n, goalY),
          Offset(math.min(n + 4, size.width), goalY),
          paint
            ..color = tokens.inkMuted
            ..strokeWidth = 1,
        );
      }
    }
    void drawSeries(double Function(TrendPoint) value, Color color) {
      Offset? last;
      for (var i = 0; i < points.length; i++) {
        final point = points[i];
        if (!point.hasMealEntries) {
          last = null;
          continue;
        }
        final next = Offset(x(i), y(value(point), gramsMax));
        paint
          ..color = color
          ..strokeWidth = 1.8;
        if (last != null) c.drawLine(last, next, paint);
        c.drawCircle(next, 1.8, paint);
        last = next;
      }
    }

    if (mode != TrendChartMode.calories) {
      drawSeries((p) => p.totals.protein, tokens.blue);
    }
    if (mode == TrendChartMode.macros) {
      drawSeries((p) => p.totals.carbs, tokens.sage);
      drawSeries((p) => p.totals.fat, tokens.coral);
    }
  }

  @override
  bool shouldRepaint(_Plot old) =>
      old.selected != selected ||
      old.points != points ||
      old.mode != mode ||
      old.tokens != tokens;
}
