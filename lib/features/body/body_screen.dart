import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/health/health_sync_provider.dart';
import '../../core/models/measurement_models.dart';
import '../../core/models/profile_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../workouts/workout_entry_cards.dart';
import '../workouts/workouts_screen.dart';
import 'body_editor_sheets.dart';
import 'body_trend_chart.dart';
import 'widgets/body_energy_balance_card.dart';
import 'widgets/body_focus_hero_card.dart';
import 'widgets/body_history_card.dart';
import 'widgets/body_metric_pockets.dart';

/// 身体变化页通过 `.select` 精确订阅的最小状态切片（仅包含标量与稳定模型引用，绝不分配新集合）。
typedef _BodyScreenSlice = ({
  MeasurementDashboard? measurements,
  String measurementRange,
  bool measurementRangeBusy,
  bool measurementWriteBusy,
  PendingMeasurementDeletion? pendingMeasurementDeletion,
  UserProfile profile,
  String today,
});

/// Screen 05 · 身体变化（方案 C：身体总览口袋，体重 `wash-sage` / 体脂率 `wash-peach` / 血压 `wash-blue`）。
///
/// 采用 Riverpod `.select` 进行细粒度状态隔离：饮食记录、餐照上传、补剂打卡、食物库编辑、
/// 力量训练与 AI 对话均不会触发本页无效重建。
class BodyScreen extends ConsumerStatefulWidget {
  const BodyScreen({
    super.key,
    required this.selectedKind,
    required this.onKindChanged,
  });

  /// 调试态构建计数器（仅在 `assert` 下自增，Release 编译零开销，用于自动化测试验证 4-Tab 重建隔离）。
  static int debugBuildCount = 0;

  /// 当前激活的身体指标类型（体重 / 体脂率 / 血压）。
  final MeasurementKind selectedKind;

  /// 指标切换回调（通知外层 `AppShell` 同步顶部马卡龙氛围渐变）。
  final ValueChanged<MeasurementKind> onKindChanged;

  @override
  ConsumerState<BodyScreen> createState() => _BodyScreenState();
}

class _BodyScreenState extends ConsumerState<BodyScreen> {
  String? _selectedChartDate;
  BpChartFilter _bpFilter = BpChartFilter.all;
  bool _showAllHistory = false;

  @override
  void didUpdateWidget(covariant BodyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 切换指标维度时重置折线图选中节点与历史列表展开态。
    if (oldWidget.selectedKind != widget.selectedKind) {
      _selectedChartDate = null;
      _showAllHistory = false;
    }
  }

