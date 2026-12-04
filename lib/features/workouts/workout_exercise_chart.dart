import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/ambient_scaffold.dart';

class WorkoutExerciseChart extends StatefulWidget {
  const WorkoutExerciseChart({super.key, required this.history});
  final List<WorkoutLogEntry> history;
  @override
  State<WorkoutExerciseChart> createState() => _ChartState();
}

class _ChartState extends State<WorkoutExerciseChart> {
  bool volume = true;
  String? selectedId;
  @override
  Widget build(BuildContext context) {
    final points = widget.history.reversed.toList();
    if (points.isEmpty) return const AiryCard(child: Text('还没有训练记录。'));
    final chosen =
        points.where((e) => e.id == selectedId).firstOrNull ?? points.last;
    final values = [
      for (final e in points) volume ? e.totalVolumeKg : e.maxWeightKg,
    ];
    return AiryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedPill<bool>(
            selected: volume,
            items: const [(true, '单次总容量'), (false, '最大重量')],
            onChanged: (v) => setState(() => volume = v),
          ),
          const SizedBox(height: 10),
          Text('${formatKg(values.reduce(math.max))} kg'),
          LayoutBuilder(
            builder: (context, box) {
              void pick(double x) {
                final i = points.length == 1
                    ? 0
                    : ((x - 8) / (box.maxWidth - 16) * (points.length - 1))
                          .round()
                          .clamp(0, points.length - 1);
                setState(() => selectedId = points[i].id);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                child: CustomPaint(
                  size: Size(box.maxWidth, 140),
                  painter: _ChartPainter(
                    values,
                    [
                      for (final e in points)
                        volume
                            ? e.comparison.isVolumePr
                            : e.comparison.isMaxWeightPr,
                    ],
                    points.indexOf(chosen),
                    context.tokens,
                  ),
                ),
              );
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(points.first.date),
              if (points.length > 1) Text(points.last.date),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${chosen.date} · ${formatKg(volume ? chosen.totalVolumeKg : chosen.maxWeightKg)} kg',
          ),
          Text(formatSetsCompact(chosen.sets)),
          Text(
            chosen.comparison.isFirstRecord
                ? '首次基准'
                : '较上次 ${formatSignedKg((volume ? chosen.comparison.volumeDeltaKg : chosen.comparison.maxWeightDeltaKg) ?? 0)}',
          ),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.values, this.pr, this.selected, this.tokens);
  final List<double> values;
  final List<bool> pr;
  final int selected;
  final BodyTraceTokens tokens;
  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = values.reduce(math.max);
    Offset point(int i) => Offset(
      values.length == 1
          ? size.width / 2
          : 8 + i * (size.width - 16) / (values.length - 1),
      size.height -
          8 -
          values[i] / math.max(0.01, maxValue) * (size.height - 18),
    );
    final path = Path()..moveTo(point(0).dx, point(0).dy);
    for (var i = 1; i < values.length; i++) {
      final a = point(i - 1), b = point(i), mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = tokens.sage,
    );
    for (var i = 0; i < values.length; i++) {
      if (i == selected) {
        canvas.drawCircle(point(i), 7, Paint()..color = tokens.charcoal);
      }
      canvas.drawCircle(
        point(i),
        4,
        Paint()..color = pr[i] ? tokens.honey : tokens.sage,
      );
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.values != values || old.selected != selected || old.tokens != tokens;
}
