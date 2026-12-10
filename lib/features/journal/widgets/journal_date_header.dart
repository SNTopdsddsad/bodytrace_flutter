import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../buddy/widgets/journal_buddy_pill.dart';

/// 「饮食」首页极简月份单行顶栏与无框 7 日切换条组件（方案 A）。
///
/// 聚合展示：
/// 1. 左侧极简月份日历触发器（同年展示「12月」，跨年补全年份）与演示模式微标；
/// 2. 右侧饮食趋势入口胶囊与历史日「回今天」深炭黑胶囊；
/// 3. 超出近 7 日窗口时的柔和暖黄历史提示条；
/// 4. 无外框 7 日条（含未来日置灰禁用）与更早日期的待核对餐照快捷跳转。
class JournalDateHeader extends StatelessWidget {
  const JournalDateHeader({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.isDemo,
    required this.weekDates,
    required this.isBeforeWeekStrip,
    required this.olderPendingDates,
    required this.onPickDate,
    required this.onOpenTrends,
    required this.onSelectDate,
  });

  /// 当前选中的业务日期（`YYYY-MM-DD`，`Asia/Shanghai`）。
  final String selectedDate;

  /// 今日业务日期（`YYYY-MM-DD`，`Asia/Shanghai`）。
  final String today;

  /// 是否处于离线演示预览模式。
  final bool isDemo;

  /// 顶部 7 日条对应的日期序列（过去 5 天 + 今天 + 未来 1 天灰态占位）。
  final List<String> weekDates;

  /// 当前选中日期是否早于 7 日条最早的一天。
  final bool isBeforeWeekStrip;

  /// 早于 7 日条且存在待核对餐照的历史业务日期集合。
  final Iterable<String> olderPendingDates;

  /// 点击日期标题或历史提示条打开历史日期选择器。
  final VoidCallback onPickDate;

  /// 点击「趋势」胶囊打开饮食趋势页。
  final VoidCallback onOpenTrends;

  /// 切换到指定业务日期（如点击「回今天」、7 日条单日或待核对餐照日期）。
  final ValueChanged<String> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isToday = selectedDate == today;
    // 方案 A：顶部去除「今日食光」及完整日期/周几，仅保留极简月份触发历史日历选择。
    final monthLabel = BizDate.displayMonth(
      selectedDate,
      referenceToday: today,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    button: true,
                    label: '切换查看日期',
                    child: InkWell(
                      key: const ValueKey('journal-date-picker-trigger'),
                      onTap: onPickDate,
                      borderRadius: BorderRadius.circular(999),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 36),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  monthLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 19,
                                    height: 1.15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: tokens.inkPrimary,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 19,
                                color: tokens.inkSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isDemo)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.card.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '演示模式',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.sage,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (isToday) ...[
              const JournalBuddyPill(),
              const SizedBox(width: 6),
            ],
            AiryCard(
              radius: 999,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 7,
              ),
              onTap: onOpenTrends,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.trending_up_rounded,
                    size: 15,
                    color: tokens.sage,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '趋势',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (!isToday) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelectDate(today);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.charcoal,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '回今天',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkOnDark,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),

        // 选中更早历史日期时在 7 日条上方常驻展示当前查看日期提示胶囊。
        if (isBeforeWeekStrip) ...[
          HistoricalDateNoticePill(
            date: selectedDate,
            onTap: onPickDate,
          ),
          const SizedBox(height: 10),
        ],

        // 无外框 7 日快速切换条（未来日期按业务规范灰态禁用不可记录）。
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final ymd in weekDates)
              JournalDayStripCell(
                ymd: ymd,
                isSelected: ymd == selectedDate,
                isFuture: BizDate.isFuture(ymd, referenceToday: today),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelectDate(ymd);
                },
              ),
          ],
        ),
        if (olderPendingDates.isNotEmpty)
          Wrap(
            children: [
              for (final date in olderPendingDates)
                TextButton(
                  onPressed: () => onSelectDate(date),
                  child: Text('查看 ${BizDate.displayMonthDay(date)} 待核对餐照'),
                ),
            ],
          ),
      ],
    );
  }
}

/// 当所选历史日期早于 7 日条窗口时，显示在 7 日条上方的暖黄胶囊提示条。
class HistoricalDateNoticePill extends StatelessWidget {
  const HistoricalDateNoticePill({
    super.key,
    required this.date,
    required this.onTap,
  });

  final String date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      key: const ValueKey('journal-history-date-banner'),
      color: tokens.honeySoft,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 13.5,
                color: tokens.inkSecondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '正在查看 ${BizDate.displayFullDate(date)} · 切换日期',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: tokens.inkSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶部无框 7 日条中的单日圆点单元：选中态采用克制深炭黑圆底反白数字。
class JournalDayStripCell extends StatelessWidget {
  const JournalDayStripCell({
    super.key,
    required this.ymd,
    required this.isSelected,
    required this.isFuture,
    required this.onTap,
  });

  final String ymd;
  final bool isSelected;
  final bool isFuture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dayNum = BizDate.parse(ymd).day.toString();
    final weekday = BizDate.shortWeekday(ymd);

    return GestureDetector(
      onTap: isFuture ? null : onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: isFuture ? 0.36 : 1.0,
        child: SizedBox(
          width: 44,
          child: Column(
            children: [
              Text(
                weekday,
                style: TextStyle(
                  fontSize: 11,
                  color: isSelected ? tokens.inkPrimary : tokens.inkMuted,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? tokens.charcoal : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  dayNum,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? tokens.inkOnDark : tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
