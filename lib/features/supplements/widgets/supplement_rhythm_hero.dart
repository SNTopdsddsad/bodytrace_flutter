import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/supplement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 空气感横向补剂主角区：琥珀鱼油写实白边贴纸 + 核心打卡比例 + 4pt 暖金丝线进度条 + 近 7 日点阵。
class SupplementRhythmHeroBanner extends StatelessWidget {
  const SupplementRhythmHeroBanner({
    super.key,
    required this.completed,
    required this.planned,
    required this.recent7,
    required this.todayDate,
    required this.selectedDate,
    required this.onSelectDate,
  });

  /// 当前业务日期已完成打卡次数。
  final int completed;

  /// 当前业务日期计划打卡总次数。
  final int planned;

  /// 近 7 天补剂完成度序列（用于底部点阵快速回看）。
  final List<SupplementRecentDay> recent7;

  /// 今日业务日期（`YYYY-MM-DD`）。
  final String todayDate;

  /// 当前查看的业务日期（`YYYY-MM-DD`）。
  final String selectedDate;

  /// 点击近 7 天圆点切换查看日期。
  final ValueChanged<String> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final ratio = planned > 0 ? (completed / planned).clamp(0.0, 1.0) : 0.0;
    final pct = (ratio * 100).round();
    final allDone = planned > 0 && completed >= planned;
    final isToday = selectedDate == todayDate;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          StickerHero(
            assetPath: StickerAssets.supplements,
            size: 74,
            sparkleColor: tokens.honey,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$completed',
                              style: TextStyle(
                                fontSize: 28,
                                height: 1.05,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            TextSpan(
                              text: ' / $planned 已服',
                              style: TextStyle(
                                fontSize: 13,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      allDone
                          ? (isToday ? '今日达成 ✦' : '当日达成 ✦')
                          : planned > 0
                          ? '完成 $pct%'
                          : '暂无计划',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: allDone ? FontWeight.w600 : FontWeight.w500,
                        color: allDone ? tokens.sage : tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // 4pt 极细圆角丝线进度条（严格遵循 `docs/design.md` 视觉规范）。
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    height: 4,
                    width: double.infinity,
                    color: tokens.card.withValues(alpha: 0.85),
                    alignment: Alignment.centerLeft,
                    child: AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      widthFactor: ratio,
                      child: Container(
                        decoration: BoxDecoration(
                          color: allDone ? tokens.sage : tokens.honey,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
                if (recent7.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final day in recent7)
                        SupplementMiniDayDot(
                          key: ValueKey('supplement-mini-day-${day.date}'),
                          day: day,
                          isToday: day.date == todayDate,
                          isSelected: day.date == selectedDate,
                          onTap: BizDate.isFuture(
                            day.date,
                            referenceToday: todayDate,
                          )
                              ? null
                              : () => onSelectDate(day.date),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 近 7 天补剂完成状态迷你圆点（满金：全达成；半透金：部分完成；浅灰：未打卡）。
class SupplementMiniDayDot extends StatelessWidget {
  const SupplementMiniDayDot({
    super.key,
    required this.day,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final SupplementRecentDay day;
  final bool isToday;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dotColor = day.isFullyDone
        ? tokens.honey
        : day.isPartial
        ? tokens.honey.withValues(alpha: 0.48)
        : tokens.inkMuted.withValues(alpha: 0.22);
    final highlight = isSelected || isToday;

    return Semantics(
      button: onTap != null,
      selected: isSelected,
      label: '${BizDate.displayMonthDay(day.date)} 补剂打卡',
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 28, minHeight: 34),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 14,
                height: 14,
                padding: EdgeInsets.all(highlight ? 1.5 : 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: isSelected
                      ? Border.all(color: tokens.charcoal, width: 1.4)
                      : isToday
                      ? Border.all(
                          color: tokens.charcoal.withValues(alpha: 0.45),
                          width: 1.2,
                        )
                      : null,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                isToday ? '今' : BizDate.shortWeekday(day.date),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: highlight ? FontWeight.w700 : FontWeight.w400,
                  color: highlight ? tokens.inkPrimary : tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
