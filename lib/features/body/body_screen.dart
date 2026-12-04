import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/measurement_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/open_air_stat.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import '../workouts/workouts_screen.dart';

/// Screen 05 · 身体变化（体重 `wash-sage` / 体脂率 `wash-peach` / 血压 `wash-blue`）.
class BodyScreen extends ConsumerWidget {
  const BodyScreen({
    super.key,
    required this.selectedKind,
    required this.onKindChanged,
  });

  final MeasurementKind selectedKind;
  final ValueChanged<MeasurementKind> onKindChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final dash = state.measurements;
    final latest = dash?.latestFor(selectedKind);
    final previous = dash?.previousFor(selectedKind);
    final kindEntries = dash?.entriesFor(selectedKind) ?? const [];

    final accentColor = switch (selectedKind) {
      MeasurementKind.weight => tokens.sage,
      MeasurementKind.bodyFat => tokens.peach,
      MeasurementKind.bloodPressure => tokens.blue,
    };

    return RefreshIndicator(
      color: tokens.charcoal,
      onRefresh: () =>
          ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
        children: [
          Row(
            children: [
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '身体变化',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '缺失日期折线自然断开，不补零误导趋势',
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                ],
              )),
              TextButton(
                style: TextButton.styleFrom(backgroundColor: tokens.card),
                onPressed: () => openWorkouts(context),
                child: const Text('力量训练'),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _openPrecisionSheet(context, ref, state.today),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.charcoal,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '+ 记一笔',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkOnDark,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Center(
            child: SegmentedPill<MeasurementKind>(
              selected: selectedKind,
              onChanged: onKindChanged,
              items: const [
                (MeasurementKind.weight, '体重'),
                (MeasurementKind.bodyFat, '体脂率'),
                (MeasurementKind.bloodPressure, '血压'),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Hero sticker + primary reading
          Center(
            child: Column(
              children: [
                const StickerHero(
                  assetPath: StickerAssets.scale,
                  size: 112,
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      latest?.displayPrimaryValue ?? '--',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      selectedKind.unit,
                      style: TextStyle(fontSize: 14, color: tokens.inkMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.pill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _deltaDescription(latest, previous),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tokens.inkSecondary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Borderless 3-column summary
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: OpenAirStat(
                    label: selectedKind == MeasurementKind.weight
                        ? '目标体重'
                        : (selectedKind == MeasurementKind.bloodPressure
                            ? '最新时段'
                            : '30天均值'),
                    value: _leftStat(dash, kindEntries),
                    align: CrossAxisAlignment.center,
                  ),
                ),
                Expanded(
                  child: OpenAirStat(
                    label: selectedKind == MeasurementKind.weight
                        ? '距离目标'
                        : '最近日期',
                    value: _middleStat(dash, latest),
                    align: CrossAxisAlignment.center,
                  ),
                ),
                Expanded(
                  child: OpenAirStat(
                    label: '30天记录',
                    value: '${kindEntries.length} 笔',
                    align: CrossAxisAlignment.center,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Single-hand quick step pills
          if (selectedKind != MeasurementKind.bloodPressure)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _QuickPillButton(
                  label: '-0.15 ${selectedKind.unit}',
                  bg: tokens.pill,
                  fg: tokens.inkPrimary,
                  onTap: () => _quickStep(context, ref, latest, -0.15, state.today),
                ),
                _QuickPillButton(
                  label: '+0.15 ${selectedKind.unit}',
                  bg: tokens.pill,
                  fg: tokens.inkPrimary,
                  onTap: () => _quickStep(context, ref, latest, 0.15, state.today),
                ),
                _QuickPillButton(
                  label: '精准录入',
                  bg: tokens.sageSoft,
                  fg: tokens.sage,
                  onTap: () => _openPrecisionSheet(context, ref, state.today),
                ),
              ],
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                _QuickPillButton(
                  label: '记晨间血压',
                  bg: tokens.card,
                  fg: tokens.inkPrimary,
                  onTap: () => _openPrecisionSheet(
                    context,
                    ref,
                    state.today,
                    initialBpPeriod: BpPeriod.morning,
                  ),
                ),
                _QuickPillButton(
                  label: '记夜间血压',
                  bg: tokens.card,
                  fg: tokens.inkPrimary,
                  onTap: () => _openPrecisionSheet(
                    context,
                    ref,
                    state.today,
                    initialBpPeriod: BpPeriod.evening,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),

          // 30-day trend chart (missing dates break lines!)
          AiryCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '近 14 天走势',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      selectedKind == MeasurementKind.bloodPressure
                          ? '蓝线收缩压 · 浅蓝舒张压'
                          : '无记录日自动断开',
                      style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 132,
                  width: double.infinity,
                  child: kindEntries.isEmpty
                      ? Center(
                          child: Text(
                            '记满 2 天后呈现走势曲线',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        )
                      : CustomPaint(
                          painter: _GapAwareTrendPainter(
                            today: state.today,
                            days: 14,
                            kind: selectedKind,
                            entries: kindEntries,
                            lineColor: accentColor,
                            secondaryLineColor:
                                tokens.blue.withValues(alpha: 0.45),
                            gridColor: tokens.hairline,
                            labelColor: tokens.inkMuted,
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Hairline-separated history list
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: kindEntries.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        '还没有${selectedKind.label}记录，点上方「+ 记一笔」开始。',
                        style: TextStyle(fontSize: 13, color: tokens.inkMuted),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < kindEntries.length; i++) ...[
                        _MeasurementRow(
                          entry: kindEntries[i],
                          onDelete: () => ref
                              .read(bodyTraceControllerProvider.notifier)
                              .deleteMeasurement(kindEntries[i]),
                        ),
                        if (i < kindEntries.length - 1) const Divider(),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  String _deltaDescription(
    MeasurementEntry? latest,
    MeasurementEntry? previous,
  ) {
    if (latest == null) return '尚无记录';
    if (previous == null) return '首笔记录 · ${BizDate.displayMonthDay(latest.date)}';

    if (selectedKind == MeasurementKind.bloodPressure) {
      final dSys = (latest.systolic ?? 0) - (previous.systolic ?? 0);
      final dDia = (latest.diastolic ?? 0) - (previous.diastolic ?? 0);
      final periodLabel = latest.period?.label ?? '同时段';
      return '较上次$periodLabel ${_signedInt(dSys)} / ${_signedInt(dDia)} mmHg';
    }

    final curr = latest.numericValue;
    final prev = previous.numericValue;
    if (curr == null || prev == null) return '已记录';
    final diff = curr - prev;
    final sign = diff > 0 ? '+' : '';
    return '较上次 $sign${diff.toStringAsFixed(2)} ${selectedKind.unit}';
  }

  String _signedInt(int v) => v > 0 ? '+$v' : '$v';

  String _leftStat(
    MeasurementDashboard? dash,
    List<MeasurementEntry> entries,
  ) {
    if (selectedKind == MeasurementKind.weight) {
      final target = dash?.targetWeightKg;
      return target == null ? '未设置' : '${target.toStringAsFixed(1)} kg';
    }
    if (selectedKind == MeasurementKind.bloodPressure) {
      return dash?.latestBloodPressure?.period?.label ?? '未标记';
    }
    final nums = entries
        .map((e) => e.numericValue)
        .whereType<double>()
        .toList();
    if (nums.isEmpty) return '--';
    final avg = nums.reduce((a, b) => a + b) / nums.length;
    return '${avg.toStringAsFixed(1)}%';
  }

  String _middleStat(MeasurementDashboard? dash, MeasurementEntry? latest) {
    if (selectedKind == MeasurementKind.weight) {
      final target = dash?.targetWeightKg;
      final curr = latest?.numericValue;
      if (target == null || curr == null) return '未设置';
      final diff = curr - target;
      final sign = diff > 0 ? '+' : '';
      return '$sign${diff.toStringAsFixed(1)} kg';
    }
    return latest == null ? '--' : BizDate.displayMonthDay(latest.date);
  }

  Future<void> _quickStep(
    BuildContext context,
    WidgetRef ref,
    MeasurementEntry? latest,
    double delta,
    String today,
  ) async {
    final base = latest?.numericValue;
    if (base == null) {
      await _openPrecisionSheet(context, ref, today);
      return;
    }
    final next = base + delta;
    final maxValue = selectedKind == MeasurementKind.weight ? 500 : 100;
    if (!next.isFinite || next <= 0 || next > maxValue) {
      await _openPrecisionSheet(context, ref, today);
      return;
    }
    final payload = selectedKind == MeasurementKind.weight
        ? MeasurementWritePayload.weight(date: today, kg: next)
        : MeasurementWritePayload.bodyFat(date: today, percent: next);
    HapticFeedback.lightImpact();
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .recordMeasurement(payload);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存失败：$error')),
      );
    }
  }

  Future<void> _openPrecisionSheet(
    BuildContext context,
    WidgetRef ref,
    String today, {
    BpPeriod initialBpPeriod = BpPeriod.morning,
  }) async {
    final tokens = context.tokens;
    final valCtrl = TextEditingController();
    final sysCtrl = TextEditingController();
    final diaCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var bpPeriod = initialBpPeriod;
    String? inputError;

    final payload = await showModalBottomSheet<MeasurementWritePayload>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '记录${selectedKind.label}（${BizDate.displayMonthDay(today)}）',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (selectedKind == MeasurementKind.bloodPressure) ...[
                    Center(
                      child: SegmentedPill<BpPeriod>(
                        selected: bpPeriod,
                        onChanged: (p) => setModalState(() => bpPeriod = p),
                        items: const [
                          (BpPeriod.morning, '晨间'),
                          (BpPeriod.evening, '夜间'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: sysCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '收缩压（高压）',
                              suffixText: 'mmHg',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: diaCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '舒张压（低压）',
                              suffixText: 'mmHg',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else
                    TextField(
                      controller: valCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: selectedKind.label,
                        hintText: selectedKind == MeasurementKind.weight
                            ? '例如 68.40'
                            : '例如 21.4',
                        suffixText: selectedKind.unit,
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      hintText: '备注（选填，例如：晨起空腹）',
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (inputError != null)
                    Text(inputError!, style: TextStyle(color: tokens.coral)),
                  FilledButton(
                    onPressed: () {
                      if (selectedKind == MeasurementKind.bloodPressure) {
                        final sys = int.tryParse(sysCtrl.text.trim());
                        final dia = int.tryParse(diaCtrl.text.trim());
                        if (sys == null ||
                            dia == null ||
                            sys <= dia ||
                            sys > 400 ||
                            dia < 1) {
                          setModalState(() {
                            inputError = '请输入 1–400 之间的整数，且高压应大于低压。';
                          });
                          return;
                        }
                        Navigator.of(ctx).pop(
                          MeasurementWritePayload.bloodPressure(
                            date: today,
                            systolic: sys,
                            diastolic: dia,
                            period: bpPeriod,
                            note: noteCtrl.text,
                          ),
                        );
                      } else {
                        final val = double.tryParse(valCtrl.text.trim());
                        final maxVal =
                            selectedKind == MeasurementKind.weight ? 500 : 100;
                        if (val == null ||
                            !val.isFinite ||
                            val <= 0 ||
                            val > maxVal ||
                            val != double.parse(val.toStringAsFixed(2))) {
                          setModalState(() {
                            inputError = '请输入大于 0 且不超过 $maxVal 的数值，最多两位小数。';
                          });
                          return;
                        }
                        Navigator.of(ctx).pop(
                          selectedKind == MeasurementKind.weight
                              ? MeasurementWritePayload.weight(
                                  date: today,
                                  kg: val,
                                  note: noteCtrl.text,
                                )
                              : MeasurementWritePayload.bodyFat(
                                  date: today,
                                  percent: val,
                                  note: noteCtrl.text,
                                ),
                        );
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.charcoal,
                      foregroundColor: tokens.inkOnDark,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('保存记录'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (payload == null || !context.mounted) return;
    HapticFeedback.lightImpact();
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .recordMeasurement(payload);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存失败：$error')),
      );
    }
  }
}

class _QuickPillButton extends StatelessWidget {
  const _QuickPillButton({
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: fg,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
      ),
    );
  }
}

class _MeasurementRow extends StatelessWidget {
  const _MeasurementRow({
    required this.entry,
    required this.onDelete,
  });

  final MeasurementEntry entry;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final subParts = <String>[
      if (entry.time != null) entry.time!,
      if (entry.period != null) entry.period!.label,
      if (entry.note != null && entry.note!.isNotEmpty) entry.note!,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  BizDate.displayHeader(entry.date),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
                if (subParts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                  ),
                ],
              ],
            ),
          ),
          Text(
            '${entry.displayPrimaryValue} ${entry.kind.unit}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: onDelete,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.close_rounded,
              size: 16,
              color: tokens.inkMuted,
            ),
            tooltip: '删除这条记录',
          ),
        ],
      ),
    );
  }
}

/// Custom trend painter that strictly breaks segments across missing dates
/// instead of zero-filling or bridging gaps dishonestly.
class _GapAwareTrendPainter extends CustomPainter {
  const _GapAwareTrendPainter({
    required this.today,
    required this.days,
    required this.kind,
    required this.entries,
    required this.lineColor,
    required this.secondaryLineColor,
    required this.gridColor,
    required this.labelColor,
  });

  final String today;
  final int days;
  final MeasurementKind kind;
  final List<MeasurementEntry> entries;
  final Color lineColor;
  final Color secondaryLineColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final dates = [
      for (var i = -(days - 1); i <= 0; i++) BizDate.shift(today, i),
    ];

    // Pick latest entry per day within the window.
    final byDate = <String, MeasurementEntry>{};
    for (final entry in entries) {
      byDate.putIfAbsent(entry.date, () => entry);
    }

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
    if (allNums.isEmpty) return;

    final rawMin = allNums.reduce(math.min);
    final rawMax = allNums.reduce(math.max);
    final pad = math.max((rawMax - rawMin) * 0.25, 0.8);
    final minVal = rawMin - pad;
    final maxVal = rawMax + pad;

    const topPad = 10.0;
    const bottomPad = 22.0;
    final chartHeight = size.height - topPad - bottomPad;

    // Subtle hairline grid
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final ratio in const [0.0, 0.5, 1.0]) {
      final y = topPad + chartHeight * ratio;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    Offset pointAt(int index, double value) {
      final x = dates.length <= 1
          ? size.width / 2
          : (index / (dates.length - 1)) * (size.width - 16) + 8;
      final norm = ((value - minVal) / (maxVal - minVal)).clamp(0.0, 1.0);
      final y = topPad + chartHeight * (1 - norm);
      return Offset(x, y);
    }

    void drawSeries(List<double?> series, Color color) {
      final stroke = Paint()
        ..color = color
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final dotFill = Paint()..color = color;
      final dotHalo = Paint()..color = Colors.white;

      // Break path whenever a day is null (missing date).
      Path? segment;
      int segCount = 0;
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
        final pt = pointAt(i, v);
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

      for (var i = 0; i < series.length; i++) {
        final v = series[i];
        if (v == null) continue;
        final pt = pointAt(i, v);
        canvas.drawCircle(pt, 4.8, dotHalo);
        canvas.drawCircle(pt, 3.2, dotFill);
      }
    }

    if (kind == MeasurementKind.bloodPressure) {
      drawSeries(secondaryValues, secondaryLineColor);
    }
    drawSeries(primaryValues, lineColor);

    // Date ticks (start, mid, today)
    for (final idx in [0, dates.length ~/ 2, dates.length - 1]) {
      final dt = BizDate.parse(dates[idx]);
      final tp = TextPainter(
        text: TextSpan(
          text: '${dt.month}/${dt.day}',
          style: TextStyle(fontSize: 10, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (idx / (dates.length - 1)) * (size.width - tp.width);
      tp.paint(canvas, Offset(x, size.height - 14));
    }
  }

  @override
  bool shouldRepaint(_GapAwareTrendPainter oldDelegate) =>
      oldDelegate.entries != entries ||
      oldDelegate.kind != kind ||
      oldDelegate.today != today;
}
