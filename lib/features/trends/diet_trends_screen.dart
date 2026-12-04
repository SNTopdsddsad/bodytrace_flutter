import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/models/trend_models.dart';
import '../../core/state/app_state.dart';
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

class _TrendsState extends ConsumerState<DietTrendsScreen>
    with WidgetsBindingObserver {
  int days = 30;
  TrendChartMode mode = TrendChartMode.combined;
  String? picked;
  bool openingDay = false;
  String today = BizDate.today();
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(bodyTraceControllerProvider.notifier).refreshTrendDay(),
        );
      }
    });
    timer = Timer.periodic(const Duration(minutes: 1), (_) => checkDay());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) checkDay();
  }

  void checkDay() {
    final now = BizDate.today();
    if (now != today) {
      today = now;
      ref.invalidate(dietTrendsProvider(ref.read(trendQueryProvider(days))));
      unawaited(
        ref.read(bodyTraceControllerProvider.notifier).refreshTrendDay(),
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

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(
      dietTrendsProvider(ref.watch(trendQueryProvider(days))),
    );
    return AmbientScaffold(
      wash: AmbientWash.green,
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              const BackButton(),
              Text('营养趋势', style: Theme.of(context).textTheme.headlineMedium),
            ],
          ),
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
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(
                  dietTrendsProvider(ref.read(trendQueryProvider(days))),
                ),
                child: const Text('趋势加载失败，点击重试'),
              ),
            ),
            data: (data) => content(data),
          ),
        ],
      ),
    );
  }

  Widget content(DietTrendsResponse data) {
    final points = data.trends,
        summary = DietTrendsSummary(points),
        avg = summary.averages,
        t = context.tokens;
    String number(double? v) =>
        v == null ? '--' : NutritionMath.formatNumber(v);
    Widget stat(String label, String value) => Expanded(
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: t.inkMuted)),
          Text(value, style: Theme.of(context).textTheme.titleLarge),
        ],
      ),
    );
    final chosen =
        points.where((p) => p.date == picked).firstOrNull ??
        points.where((p) => p.hasMealEntries).lastOrNull ??
        points.lastOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            stat('日均热量 kcal', number(avg?.calories)),
            stat('日均蛋白质 g', number(avg?.protein)),
            stat('有记录天数', '${summary.recordedDays} / ${data.days}'),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            stat('日均碳水 g', number(avg?.carbs)),
            stat('日均脂肪 g', number(avg?.fat)),
            stat('每日目标 kcal', number(points.lastOrNull?.goalCalories)),
          ],
        ),
        const SizedBox(height: 18),
        if (summary.recordedDays == 0)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('这段时间还没有饮食记录。'),
          ),
        if (chosen != null)
          AiryCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        BizDate.displayHeader(chosen.date),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: openingDay ? null : () => openDay(chosen.date),
                      child: const Text('查看当日'),
                    ),
                  ],
                ),
                Text(
                  chosen.hasMealEntries
                      ? '${number(chosen.totals.calories)} kcal · 蛋白 ${number(chosen.totals.protein)} g · 碳水 ${number(chosen.totals.carbs)} g · 脂肪 ${number(chosen.totals.fat)} g'
                      : '当天暂无饮食记录',
                ),
                const SizedBox(height: 12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SegmentedPill<TrendChartMode>(
                    selected: mode,
                    items: const [
                      (TrendChartMode.combined, '热量+蛋白'),
                      (TrendChartMode.calories, '仅热量'),
                      (TrendChartMode.macros, '宏量对比'),
                    ],
                    onChanged: (v) => setState(() => mode = v),
                  ),
                ),
                const SizedBox(height: 14),
                DietTrendsChart(
                  points: points,
                  selected: points.indexOf(chosen),
                  mode: mode,
                  onSelect: (i) => setState(() => picked = points[i].date),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        const TipsCard(body: '均值仅统计有饮食记录的日期。未记录日期的零值仅表示暂无已记录摄入，不能据此判断当天是否进食。'),
      ],
    );
  }
}
