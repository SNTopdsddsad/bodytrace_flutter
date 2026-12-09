import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/models/trend_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/open_air_stat.dart';
import '../../core/widgets/segmented_pill.dart';
import 'diet_trends_chart.dart';

class DietTrendsScreen extends ConsumerStatefulWidget {
  const DietTrendsScreen({super.key});

  @override
  ConsumerState<DietTrendsScreen> createState() => _TrendsState();
}

class _TrendsState extends ConsumerState<DietTrendsScreen> {
  int days = 30;
  TrendChartMode mode = TrendChartMode.combined;
  String? picked;
  bool openingDay = false;
  String today = BizDate.today();
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(bodyTraceControllerProvider.notifier).syncTodayIfChanged(
            followToday: () => false,
          ),
        );
      }
    });
    timer = Timer.periodic(const Duration(minutes: 1), (_) => checkDay());
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  void checkDay() {
    final now = BizDate.today();
    if (now != today) {
      today = now;
      ref.invalidate(dietTrendsProvider(ref.read(trendQueryProvider(days))));
      unawaited(
        ref.read(bodyTraceControllerProvider.notifier).syncTodayIfChanged(
          followToday: () => false,
        ),
      );
    }
  }

  Future<void> openDay(String date) async {
    final route = ModalRoute.of(context);
    if (openingDay || route == null || !route.isCurrent) return;
    setState(() => openingDay = true);
    try {
      await ref.read(bodyTraceControllerProvider.notifier).selectDate(date);
      if (mounted && route.isCurrent) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => openingDay = false);
    }
  }

  String _formatNumber(double? value, {bool commas = false}) {
    if (value == null) return '--';
    final raw = NutritionMath.formatNumber(value);
    if (!commas) return raw;
    final parts = raw.split('.');
    final intPart = parts[0];
    final neg = intPart.startsWith('-');
    final digits = neg ? intPart.substring(1) : intPart;
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final posFromEnd = digits.length - i;
      buf.write(digits[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buf.write(',');
      }
    }
    final formattedInt = '${neg ? '-' : ''}$buf';
    return parts.length > 1 ? '$formattedInt.${parts[1]}' : formattedInt;
  }

  Future<void> _refreshTrends() async {
    final query = ref.read(trendQueryProvider(days));
    try {
      final _ = await ref.refresh(dietTrendsProvider(query).future);
    } catch (_) {
      // Provider error state renders the inline retry card gracefully.
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final result = ref.watch(
      dietTrendsProvider(ref.watch(trendQueryProvider(days))),
    );
    final goalCalories = result.asData?.value.trends.lastOrNull?.goalCalories;

    return AmbientScaffold(
      wash: AmbientWash.green,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: RefreshIndicator(
            color: tokens.charcoal,
            onRefresh: _refreshTrends,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                BodyTraceTokens.pagePaddingH,
                12,
                BodyTraceTokens.pagePaddingH,
                28,
              ),
              children: [
                _buildHeader(context, tokens, goalCalories),
                const SizedBox(height: 14),
                Center(
                  child: SegmentedPill<int>(
                    selected: days,
                    items: const [(7, '7天'), (30, '30天'), (90, '90天')],
                    onChanged: (n) => setState(() {
                      days = n;
                      picked = null;
                    }),
                  ),
                ),
                const SizedBox(height: 20),
                result.when(
                  skipLoadingOnReload: false,
                  skipLoadingOnRefresh: false,
                  loading: () => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 64),
                    child: Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: tokens.charcoal,
                      ),
                    ),
                  ),
                  error: (_, _) => AiryCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 28,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '趋势数据暂时无法加载',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: () => ref.invalidate(
                            dietTrendsProvider(
                              ref.read(trendQueryProvider(days)),
                            ),
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: tokens.pill,
                            foregroundColor: tokens.inkPrimary,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                          ),
                          child: const Text('趋势加载失败，点击重试'),
                        ),
                      ],
                    ),
                  ),
                  data: _buildContent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    BodyTraceTokens tokens,
    double? goalCalories,
  ) {
    return Row(
      children: [
        Material(
          color: tokens.card.withValues(alpha: 0.72),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).maybePop(),
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(
                Icons.chevron_left_rounded,
                size: 22,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('营养趋势', style: Theme.of(context).textTheme.headlineMedium),
        const Spacer(),
        if (goalCalories != null && goalCalories > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.card.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '目标 ${_formatNumber(goalCalories, commas: true)} kcal',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tokens.inkSecondary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildContent(DietTrendsResponse data) {
    final points = data.trends;
    final summary = DietTrendsSummary(points);
    final avg = summary.averages;
    final tokens = context.tokens;
    final sageInk = Color.lerp(tokens.calorieInRange, tokens.inkPrimary, 0.24)!;

    final chosen =
        points.where((p) => p.date == picked).firstOrNull ??
        points.where((p) => p.hasMealEntries).lastOrNull ??
        points.lastOrNull;
    final chosenIndex = chosen == null ? -1 : points.indexOf(chosen);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Open-air hero average calories + status pill + 3-col macro averages.
        Column(
          children: [
            Text(
              '有记录日均热量',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: tokens.inkMuted,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _formatNumber(avg?.calories, commas: true),
                  style: TextStyle(
                    fontSize: 34,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'kcal',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: summary.recordedDays > 0 ? tokens.sageSoft : tokens.pill,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: summary.recordedDays > 0
                          ? tokens.calorieInRange
                          : tokens.inkMuted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      summary.recordedDays > 0
                          ? '已记录 ${summary.recordedDays}/${data.days} 天 · 达标 ${summary.withinGoalDays} 天'
                          : '近 ${data.days} 天暂无饮食记录',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: summary.recordedDays > 0
                            ? sageInk
                            : tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Expanded(
                    child: _MacroAvgCell(
                      dotColor: tokens.macroCarbs,
                      label: '日均碳水',
                      value: avg == null
                          ? '--'
                          : '${_formatNumber(avg.carbs)} g',
                    ),
                  ),
                  Expanded(
                    child: _MacroAvgCell(
                      dotColor: tokens.macroProtein,
                      label: '日均蛋白',
                      value: avg == null
                          ? '--'
                          : '${_formatNumber(avg.protein)} g',
                    ),
                  ),
                  Expanded(
                    child: _MacroAvgCell(
                      dotColor: tokens.macroFat,
                      label: '日均脂肪',
                      value: avg == null
                          ? '--'
                          : '${_formatNumber(avg.fat)} g',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Main interactive chart card.
        if (chosen != null)
          AiryCard(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSelectedDaySection(
                  points: points,
                  chosenIndex: chosenIndex,
                  chosen: chosen,
                  tokens: tokens,
                  sageInk: sageInk,
                ),
                const SizedBox(height: 16),
                Divider(color: tokens.hairline, height: 1, thickness: 1),
                const SizedBox(height: 14),
                _ModeSegmentTrack(
                  selected: mode,
                  onChanged: (next) => setState(() => mode = next),
                ),
                const SizedBox(height: 14),
                DietTrendsChart(
                  points: points,
                  selected: chosenIndex,
                  mode: mode,
                  onSelect: (i) => setState(() => picked = points[i].date),
                ),
              ],
            ),
          ),

        const SizedBox(height: BodyTraceTokens.sectionGap),
        const TipsCard(
          body: '达标按当日目标 70%–100% 统计；均值仅算有记录日，缺日自然断开不补零。可拖动图表或点箭头逐日回看。',
        ),
      ],
    );
  }

  Widget _buildSelectedDaySection({
    required List<TrendPoint> points,
    required int chosenIndex,
    required TrendPoint chosen,
    required BodyTraceTokens tokens,
    required Color sageInk,
  }) {
    final hasData = chosen.hasMealEntries;
    final hasGoal = chosen.goalCalories > 0;
    final diff = chosen.totals.calories - chosen.goalCalories;
    final isOver = hasData && hasGoal && diff > 0;
    final latestGoal = points.lastOrNull?.goalCalories ?? 0;
    final goalDiffersFromLatest =
        hasGoal && (chosen.goalCalories - latestGoal).abs() > 0.01;
    final canPrev = chosenIndex > 0;
    final canNext = chosenIndex >= 0 && chosenIndex < points.length - 1;

    final String statusText;
    final Color statusBg;
    final Color statusFg;
    if (!hasData) {
      statusText = '暂无饮食条目';
      statusBg = tokens.pill;
      statusFg = tokens.inkSecondary;
    } else if (isOver) {
      statusText = '超出目标 ${_formatNumber(diff, commas: true)}';
      statusBg = tokens.coralSoft;
      statusFg = tokens.calorieOver;
    } else if (chosen.isWithinGoalRange) {
      statusText = '达标 · 余量 ${_formatNumber(diff.abs(), commas: true)}';
      statusBg = tokens.sageSoft;
      statusFg = sageInk;
    } else if (hasGoal) {
      statusText = '余量 ${_formatNumber(diff.abs(), commas: true)}';
      statusBg = tokens.pill;
      statusFg = tokens.inkSecondary;
    } else {
      statusText = '未设热量目标';
      statusBg = tokens.pill;
      statusFg = tokens.inkSecondary;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _DayStepButton(
              key: const ValueKey('trend-prev-day'),
              icon: Icons.chevron_left_rounded,
              tooltip: '前一天',
              enabled: canPrev,
              onTap: () => setState(
                () => picked = points[chosenIndex - 1].date,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                BizDate.displayHeader(chosen.date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _DayStepButton(
              key: const ValueKey('trend-next-day'),
              icon: Icons.chevron_right_rounded,
              tooltip: '后一天',
              enabled: canNext,
              onTap: () => setState(
                () => picked = points[chosenIndex + 1].date,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: openingDay ? null : () => openDay(chosen.date),
              style: TextButton.styleFrom(
                foregroundColor: tokens.inkSecondary,
                disabledForegroundColor: tokens.inkMuted,
                overlayColor: tokens.pill,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.fromLTRB(6, 4, 2, 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '查看当日',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(width: 1),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: tokens.inkMuted,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    hasData
                        ? _formatNumber(chosen.totals.calories, commas: true)
                        : '未记录',
                    style: TextStyle(
                      fontSize: 24,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: hasData ? tokens.inkPrimary : tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                  if (hasData) ...[
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        goalDiffersFromLatest
                            ? '/ ${_formatNumber(chosen.goalCalories, commas: true)} kcal'
                            : 'kcal',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: statusFg,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OpenAirStat(
                label: '碳水',
                value: hasData
                    ? '${_formatNumber(chosen.totals.carbs)} g'
                    : '--',
              ),
            ),
            Expanded(
              child: OpenAirStat(
                label: '蛋白质',
                value: hasData
                    ? '${_formatNumber(chosen.totals.protein)} g'
                    : '--',
              ),
            ),
            Expanded(
              child: OpenAirStat(
                label: '脂肪',
                value: hasData
                    ? '${_formatNumber(chosen.totals.fat)} g'
                    : '--',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _MacroRatioBar(
          totals: chosen.totals,
          active: hasData,
        ),
      ],
    );
  }
}

class _DayStepButton extends StatelessWidget {
  const _DayStepButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onTap();
                }
              : null,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: enabled
                      ? tokens.pill
                      : tokens.pill.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 17,
                  color: enabled ? tokens.inkPrimary : tokens.inkMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MacroAvgCell extends StatelessWidget {
  const _MacroAvgCell({
    required this.dotColor,
    required this.label,
    required this.value,
  });

  final Color dotColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: tokens.inkMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: tokens.inkPrimary,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
      ],
    );
  }
}

class _MacroRatioBar extends StatelessWidget {
  const _MacroRatioBar({
    required this.totals,
    required this.active,
  });

  final MacroTotals totals;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pKcal = totals.protein * 4;
    final cKcal = totals.carbs * 4;
    final fKcal = totals.fat * 9;
    final sum = pKcal + cKcal + fKcal;

    if (!active || sum <= 0) {
      return Container(
        height: 4,
        decoration: BoxDecoration(
          color: tokens.hairline,
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }

    final pFlex = (pKcal / sum * 1000).round();
    final cFlex = (cKcal / sum * 1000).round();
    final fFlex = (fKcal / sum * 1000).round();
    final parts = <(int, Color)>[
      if (cFlex > 0) (cFlex, tokens.macroCarbs),
      if (pFlex > 0) (pFlex, tokens.macroProtein),
      if (fFlex > 0) (fFlex, tokens.macroFat),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 4,
        color: tokens.hairline,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0) SizedBox(width: 2, child: ColoredBox(color: tokens.card)),
              Expanded(
                flex: parts[i].$1,
                child: ColoredBox(color: parts[i].$2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-width light-active segmented control inside the pure-white chart card
/// (`#F1EFEA` track + floating pure-white thumb) so it never clashes with the
/// primary dark-active period pill at the top of the screen.
class _ModeSegmentTrack extends StatelessWidget {
  const _ModeSegmentTrack({
    required this.selected,
    required this.onChanged,
  });

  final TrendChartMode selected;
  final ValueChanged<TrendChartMode> onChanged;

  static const _items = [
    (TrendChartMode.combined, '热量+蛋白'),
    (TrendChartMode.calories, '仅热量'),
    (TrendChartMode.macros, '宏量对比'),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.hairline,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          for (final (value, label) in _items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (value != selected) {
                    HapticFeedback.selectionClick();
                    onChanged(value);
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == selected ? tokens.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: value == selected
                        ? [
                            BoxShadow(
                              color: tokens.inkPrimary.withValues(alpha: 0.08),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: value == selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: value == selected
                          ? tokens.inkPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
