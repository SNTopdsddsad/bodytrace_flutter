import 'package:flutter/material.dart';

import '../../../core/models/measurement_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 个人档案页在 `.select` 内部计算出的纯标量体重摘要元组。
///
/// 全部字段均为基础标量（`String?` / `double?` / `int`），确保血压、体脂或 `measurementRange`
/// 切换导致的 `MeasurementDashboard` 实例重建在体重未变化时触发 **0 次** `ProfileScreen` 重建。
typedef ProfileWeightScalarTuple = ({
  String? latestWeightValue,
  double? latestWeightNumeric,
  String? previousWeightValue,
  double? previousWeightNumeric,
  double? earliestWeightKg,
  int weightEntryCount,
});

/// 个人档案体重起点锚点的会话作用域键，切换账号/服务端/登出/清空记录时立即失效重置。
typedef _AnchorSessionScope = (
  AppSessionMode mode,
  String? userId,
  String baseUrl,
  int sessionEpoch,
  int dataClearEpoch,
);

/// 跨时间窗口（如 `30` -> `7`）保持当前会话已知最早体重起点的纯标量摘要追踪器。
///
/// 按 `(mode, userId, baseUrl, sessionEpoch, dataClearEpoch)` 绑定会话作用域，并记录锚点来源窗口跨度
/// `_anchorSourceRangeDays`（`7` / `30` / `90` / `999999`）：
/// - 当处于相同或更宽窗口（`currentRangeDays >= _anchorSourceRangeDays`）时，以当前 `dash` 为权威数据源覆盖锚点；
/// - 当切入更窄窗口（`currentRangeDays < _anchorSourceRangeDays`）时，持续保留宽窗口已发现的最早起点与记录数，
///   且**不覆盖** `_anchorSourceRangeDays`，保证停留在窄窗口期间其他 Tab 的任意状态更新均触发 **0 次** `ProfileScreen` 重建。
class ProfileWeightAnchorSelector {
  _AnchorSessionScope? _anchorSessionScope;
  int _anchorSourceRangeDays = 0;
  String? _anchorLatestKey;
  String? _anchorPrevKey;
  double? _anchorEarliestKg;
  String? _anchorEarliestDate;
  int _anchorWeightCount = 0;

  /// 将测量时间范围标识映射为可比较的覆盖天数跨度（`'all'` 映射为全量极大跨度）。
  static int _rangeSpanDays(String range) => switch (range) {
    '7' => 7,
    '30' => 30,
    '90' => 90,
    'all' => 999999,
    _ => int.tryParse(range) ?? 30,
  };

  /// 从全局状态提取纯标量体重摘要元组（返回结果不含任何 `List` / `Map` / `Set`）。
  ProfileWeightScalarTuple select(BodyTraceState state) {
    final dash = state.measurements;
    if (dash == null) {
      _reset();
      return (
        latestWeightValue: null,
        latestWeightNumeric: null,
        previousWeightValue: null,
        previousWeightNumeric: null,
        earliestWeightKg: null,
        weightEntryCount: 0,
      );
    }

    final latestWeight = dash.latestWeight;
    final previousWeight = dash.previousWeight;
    final weightById = <String, MeasurementEntry>{
      for (final e in dash.entries)
        if (e.kind == MeasurementKind.weight) e.id: e,
    };
    if (latestWeight != null) {
      weightById[latestWeight.id] = latestWeight;
    }
    if (previousWeight != null) {
      weightById[previousWeight.id] = previousWeight;
    }

    double? earliestKg;
    String? earliestDate;
    var count = 0;
    for (final entry in weightById.values) {
      final val = entry.numericValue;
      if (val == null) continue;
      count++;
      if (earliestDate == null || entry.date.compareTo(earliestDate) <= 0) {
        earliestDate = entry.date;
        earliestKg = val;
      }
    }

    if (count == 0) {
      _reset();
      return (
        latestWeightValue: latestWeight?.value,
        latestWeightNumeric: latestWeight?.numericValue,
        previousWeightValue: previousWeight?.value,
        previousWeightNumeric: previousWeight?.numericValue,
        earliestWeightKg: null,
        weightEntryCount: 0,
      );
    }

    final sessionScope = (
      state.mode,
      state.user?.id,
      state.baseUrl,
      state.sessionEpoch,
      state.dataClearEpoch,
    );
    final currentRangeDays = _rangeSpanDays(dash.range);
    final latestKey =
        '${latestWeight?.id}:${latestWeight?.value}:${latestWeight?.date}:${latestWeight?.version}';
    final prevKey =
        '${previousWeight?.id}:${previousWeight?.value}:${previousWeight?.date}:${previousWeight?.version}';

    final sameSession = sessionScope == _anchorSessionScope;
    // 注意：previousWeight 始终跨全量历史计算，若为 null 说明全局最多仅剩 1 条体重记录，此时窄窗口数据亦是全局全量数据。
    final inNarrowerWindow =
        sameSession &&
        currentRangeDays < _anchorSourceRangeDays &&
        previousWeight != null &&
        _anchorEarliestDate != null;

    if (!inNarrowerWindow) {
      // 会话切换、首次加载、处于相同或更宽窗口（如 30 -> 30 / 30 -> 90 / all），或全局仅剩单笔记录：直接以当前看板覆盖锚点。
      _anchorSessionScope = sessionScope;
      _anchorSourceRangeDays = currentRangeDays;
      _anchorLatestKey = latestKey;
      _anchorPrevKey = prevKey;
      _anchorEarliestDate = earliestDate;
      _anchorEarliestKg = earliestKg;
      _anchorWeightCount = count;
    } else if (latestKey == _anchorLatestKey && prevKey == _anchorPrevKey) {
      // 停留在更窄窗口且最新/次新体重未变：持续沿用宽窗口锚点且不降低 _anchorSourceRangeDays，确保后续任意无关状态发射恒为 0 重建。
      if (earliestDate == null ||
          _anchorEarliestDate!.compareTo(earliestDate) < 0) {
        earliestDate = _anchorEarliestDate;
        earliestKg = _anchorEarliestKg;
      }
      if (_anchorWeightCount > count) {
        count = _anchorWeightCount;
      }
    } else {
      // 在窄窗口下新增或修改了近期体重，但全局仍至少有 2 条记录：若旧宽窗口起点更早则继续保留，仅同步最新/次新键。
      if (earliestDate == null ||
          _anchorEarliestDate!.compareTo(earliestDate) < 0) {
        earliestDate = _anchorEarliestDate;
        earliestKg = _anchorEarliestKg;
      }
      if (_anchorWeightCount > count) {
        count = _anchorWeightCount;
      }
      _anchorLatestKey = latestKey;
      _anchorPrevKey = prevKey;
      _anchorEarliestDate = earliestDate;
      _anchorEarliestKg = earliestKg;
      _anchorWeightCount = count;
    }

    return (
      latestWeightValue: latestWeight?.value,
      latestWeightNumeric: latestWeight?.numericValue,
      previousWeightValue: previousWeight?.value,
      previousWeightNumeric: previousWeight?.numericValue,
      earliestWeightKg: earliestKg,
      weightEntryCount: count,
    );
  }

