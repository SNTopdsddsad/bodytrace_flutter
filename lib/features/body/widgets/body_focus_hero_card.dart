import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/measurement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';
import '../body_trend_chart.dart';
import 'body_metric_pockets.dart';

/// 身体变化页核心主角卡片：整合写实贴纸、最新主数值、目标/均值微标、单手快捷胶囊与折线趋势图。
class BodyFocusHeroCard extends StatelessWidget {
  const BodyFocusHeroCard({
    super.key,
    required this.kind,
    required this.today,
    required this.range,
    required this.rangeBusy,
    required this.writeBusy,
    required this.latest,
    required this.previous,
    required this.todayLatest,
    required this.entries,
    required this.targetWeightKg,
    required this.selectedChartDate,
    required this.bpFilter,
    required this.onEditTargetWeight,
    required this.onOpenCreate,
    required this.onOpenEdit,
    required this.onSelectChartDate,
    required this.onRangeChanged,
    required this.onBpFilterChanged,
  });

  /// 当前选中的指标类型。
  final MeasurementKind kind;

  /// 服务端或 `Asia/Shanghai` 业务今日日期（`YYYY-MM-DD`）。
  final String today;

  /// 当前趋势图时间窗口（`'7'` / `'30'` / `'90'` / `'all'`）。
  final String range;

  /// 是否正在切换时间范围加载中。
  final bool rangeBusy;

  /// 是否有测量写入/删除操作进行中。
  final bool writeBusy;

  /// 当前指标最新记录。
  final MeasurementEntry? latest;

  /// 当前指标上一条对比记录（血压严格按晨间/夜间同时段对比）。
  final MeasurementEntry? previous;

  /// 今日已有的最新一条同类型记录（用于切换「修改今日」胶囊）。
  final MeasurementEntry? todayLatest;

  /// 当前周期内该指标的记录列表。
  final List<MeasurementEntry> entries;

  /// 目标体重（kg）。
  final double? targetWeightKg;

  /// 趋势图当前点选高亮的日期。
  final String? selectedChartDate;

  /// 血压趋势图时段筛选（全部 / 晨间 / 夜间）。
  final BpChartFilter bpFilter;

  /// 点击设置或修改目标体重回调。
  final VoidCallback onEditTargetWeight;

  /// 打开新建测量弹层回调（支持传入预设日期或血压时段）。
  final void Function({String? initialDate, BpPeriod initialBpPeriod})
  onOpenCreate;

  /// 打开编辑已有记录弹层回调。
  final ValueChanged<MeasurementEntry> onOpenEdit;

  /// 点选趋势图节点回调。
  final ValueChanged<String?> onSelectChartDate;

  /// 切换趋势图时间范围回调。
  final ValueChanged<String> onRangeChanged;