  /// 展示避开底部悬浮 Dock 的轻盈胶囊提示条。
  void _showFloatingFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    showBodyTraceToast(context, message, isError: isError);
  }

  /// 打开新建身体指标记录弹层，提交成功后自动高亮对应日期节点。
  Future<void> _openCreateSheet({
    String? initialDate,
    BpPeriod initialBpPeriod = BpPeriod.morning,
  }) async {
    final state = ref.read(bodyTraceControllerProvider);
    if (state.measurementWriteBusy) return;
    final kind = widget.selectedKind;
    final latest = state.measurements?.latestFor(kind);
    final beforeNoticeId = state.measurementNotice?.id;

    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final payload = await showMeasurementEditorSheet(
      context: context,
      kind: kind,
      today: state.today,
      referenceLatest: latest,
      initialDate: initialDate,
      initialBpPeriod: initialBpPeriod,
      recordedDates: ctrl.peekRecordedMeasurementDates(kind),
      loadRecordedDates: () => ctrl.loadRecordedMeasurementDates(kind),
      onSubmit: (submitted, requestId) async {
        await ref
            .read(bodyTraceControllerProvider.notifier)
            .recordMeasurement(submitted, requestId: requestId);
      },
    );
    if (payload == null || !mounted) return;
    HapticFeedback.lightImpact();
    setState(() => _selectedChartDate = payload.date);
    final afterNoticeId = ref
        .read(bodyTraceControllerProvider)
        .measurementNotice
        ?.id;
    if (afterNoticeId == beforeNoticeId) {
      _showFloatingFeedback(
        '已保存 ${BizDate.displayMonthDay(payload.date)} 的${kind.label}记录',
      );
    }
  }

  /// 打开已有测量记录编辑弹层（携带乐观锁 `version` 更新）。
  Future<void> _openEditSheet(MeasurementEntry entry) async {
    final state = ref.read(bodyTraceControllerProvider);
    if (state.measurementWriteBusy) return;
    final beforeNoticeId = state.measurementNotice?.id;

    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final payload = await showMeasurementEditorSheet(
      context: context,
      kind: entry.kind,
      today: state.today,
      existing: entry,
      recordedDates: ctrl.peekRecordedMeasurementDates(entry.kind),
      loadRecordedDates: () => ctrl.loadRecordedMeasurementDates(entry.kind),
      onSubmit: (submitted, _) async {
        await ref
            .read(bodyTraceControllerProvider.notifier)
            .updateMeasurement(existing: entry, payload: submitted);
      },
    );
    if (payload == null || !mounted) return;
    HapticFeedback.lightImpact();
    setState(() => _selectedChartDate = payload.date);
    final afterNoticeId = ref
        .read(bodyTraceControllerProvider)
        .measurementNotice
        ?.id;
    if (afterNoticeId == beforeNoticeId) {
      _showFloatingFeedback(
        '已更新 ${BizDate.displayMonthDay(payload.date)} 的${entry.kind.label}记录',
      );
    }
  }

  /// 打开目标体重设置弹层并同步更新个人档案（不回传冲突的 `weightKg`）。
  Future<void> _openTargetWeightSheet() async {
    final initialState = ref.read(bodyTraceControllerProvider);
    if (initialState.measurementWriteBusy) return;
    final currentTarget =
        initialState.measurements?.targetWeightKg ??
        initialState.profile.targetWeightKg;
    final latestWeight = initialState.measurements?.latestWeight?.numericValue;

    final choice = await showTargetWeightSheet(
      context: context,
      currentTargetKg: currentTarget,
      latestWeightKg: latestWeight,
    );
    if (choice == null || !mounted) return;
    final freshProfile = ref.read(bodyTraceControllerProvider).profile;
    HapticFeedback.lightImpact();
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .saveProfile(
            freshProfile.copyWith(targetWeightKg: choice.targetWeightKg),
          );
      if (!mounted) return;
      final msg = choice.targetWeightKg == null
          ? '已清除目标体重'
          : '目标体重已更新为 ${choice.targetWeightKg!.toStringAsFixed(1)} kg';
      _showFloatingFeedback(msg);
    } catch (error) {
      if (!mounted) return;
      _showFloatingFeedback(
        formatUserError(error, fallback: '保存目标体重失败，请稍后重试。'),
        isError: true,
      );
    }
  }

  /// 切换测量折线图与历史列表的时间窗口（`7` / `30` / `90` / `all`）。
  Future<void> _changeRange(String range) async {
    setState(() => _selectedChartDate = null);
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .setMeasurementRange(range);
    } catch (error) {
      if (!mounted) return;
      _showFloatingFeedback(
        formatUserError(error, fallback: '切换时间范围失败，请重试。'),
        isError: true,
      );
    }
  }

  /// 将指定测量记录送入延迟撤销删除队列，并在底部弹出炭黑撤销条。
  void _stageDelete(MeasurementEntry entry) {
    HapticFeedback.lightImpact();
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    final staged = ref
        .read(bodyTraceControllerProvider.notifier)
        .stageDeleteMeasurement(entry);
    if (staged && _selectedChartDate == entry.date) {
      setState(() => _selectedChartDate = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    assert(() {
      BodyScreen.debugBuildCount++;
      return true;
    }());

    // 仅监听测量异步通知，不因全局其他通知触发整页 build。
    ref.listen<MeasurementNotice?>(
      bodyTraceControllerProvider.select((s) => s.measurementNotice),
      (prev, next) {
        if (next == null || next.id == prev?.id) return;
        _showFloatingFeedback(next.message, isError: next.isError);
      },
    );

    final tokens = context.tokens;
    // 严格通过 `.select` 只订阅身体测量页真正依赖的 7 个标量/稳定引用字段。
    final _BodyScreenSlice slice = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          measurements: s.measurements,
          measurementRange: s.measurementRange,
          measurementRangeBusy: s.measurementRangeBusy,
          measurementWriteBusy: s.measurementWriteBusy,
          pendingMeasurementDeletion: s.pendingMeasurementDeletion,
          profile: s.profile,
          today: s.today,
        ),
      ),
    );

    final kind = widget.selectedKind;
    final dash = slice.measurements;
    final latest = dash?.latestFor(kind);
    final previous = dash?.previousFor(kind);
    final kindEntries = dash?.entriesFor(kind) ?? const <MeasurementEntry>[];
    final todayLatest = kindEntries
        .where((e) => e.date == slice.today)
        .firstOrNull;
    final targetWeightKg = dash?.targetWeightKg ?? slice.profile.targetWeightKg;
    final busy = slice.measurementWriteBusy;

    final topFadeColor = tokens.ambientGradient(kind.wash).colors.first;
    final pendingDelete = slice.pendingMeasurementDeletion;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final undoBottom =
        (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;

    return Stack(
      children: [
        RefreshIndicator(
          color: tokens.charcoal,
          onRefresh: () async {
            await Future.wait<void>([
              ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
              ref.read(healthSyncControllerProvider.notifier).refresh(),
            ]);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              BodyTraceTokens.pagePaddingH,
              12,
              BodyTraceTokens.pagePaddingH,
              110 + bottomInset,
            ),
            children: [
              // 顶部单主操作标题行：左侧页面标题 + 右侧「+ 记一笔」炭黑胶囊。
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        '身体变化',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  BodyHeaderActionPill(
                    label: '+ 记一笔',
                    enabled: !busy,
                    onTap: () => _openCreateSheet(),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 方案 C · 三列多指标口袋切换栏（体重 / 体脂率 / 血压）。
              BodyMetricPocketRow(
                selectedKind: kind,
                dashboard: dash,
                onKindChanged: widget.onKindChanged,
              ),
              const SizedBox(height: 12),

              // Step 10 · Apple 健康每日热量差与新指标导入卡片（独立内部订阅，不支持平台零高度折叠）。
              const BodyEnergyBalanceCard(),

              // 核心主角卡片：贴纸 + 主数值 + 安全快捷胶囊 + 交互折线趋势图。
              BodyFocusHeroCard(
                kind: kind,
                today: slice.today,
                range: slice.measurementRange,
                rangeBusy: slice.measurementRangeBusy,
                writeBusy: busy,
                latest: latest,
                previous: previous,
                todayLatest: todayLatest,
                entries: kindEntries,
                targetWeightKg: targetWeightKg,
                selectedChartDate: _selectedChartDate,
                bpFilter: _bpFilter,
                onEditTargetWeight: _openTargetWeightSheet,
                onOpenCreate: _openCreateSheet,
                onOpenEdit: _openEditSheet,
                onSelectChartDate: (d) =>
                    setState(() => _selectedChartDate = d),
                onRangeChanged: _changeRange,
                onBpFilterChanged: (f) => setState(() {
                  _bpFilter = f;
                  _selectedChartDate = null;
                }),
              ),
              const SizedBox(height: 12),

              // 呼吸感力量训练手账快捷入口卡。
              BodyWorkoutEntryCard(onTap: () => openWorkouts(context)),
              const SizedBox(height: 12),

              // 发丝线分隔的历史记录卡片（支持点按编辑与可撤销删除）。
              BodyMeasurementHistoryCard(
                kind: kind,
                entries: kindEntries,
                range: slice.measurementRange,
                rangeBusy: slice.measurementRangeBusy,
                writeBusy: busy,
                showAllHistory: _showAllHistory,
                onToggleShowAll: () =>
                    setState(() => _showAllHistory = !_showAllHistory),
                onViewAllRange: () {
                  setState(() => _showAllHistory = true);
                  _changeRange('all');
                },
                onEditEntry: _openEditSheet,
                onDeleteEntry: _stageDelete,
              ),
            ],
          ),
        ),

        // 顶部 12pt 柔和马卡龙氛围渐变遮罩，避免滚动时卡片生硬裁切。
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 12,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [topFadeColor, topFadeColor.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),

        // 延迟删除撤销悬浮炭黑胶囊条。
        if (pendingDelete != null)
          Positioned(
            left: 20,
            right: 20,
            bottom: undoBottom,
            child: BodyMeasurementUndoBar(
              entry: pendingDelete.entry,
              onUndo: () {
                HapticFeedback.selectionClick();
                ref
                    .read(bodyTraceControllerProvider.notifier)
                    .undoPendingMeasurementDeletion();
              },
            ),
          ),
      ],
    );
  }
}