  void _reset() {
    _anchorSessionScope = null;
    _anchorSourceRangeDays = 0;
    _anchorLatestKey = null;
    _anchorPrevKey = null;
    _anchorEarliestKg = null;
    _anchorEarliestDate = null;
    _anchorWeightCount = 0;
  }
}

/// 个人档案页底部体重秤贴纸进度横卡（点击直达「身体变化」Tab 或资料编辑）。
///
/// 仅在存在至少 2 笔真实体重记录且已向目标推进（或已达成目标）时绘制 4pt 真实进度丝线，
/// 只有 1 笔记录时展示温和胶囊对比，杜绝虚假进度条。
class WeightJourneyCard extends StatelessWidget {
  const WeightJourneyCard({
    super.key,
    required this.displayWeightText,
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.earliestWeightKg,
    required this.weightEntryCount,
    required this.onTap,
  });

  /// 用于展示的最新体重格式化字符串（如 `'68.40 kg'`）。
  final String? displayWeightText;

  /// 当前最新体重数值（kg）。
  final double? currentWeightKg;

  /// 目标体重数值（kg）。
  final double? targetWeightKg;

  /// 已知最早一笔体重起点（kg）。
  final double? earliestWeightKg;

  /// 已知有效体重记录总笔数。
  final int weightEntryCount;

  /// 点击跳转「身体变化」Tab 或打开档案编辑的回调。
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasBoth = currentWeightKg != null && targetWeightKg != null;
    final diff = hasBoth ? currentWeightKg! - targetWeightKg! : null;
    final absDiff = diff?.abs() ?? 0.0;

    // 仅在已达成目标，或至少有 2 笔记录且向目标方向产生真实正向推进时才渲染进度丝线。
    double? realProgress;
    if (hasBoth) {
      if (absDiff < 0.1) {
        realProgress = 1.0;
      } else if (weightEntryCount >= 2 && earliestWeightKg != null) {
        final totalSpan = targetWeightKg! - earliestWeightKg!;
        final moved = currentWeightKg! - earliestWeightKg!;
        if (totalSpan.abs() >= 0.1) {
          final ratio = moved / totalSpan;
          if (ratio > 0.0) {
            realProgress = ratio.clamp(0.0, 1.0);
          }
        }
      }
    }

    final statusLabel = !hasBoth
        ? (currentWeightKg == null ? '去记体重' : '设目标体重')
        : absDiff < 0.1
        ? '已达成目标 ✦'
        : '距目标 ${absDiff.toStringAsFixed(1)} kg';
    final sageInk = Color.lerp(tokens.sage, tokens.inkPrimary, 0.24)!;

    return AiryCard(
      radius: BodyTraceTokens.miniCardRadius,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: onTap,
      child: Row(
        children: [
          const StickerHero(
            assetPath: StickerAssets.scale,
            size: 42,
            showSparkles: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (realProgress != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          '当前 ${displayWeightText!}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          statusLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.sage,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 4,
                      width: double.infinity,
                      color: tokens.hairline,
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        widthFactor: realProgress,
                        child: Container(
                          decoration: BoxDecoration(
                            color: tokens.sage,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else if (hasBoth) ...[
                  Text(
                    '体重目标追踪',
                    style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.sageSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '当前 ${currentWeightKg!.toStringAsFixed(1)} → 目标 ${targetWeightKg!.toStringAsFixed(1)} · 距目标 ${absDiff.toStringAsFixed(1)} kg',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: sageInk,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                ] else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          displayWeightText != null
                              ? '当前 $displayWeightText'
                              : '暂未记录体重',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: tokens.inkMuted,
          ),
        ],
      ),
    );
  }
}
