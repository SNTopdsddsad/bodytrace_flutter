part of 'bodytrace_calendar_sheet.dart';

/// 顶部选中日期旁的「当日有记录 / 暂无记录 / 同步中」轻柔状态微标。
class _RecordStatusBadge extends StatelessWidget {
  const _RecordStatusBadge({
    required this.hasRecord,
    required this.loading,
    required this.accent,
  });

  final bool hasRecord;
  final bool loading;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dotColor = hasRecord
        ? accent
        : loading
        ? accent.withValues(alpha: 0.42)
        : tokens.pillMuted;
    final label = hasRecord
        ? '当日有记录'
        : loading
        ? '同步记录中…'
        : '当日暂无记录';
    final textColor = hasRecord ? accent : tokens.inkMuted;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5.5,
          height: 5.5,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: hasRecord ? FontWeight.w600 : FontWeight.w500,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

/// 单月 6×7 日期网格页（周一为列首，未来日灰态禁用，有记录日数字下方点亮主题圆点）。
class _CalendarMonthPage extends StatelessWidget {
  const _CalendarMonthPage({
    required this.year,
    required this.month,
    required this.today,
    required this.selectedDate,
    required this.recordedDates,
    required this.accent,
    required this.accentSoft,
    required this.accentOnCharcoal,
    required this.onSelectDay,
  });

  final int year;
  final int month;
  final String today;
  final String selectedDate;
  final Set<String> recordedDates;
  final Color accent;
  final Color accentSoft;
  final Color accentOnCharcoal;
  final ValueChanged<String> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final leadingBlanks = DateTime.utc(year, month, 1).weekday - 1;
    final daysInMonth = DateTime.utc(year, month + 1, 0).day;

    return Column(
      children: [
        for (var row = 0; row < 6; row++)
          Expanded(
            child: Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _buildCell(
                      tokens: tokens,
                      dayNumber: row * 7 + col - leadingBlanks + 1,
                      daysInMonth: daysInMonth,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCell({
    required BodyTraceTokens tokens,
    required int dayNumber,
    required int daysInMonth,
  }) {
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox.shrink();
    }
    final ymd = BizDate.formatYmd(year, month, dayNumber);
    final isFuture = BizDate.isFuture(ymd, referenceToday: today);
    final isSelected = ymd == selectedDate;
    final isToday = ymd == today;
    final hasRecord = !isFuture && recordedDates.contains(ymd);

    final bgColor = isSelected
        ? tokens.charcoal
        : isToday
        ? accentSoft
        : Colors.transparent;
    final textColor = isSelected
        ? tokens.inkOnDark
        : isToday
        ? accent
        : tokens.inkPrimary;
    final dotColor = isSelected ? accentOnCharcoal : accent;

    return Semantics(
      button: !isFuture,
      enabled: !isFuture,
      selected: isSelected,
      label:
          '${BizDate.displayFullDate(ymd)}${isToday ? ' 今天' : ''}${hasRecord ? ' 有记录' : ''}',
      child: GestureDetector(
        key: ValueKey('calendar-day-$ymd'),
        onTap: isFuture ? null : () => onSelectDay(ymd),
        behavior: HitTestBehavior.opaque,
        child: Opacity(
          opacity: isFuture ? 0.26 : 1.0,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 2),
                  Text(
                    '$dayNumber',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.05,
                      fontWeight: (isSelected || isToday)
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: textColor,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                  const SizedBox(height: 2.5),
                  Container(
                    key: hasRecord ? ValueKey('calendar-dot-$ymd') : null,
                    width: 4.5,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: hasRecord ? dotColor : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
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

/// 年份 + 12 个月圆角方格快选视图（含月度有记录圆点提示与未来月份自动禁用）。
class _YearMonthQuickPicker extends StatelessWidget {
  const _YearMonthQuickPicker({
    super.key,
    required this.minYear,
    required this.maxYear,
    required this.maxMonthInMaxYear,
    required this.viewYear,
    required this.viewMonth,
    required this.recordedMonthKeys,
    required this.accent,
    required this.accentSoft,
    required this.accentOnCharcoal,
    required this.onSelectYear,
    required this.onSelectMonth,
  });

  final int minYear;
  final int maxYear;
  final int maxMonthInMaxYear;
  final int viewYear;
  final int viewMonth;
  final Set<String> recordedMonthKeys;
  final Color accent;
  final Color accentSoft;
  final Color accentOnCharcoal;
  final ValueChanged<int> onSelectYear;
  final ValueChanged<int> onSelectMonth;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final years = [for (var y = minYear; y <= maxYear; y++) y];

    Widget buildYearChip(int year) {
      final selected = year == viewYear;
      return Material(
        key: ValueKey('calendar-year-$year'),
        color: selected ? tokens.charcoal : tokens.pill,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelectYear(year),
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Center(
              child: Text(
                '$year年',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? tokens.inkOnDark : tokens.inkSecondary,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 282,
      child: Column(
        children: [
          if (years.length <= 4)
            Row(
              children: [
                for (var i = 0; i < years.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: buildYearChip(years[i])),
                ],
              ],
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < years.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    buildYearChip(years[i]),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 14),
          Expanded(
            child: Column(
              children: [
                for (var row = 0; row < 3; row++) ...[
                  if (row > 0) const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      children: [
                        for (var col = 0; col < 4; col++) ...[
                          if (col > 0) const SizedBox(width: 8),
                          Expanded(
                            child: _buildMonthTile(
                              tokens: tokens,
                              month: row * 4 + col + 1,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthTile({
    required BodyTraceTokens tokens,
    required int month,
  }) {
    final isFuture = viewYear == maxYear && month > maxMonthInMaxYear;
    final isSelected = month == viewMonth;
    final isCurrentMonth = viewYear == maxYear && month == maxMonthInMaxYear;
    final monthKey =
        '${viewYear.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    final hasMonthRecord = !isFuture && recordedMonthKeys.contains(monthKey);

    final bgColor = isSelected
        ? tokens.charcoal
        : isCurrentMonth
        ? accentSoft
        : tokens.canvas;
    final textColor = isSelected
        ? tokens.inkOnDark
        : isCurrentMonth
        ? accent
        : tokens.inkPrimary;
    final dotColor = isSelected ? accentOnCharcoal : accent;

    return Opacity(
      opacity: isFuture ? 0.32 : 1.0,
      child: Material(
        key: ValueKey('calendar-month-$viewYear-$month'),
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isFuture ? null : () => onSelectMonth(month),
          borderRadius: BorderRadius.circular(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$month月',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 4.5,
                height: 4.5,
                decoration: BoxDecoration(
                  color: hasMonthRecord ? dotColor : Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 月份导航条上的圆形切月箭头按钮（纯白浮卡底色，禁用态柔和淡出）。
class _MonthArrowButton extends StatelessWidget {
  const _MonthArrowButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.34,
        child: Material(
          color: tokens.card.withValues(alpha: 0.92),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 32,
              height: 32,
              child: Icon(icon, size: 20, color: tokens.inkPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

/// 月份导航条上的年月快选切换胶囊。
class _MonthYearPill extends StatelessWidget {
  const _MonthYearPill({
    super.key,
    required this.label,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bg = expanded ? tokens.charcoal : tokens.card.withValues(alpha: 0.92);
    final fg = expanded ? tokens.inkOnDark : tokens.inkPrimary;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
              const SizedBox(width: 2),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
