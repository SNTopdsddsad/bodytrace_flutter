import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';
import '../theme/app_theme.dart';
import '../theme/bodytrace_tokens.dart';
import 'journal_form_widgets.dart' show BodyTraceSheetCloseButton;

part 'bodytrace_calendar_grids.dart';

/// 打开 BodyTrace 方案 B 手账风粉彩氛围底部日历抽屉。
///
/// 严格按 `Asia/Shanghai` 业务日将可选区间锁定在 `[minYear-01-01, today]`，
/// 顶部铺设与当前场景匹配的极淡马卡龙粉彩渐变并展示实时日期与记录状态预览；
/// 支持左右滑切月份、年月网格快选、一键「回今天」以及数字下方主题色「有记录」圆点标识。
Future<String?> pickPastBizDate(
  BuildContext context, {
  required String initialDate,
  required String today,
  String helpText = '选择日期',
  AmbientWash wash = AmbientWash.green,
  Set<String> recordedDates = const <String>{},
  Future<Set<String>> Function()? loadRecordedDates,
  String recordedLabel = '有记录',
  String confirmVerb = '查看',
}) async {
  final clampedInitial = BizDate.isFuture(initialDate, referenceToday: today)
      ? today
      : initialDate;

  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => BodyTraceCalendarSheet(
      initialDate: clampedInitial,
      today: today,
      helpText: helpText,
      wash: wash,
      recordedDates: recordedDates,
      loadRecordedDates: loadRecordedDates,
      recordedLabel: recordedLabel,
      confirmVerb: confirmVerb,
    ),
  );
  if (picked == null) return null;
  if (BizDate.isFuture(picked, referenceToday: today)) return null;
  return picked;
}

/// BodyTrace 极简贴纸手账风（方案 B）底部日历选择抽屉组件。
///
/// 遵守 `docs/design.md` 五条视觉铁律：去边框、顶部场景粉彩渐变、无框等宽数字排版、
/// 克制深炭黑选中圆与确认胶囊，同时兼容浅色暖奶白纸面与暗夜深炭纸面。
class BodyTraceCalendarSheet extends StatefulWidget {
  const BodyTraceCalendarSheet({
    super.key,
    required this.initialDate,
    required this.today,
    this.helpText = '选择日期',
    this.wash = AmbientWash.green,
    this.recordedDates = const <String>{},
    this.loadRecordedDates,
    this.recordedLabel = '有记录',
    this.confirmVerb = '查看',
  });

  /// 初始高亮的业务日期（`YYYY-MM-DD`，不得晚于 [today]）。
  final String initialDate;

  /// 当前业务「今天」（`YYYY-MM-DD`，`Asia/Shanghai`）。
  final String today;

  /// 无障碍与语义提示文案。
  final String helpText;

  /// 抽屉顶部氛围渐变与有记录圆点主题色预设。
  final AmbientWash wash;

  /// 首帧同步已知的有记录业务日期集合。
  final Set<String> recordedDates;

  /// 可选异步回调，用于打开日历后静默补齐更长历史窗口的记录日期。
  final Future<Set<String>> Function()? loadRecordedDates;

  /// 记录圆点图例标签（如「有饮食记录」「有补剂记录」「有测量记录」）。
  final String recordedLabel;

  /// 底部深炭黑确认胶囊动词前缀（如「查看」「确认」）。
  final String confirmVerb;

  @override
  State<BodyTraceCalendarSheet> createState() => _BodyTraceCalendarSheetState();
}

class _BodyTraceCalendarSheetState extends State<BodyTraceCalendarSheet> {
  late final DateTime _todayDt;
  late final int _minYear;
  late final int _minMonthAbs;
  late final int _maxMonthAbs;
  late final int _monthCount;
  late PageController _pageController;

  late String _selectedDate;
  late int _viewYear;
  late int _viewMonth;
  late Set<String> _recordedDates;
  bool _pickingYearMonth = false;
  bool _loadingRecords = false;