  /// 切换血压时段筛选回调。
  final ValueChanged<BpChartFilter> onBpFilterChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accentColor = BodyMetricVisuals.accentFor(tokens, kind);
    final accentSoftColor = BodyMetricVisuals.accentSoftFor(tokens, kind);

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              StickerHero(
                assetPath: BodyMetricVisuals.stickerFor(kind),
                size: 64,
                sparkleColor: accentColor.withValues(alpha: 0.52),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              latest?.displayPrimaryValue ?? '--',
                              style: TextStyle(
                                fontSize: 28,
                                height: 1.08,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          kind.unit,
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: latest == null ? tokens.pill : accentSoftColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _deltaDescription(kind, latest, previous),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: latest == null
                              ? tokens.inkSecondary
                              : accentColor,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    _buildMicroMetaLine(
                      context: context,
                      tokens: tokens,
                      accentColor: accentColor,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 安全单手快捷录入胶囊行（点击打开核对弹层，避免误触静默写入脏数据）。
          _buildActionRow(
            tokens: tokens,
            accentColor: accentColor,
            accentSoftColor: accentSoftColor,
          ),

          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 12),

          // 交互式折线趋势图（缺失日期折线自然断开不补零）。
          BodyTrendChart(
            today: today,
            range: range,
            kind: kind,
            entries: entries,
            accentColor: accentColor,
            accentSoftColor: accentSoftColor,
            targetWeightKg: targetWeightKg,
            rangeBusy: rangeBusy,
            selectedDate: selectedChartDate,
            onSelectDate: onSelectChartDate,
            onRangeChanged: onRangeChanged,
            bpFilter: bpFilter,
            onBpFilterChanged: onBpFilterChanged,
            onCreateFirst: () => onOpenCreate(),
          ),
        ],
      ),
    );
  }

  /// 构建主数值下方的微标信息行：体重展示目标与差距，体脂展示周期均值，血压展示晨/夜均值。
  Widget _buildMicroMetaLine({
    required BuildContext context,
    required BodyTraceTokens tokens,
    required Color accentColor,
  }) {
    if (kind == MeasurementKind.weight) {
      final curr = latest?.numericValue;
      final diffText = (curr != null && targetWeightKg != null)
          ? () {
              final d = curr - targetWeightKg!;
              final sign = d > 0 ? '+' : '';
              return '距目标 $sign${d.toStringAsFixed(1)} kg';
            }()
          : null;

      return Wrap(
        spacing: 8,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            button: true,
            excludeSemantics: true,
            label: targetWeightKg == null
                ? '设置目标体重'
                : '修改目标体重，当前 ${targetWeightKg!.toStringAsFixed(1)} kg',
            child: GestureDetector(
              onTap: onEditTargetWeight,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      targetWeightKg == null
                          ? '设置目标体重'
                          : '目标 ${targetWeightKg!.toStringAsFixed(1)} kg',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.edit_outlined,
                      size: 12,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (diffText != null)
            Text(
              '·  $diffText',
              style: TextStyle(
                fontSize: 11.5,
                color: tokens.inkMuted,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
        ],
      );
    }

    if (kind == MeasurementKind.bodyFat) {
      final nums = entries
          .map((e) => e.numericValue)
          .whereType<double>()
          .toList();
      final avgStr = nums.isEmpty
          ? '--'
          : '${(nums.reduce((a, b) => a + b) / nums.length).toStringAsFixed(1)}%';
      final rangeLabel = range == 'all' ? '全部' : '$range天';
      return Text(
        '$rangeLabel均值 $avgStr  ·  共 ${entries.length} 笔',
        style: TextStyle(
          fontSize: 11.5,
          color: tokens.inkMuted,
          fontFeatures: AppTheme.tabularNums,
        ),
      );
    }

    // 血压按晨间与夜间分别统计收缩压/舒张压均值。
    final morningList = entries
        .where((e) => e.period == BpPeriod.morning)
        .toList();
    final eveningList = entries
        .where((e) => e.period == BpPeriod.evening)
        .toList();
    String avgPair(List<MeasurementEntry> list) {
      final valid = list
          .where((e) => e.systolic != null && e.diastolic != null)
          .toList();
      if (valid.isEmpty) return '--';
      final s =
          (valid.map((e) => e.systolic!).reduce((a, b) => a + b) / valid.length)
              .round();
      final d =
          (valid.map((e) => e.diastolic!).reduce((a, b) => a + b) /
                  valid.length)
              .round();
      return '$s/$d';
    }

    return Text(
      '晨均 ${avgPair(morningList)}  ·  夜均 ${avgPair(eveningList)}',
      style: TextStyle(
        fontSize: 11.5,
        color: tokens.inkMuted,
        fontFeatures: AppTheme.tabularNums,
      ),
    );
  }

  /// 构建上下文感知的快捷录入胶囊按钮行。
  Widget _buildActionRow({
    required BodyTraceTokens tokens,
    required Color accentColor,
    required Color accentSoftColor,
  }) {
    if (kind == MeasurementKind.bloodPressure) {
      return Row(
        children: [
          Expanded(
            child: BodyActionCapsule(
              label: '记晨间血压',
              bg: tokens.pill,
              fg: tokens.inkPrimary,
              enabled: !writeBusy,
              onTap: () => onOpenCreate(initialBpPeriod: BpPeriod.morning),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: BodyActionCapsule(
              label: '记夜间血压',
              bg: tokens.blueSoft,
              fg: tokens.blue,
              enabled: !writeBusy,
              onTap: () => onOpenCreate(initialBpPeriod: BpPeriod.evening),
            ),
          ),
        ],
      );
    }

    final yesterday = BizDate.shift(today, -1);
    return Row(
      children: [
        if (todayLatest != null) ...[
          Expanded(
            child: BodyActionCapsule(
              label: '修改今日',
              bg: tokens.pill,
              fg: tokens.inkPrimary,
              enabled: !writeBusy,
              onTap: () => onOpenEdit(todayLatest!),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: BodyActionCapsule(
            label: '精准录入',
            bg: accentSoftColor,
            fg: accentColor,
            enabled: !writeBusy,
            onTap: () => onOpenCreate(),
          ),
        ),
        const SizedBox(width: 8),
        BodyActionCapsule(
          label: todayLatest == null ? '补记往日' : '补记',
          bg: tokens.pill,
          fg: tokens.inkSecondary,
          enabled: !writeBusy,
          horizontalPadding: 14,
          onTap: () => onOpenCreate(initialDate: yesterday),
        ),
      ],
    );
  }

  /// 生成与上一笔（血压为同时段上一笔）的变化差值文案。
  static String _deltaDescription(
    MeasurementKind kind,
    MeasurementEntry? latest,
    MeasurementEntry? previous,
  ) {
    if (latest == null) return '尚无记录';
    if (previous == null) {
      return '首笔记录 · ${BizDate.displayMonthDay(latest.date)}';
    }

    if (kind == MeasurementKind.bloodPressure) {
      final dSys = (latest.systolic ?? 0) - (previous.systolic ?? 0);
      final dDia = (latest.diastolic ?? 0) - (previous.diastolic ?? 0);
      final periodLabel = latest.period?.label ?? '同时段';
      return '较上次$periodLabel ${_signedInt(dSys)} / ${_signedInt(dDia)} mmHg';
    }

    final curr = latest.numericValue;
    final prev = previous.numericValue;
    if (curr == null || prev == null) return '已记录';
    final rounded = ((curr - prev) * 100).round() / 100;
    if (rounded == 0) return '与上次持平';
    final sign = rounded > 0 ? '+' : '-';
    final absVal = rounded.abs();
    final formatted = kind == MeasurementKind.weight
        ? absVal.toStringAsFixed(2)
        : MeasurementEntry.formatBodyFatValue(absVal);
    return '较上次 $sign$formatted ${kind.unit}';
  }

  static String _signedInt(int v) => v > 0 ? '+$v' : '$v';
}

/// 身体变化焦点卡片内的轻盈圆角操作胶囊。
class BodyActionCapsule extends StatelessWidget {
  const BodyActionCapsule({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
    required this.enabled,
    required this.onTap,
    this.horizontalPadding = 12,
  });

  final String label;
  final Color bg;
  final Color fg;
  final bool enabled;
  final VoidCallback onTap;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: enabled ? bg : tokens.pillMuted,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap();
              }
            : null,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 9,
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: enabled ? fg : tokens.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
