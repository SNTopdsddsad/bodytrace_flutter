import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/measurement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 身体指标（体重 / 体脂率 / 血压）对应的设计令牌色彩与贴纸资源映射工具。
abstract final class BodyMetricVisuals {
  /// 返回指定身体指标对应的主强调色（体重鼠尾草绿 / 体脂蜜桃橙 / 血压晴空蓝）。
  static Color accentFor(BodyTraceTokens tokens, MeasurementKind kind) =>
      switch (kind) {
        MeasurementKind.weight => tokens.sage,
        MeasurementKind.bodyFat => tokens.peach,
        MeasurementKind.bloodPressure => tokens.blue,
      };

  /// 返回指定身体指标对应的柔和浅底色胶囊色值。
  static Color accentSoftFor(BodyTraceTokens tokens, MeasurementKind kind) =>
      switch (kind) {
        MeasurementKind.weight => tokens.sageSoft,
        MeasurementKind.bodyFat => tokens.peachSoft,
        MeasurementKind.bloodPressure => tokens.blueSoft,
      };

  /// 返回指定身体指标对应的写实白边贴纸资源路径。
  static String stickerFor(MeasurementKind kind) => switch (kind) {
    MeasurementKind.weight => StickerAssets.scale,
    MeasurementKind.bodyFat => StickerAssets.bodyFat,
    MeasurementKind.bloodPressure => StickerAssets.bloodPressure,
  };
}

/// 身体变化页顶部右侧单主操作炭黑胶囊按钮（如「+ 记一笔」）。
class BodyHeaderActionPill extends StatelessWidget {
  const BodyHeaderActionPill({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  /// 胶囊按钮文案。
  final String label;

  /// 是否允许点击（写入繁忙时置灰禁用）。
  final bool enabled;

  /// 点击回调。
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      enabled: enabled,
      excludeSemantics: true,
      label: label,
      child: Material(
        color: enabled ? tokens.charcoal : tokens.pillMuted,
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: enabled ? tokens.inkOnDark : tokens.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 身体变化页三列多指标口袋切换栏（方案 C：体重 / 体脂率 / 血压并排概览）。
class BodyMetricPocketRow extends StatelessWidget {
  const BodyMetricPocketRow({
    super.key,
    required this.selectedKind,
    required this.dashboard,
    required this.onKindChanged,
  });

  /// 当前激活的身体指标类型。
  final MeasurementKind selectedKind;

  /// 当前身体测量聚合看板数据。
  final MeasurementDashboard? dashboard;

  /// 切换指标回调。
  final ValueChanged<MeasurementKind> onKindChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        for (var i = 0; i < MeasurementKind.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 9),
          Expanded(
            child: BodyMetricPocketCard(
              kind: MeasurementKind.values[i],
              active: MeasurementKind.values[i] == selectedKind,
              latest: dashboard?.latestFor(MeasurementKind.values[i]),
              previous: dashboard?.previousFor(MeasurementKind.values[i]),
              accentColor: BodyMetricVisuals.accentFor(
                tokens,
                MeasurementKind.values[i],
              ),
              onTap: () {
                final tapped = MeasurementKind.values[i];
                if (tapped != selectedKind) {
                  HapticFeedback.selectionClick();
                  onKindChanged(tapped);
                }
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// 单个身体指标迷你口袋卡片，展示最新读数、单位与较上次简短变化标签。
class BodyMetricPocketCard extends StatelessWidget {
  const BodyMetricPocketCard({
    super.key,
    required this.kind,
    required this.active,
    required this.latest,
    required this.previous,
    required this.accentColor,
    required this.onTap,
  });

  /// 指标类型。
  final MeasurementKind kind;

  /// 是否为当前选中态。
  final bool active;

  /// 该指标最新一条记录。
  final MeasurementEntry? latest;

  /// 该指标上一条可对比记录（血压为同时段上一条）。
  final MeasurementEntry? previous;

  /// 选中态圆点与差值强调色。
  final Color accentColor;

  /// 点击切换回调。
  final VoidCallback onTap;

  /// 生成卡片右下角紧凑状态短标（待记 / 首笔 / 持平 / 差值 / 血压时段）。
  String _shortTag() {
    if (latest == null) return '待记';
    if (kind == MeasurementKind.bloodPressure) {
      return latest!.period?.label ?? '已记';
    }
    if (previous == null) return '首笔';
    final c = latest!.numericValue;
    final p = previous!.numericValue;
    if (c == null || p == null) return '已记';
    final rounded = ((c - p) * 10).round() / 10;
    if (rounded == 0) return '持平';
    final sign = rounded > 0 ? '+' : '-';
    return '$sign${rounded.abs().toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 选中态使用纯白浮卡与轻暖投影，未选中态使用半透明退后层级（无 1px 描边）。
    final bg = active ? tokens.card : tokens.card.withValues(alpha: 0.62);
    final dotColor = active
        ? accentColor
        : tokens.inkMuted.withValues(alpha: 0.35);

    return Semantics(
      button: true,
      selected: active,
      excludeSemantics: true,
      label: '${kind.label} ${latest?.displayCompactValue ?? '尚无记录'}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(BodyTraceTokens.miniCardRadius),
          boxShadow: active ? tokens.cardShadow : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(BodyTraceTokens.miniCardRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 11, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          kind.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: active
                                ? tokens.inkPrimary
                                : tokens.inkSecondary,
                          ),
                        ),
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 22,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        latest?.displayCompactValue ?? '--',
                        style: TextStyle(
                          fontSize: 17.5,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: active
                              ? tokens.inkPrimary
                              : tokens.inkSecondary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        kind.unit,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _shortTag(),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? accentColor : tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