  @override
  void initState() {
    super.initState();
    _todayDt = BizDate.parse(widget.today);
    final safeInitial =
        BizDate.isFuture(widget.initialDate, referenceToday: widget.today)
        ? widget.today
        : widget.initialDate;
    final initialDt = BizDate.parse(safeInitial);

    _selectedDate = safeInitial;
    _viewYear = initialDt.year;
    _viewMonth = initialDt.month;
    _minYear = math.min(_todayDt.year - 3, initialDt.year);
    _minMonthAbs = _minYear * 12;
    _maxMonthAbs = _todayDt.year * 12 + (_todayDt.month - 1);
    _monthCount = _maxMonthAbs - _minMonthAbs + 1;
    _pageController = PageController(
      initialPage: _pageIndexFor(_viewYear, _viewMonth),
    );
    _recordedDates = Set<String>.of(widget.recordedDates);
    _hydrateAsyncRecordedDates();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// 后台静默补全历史有记录日期，失败时保留首帧已有圆点而不打断用户选日。
  Future<void> _hydrateAsyncRecordedDates() async {
    final loader = widget.loadRecordedDates;
    if (loader == null) return;
    _loadingRecords = true;
    try {
      final loaded = await loader();
      if (!mounted) return;
      setState(() {
        _recordedDates = {..._recordedDates, ...loaded};
        _loadingRecords = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingRecords = false);
    }
  }

  int _pageIndexFor(int year, int month) =>
      ((year * 12 + (month - 1)) - _minMonthAbs).clamp(0, _monthCount - 1);

  (int year, int month) _yearMonthForPage(int index) {
    final abs = _minMonthAbs + index;
    return (abs ~/ 12, (abs % 12) + 1);
  }

  bool get _canGoPrev => _pageIndexFor(_viewYear, _viewMonth) > 0;
  bool get _canGoNext => _pageIndexFor(_viewYear, _viewMonth) < _monthCount - 1;

  /// 计算所有存在记录的 `YYYY-MM` 月份前缀集合，用于年月快选卡片月度小圆点提示。
  Set<String> _recordedMonthKeys() => {
    for (final ymd in _recordedDates)
      if (ymd.length >= 7 && !BizDate.isFuture(ymd, referenceToday: widget.today))
        ymd.substring(0, 7),
  };

  /// 计算 [ymd] 距离业务今日的中文相对标签（今天 / 昨天 / 前天 / N 天前）。
  String _relativeLabel(String ymd) {
    final target = BizDate.parse(ymd);
    final diff = _todayDt.difference(target).inDays;
    if (diff <= 0) return '今天';
    if (diff == 1) return '昨天';
    if (diff == 2) return '前天';
    return '$diff 天前';
  }

  /// 格式化顶部预览大标题：同年展示「12月8日 · 周二」，跨年自动补全年份。
  String _formatPreviewHeading(String ymd) {
    final dt = BizDate.parse(ymd);
    final weekday = BizDate.shortWeekday(ymd);
    if (dt.year == _todayDt.year) {
      return '${dt.month}月${dt.day}日 · 周$weekday';
    }
    return '${dt.year}年${dt.month}月${dt.day}日 · 周$weekday';
  }

  /// 格式化底部确认按钮文案：同年「查看 12月8日」，跨年「查看 2025年12月8日」。
  String _formatConfirmLabel(String ymd) {
    final dt = BizDate.parse(ymd);
    final datePart = dt.year == _todayDt.year
        ? '${dt.month}月${dt.day}日'
        : '${dt.year}年${dt.month}月${dt.day}日';
    return '${widget.confirmVerb} $datePart';
  }

  void _stepMonth(int delta) {
    final nextPage = _pageIndexFor(_viewYear, _viewMonth) + delta;
    if (nextPage < 0 || nextPage >= _monthCount) return;
    HapticFeedback.selectionClick();
    final (y, m) = _yearMonthForPage(nextPage);
    setState(() {
      _viewYear = y;
      _viewMonth = m;
    });
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// 以指定年月重建分页控制器，确保从年月快选切回月历首帧即精准落位无闪烁。
  void _resetPageControllerFor(int year, int month) {
    final old = _pageController;
    _pageController = PageController(initialPage: _pageIndexFor(year, month));
    old.dispose();
  }

  void _toggleYearMonthPicker() {
    HapticFeedback.selectionClick();
    if (_pickingYearMonth) {
      _resetPageControllerFor(_viewYear, _viewMonth);
    }
    setState(() => _pickingYearMonth = !_pickingYearMonth);
  }

  void _jumpToMonth(int year, int month) {
    final page = _pageIndexFor(year, month);
    final (clampedY, clampedM) = _yearMonthForPage(page);
    _resetPageControllerFor(clampedY, clampedM);
    setState(() {
      _viewYear = clampedY;
      _viewMonth = clampedM;
      _pickingYearMonth = false;
    });
  }

  void _jumpToToday() {
    HapticFeedback.selectionClick();
    final page = _pageIndexFor(_todayDt.year, _todayDt.month);
    if (_pickingYearMonth) {
      _resetPageControllerFor(_todayDt.year, _todayDt.month);
      setState(() {
        _selectedDate = widget.today;
        _viewYear = _todayDt.year;
        _viewMonth = _todayDt.month;
        _pickingYearMonth = false;
      });
      return;
    }
    final needScroll = _pageIndexFor(_viewYear, _viewMonth) != page;
    setState(() {
      _selectedDate = widget.today;
      _viewYear = _todayDt.year;
      _viewMonth = _todayDt.month;
    });
    if (needScroll && _pageController.hasClients) {
      _pageController.animateToPage(
        page,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _selectDay(String ymd) {
    if (BizDate.isFuture(ymd, referenceToday: widget.today)) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedDate = ymd);
  }

  void _confirm() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(_selectedDate);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accent = tokens.washAccent(widget.wash);
    final accentSoft = tokens.washSoft(widget.wash);
    final accentOnCharcoal = tokens.washOnCharcoal(widget.wash);
    final isTodaySelected = _selectedDate == widget.today;
    final selectedHasRecord = _recordedDates.contains(_selectedDate);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return Semantics(
      container: true,
      label: widget.helpText,
      child: ConstrainedBox(
        key: const ValueKey('bodytrace-calendar-sheet'),
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: tokens.sheetWashGradient(widget.wash),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 顶部极简手账拖拽短横。
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: tokens.pillMuted,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),

                  // 顶部大字日期预览 + 相对今日微标 + 当日记录状态 + 关闭按钮。
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isTodaySelected
                                        ? accentSoft
                                        : tokens.card.withValues(alpha: 0.88),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _relativeLabel(_selectedDate),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: isTodaySelected
                                          ? accent
                                          : tokens.inkSecondary,
                                      fontFeatures: AppTheme.tabularNums,
                                    ),
                                  ),
                                ),
                                _RecordStatusBadge(
                                  hasRecord: selectedHasRecord,
                                  loading: _loadingRecords,
                                  accent: accent,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              layoutBuilder: (currentChild, previousChildren) =>
                                  Stack(
                                    alignment: Alignment.centerLeft,
                                    children: [
                                      ...previousChildren,
                                      ?currentChild,
                                    ],
                                  ),
                              child: Text(
                                _formatPreviewHeading(_selectedDate),
                                key: ValueKey(_selectedDate),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 21,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: tokens.inkPrimary,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      BodyTraceSheetCloseButton(
                        backgroundColor: tokens.card.withValues(alpha: 0.86),
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // 年月导航胶囊行 + 右侧「回今天」快捷跳转或记录圆点图例。
                  Row(
                    children: [
                      _MonthArrowButton(
                        key: const ValueKey('calendar-prev-month'),
                        tooltip: '上一月',
                        icon: Icons.chevron_left_rounded,
                        onTap: (!_pickingYearMonth && _canGoPrev)
                            ? () => _stepMonth(-1)
                            : null,
                      ),
                      const SizedBox(width: 6),
                      _MonthYearPill(
                        key: const ValueKey('calendar-month-year-toggle'),
                        label: '$_viewYear年$_viewMonth月',
                        expanded: _pickingYearMonth,
                        onTap: _toggleYearMonthPicker,
                      ),
                      const SizedBox(width: 6),
                      _MonthArrowButton(
                        key: const ValueKey('calendar-next-month'),
                        tooltip: '下一月',
                        icon: Icons.chevron_right_rounded,
                        onTap: (!_pickingYearMonth && _canGoNext)
                            ? () => _stepMonth(1)
                            : null,
                      ),
                      const Spacer(),
                      if (!isTodaySelected)
                        Material(
                          key: const ValueKey('calendar-jump-today'),
                          color: accentSoft,
                          borderRadius: BorderRadius.circular(999),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _jumpToToday,
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              child: Text(
                                '回今天',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5.5,
                              height: 5.5,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              widget.recordedLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 纯白/夜纸无边框圆角日历主卡（在月历网格与年月快选间丝滑切换）。
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.card,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: tokens.cardShadow,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: _pickingYearMonth
                            ? _YearMonthQuickPicker(
                                key: const ValueKey('calendar-ym-picker'),
                                minYear: _minYear,
                                maxYear: _todayDt.year,
                                maxMonthInMaxYear: _todayDt.month,
                                viewYear: _viewYear,
                                viewMonth: _viewMonth,
                                recordedMonthKeys: _recordedMonthKeys(),
                                accent: accent,
                                accentSoft: accentSoft,
                                accentOnCharcoal: accentOnCharcoal,
                                onSelectYear: (y) {
                                  HapticFeedback.selectionClick();
                                  final clampedMonth =
                                      (y == _todayDt.year &&
                                          _viewMonth > _todayDt.month)
                                      ? _todayDt.month
                                      : _viewMonth;
                                  setState(() {
                                    _viewYear = y;
                                    _viewMonth = clampedMonth;
                                  });
                                },
                                onSelectMonth: (m) {
                                  HapticFeedback.selectionClick();
                                  _jumpToMonth(_viewYear, m);
                                },
                              )
                            : Column(
                                key: const ValueKey('calendar-month-grid'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // 全中文星期表头（周一至周日，与业务 weekdayMonday0 保持一致）。
                                  Row(
                                    children: [
                                      for (var i = 0; i < 7; i++)
                                        Expanded(
                                          child: Center(
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 4,
                                                  ),
                                              child: Text(
                                                BizDate.weekdayShortLabels[i],
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: i >= 5
                                                      ? tokens.inkSecondary
                                                            .withValues(
                                                              alpha: 0.78,
                                                            )
                                                      : tokens.inkMuted,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  // 固定 6 行高度可左右手势滑切月份网格，避免不同月份行数变化引起弹跳。
                                  SizedBox(
                                    height: 252,
                                    child: PageView.builder(
                                      controller: _pageController,
                                      itemCount: _monthCount,
                                      onPageChanged: (index) {
                                        final (y, m) = _yearMonthForPage(index);
                                        if (y != _viewYear || m != _viewMonth) {
                                          HapticFeedback.selectionClick();
                                          setState(() {
                                            _viewYear = y;
                                            _viewMonth = m;
                                          });
                                        }
                                      },
                                      itemBuilder: (ctx, index) {
                                        final (y, m) = _yearMonthForPage(index);
                                        return _CalendarMonthPage(
                                          year: y,
                                          month: m,
                                          today: widget.today,
                                          selectedDate: _selectedDate,
                                          recordedDates: _recordedDates,
                                          accent: accent,
                                          accentSoft: accentSoft,
                                          accentOnCharcoal: accentOnCharcoal,
                                          onSelectDay: _selectDay,
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 底部全宽克制深炭黑确认胶囊按钮（防误触）。
                  Semantics(
                    button: true,
                    label: _formatConfirmLabel(_selectedDate),
                    child: Material(
                      key: const ValueKey('calendar-confirm-button'),
                      color: tokens.charcoal,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _confirm,
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: Text(
                              _formatConfirmLabel(_selectedDate),
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkOnDark,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ),
                        ),
                      ),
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
