import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/measurement_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/sticker_hero.dart';
import '../workouts/workouts_screen.dart';
import 'body_editor_sheets.dart';
import 'body_trend_chart.dart';

/// Screen 05 · 身体变化（方案 C：身体总览口袋，体重 `wash-sage` / 体脂率 `wash-peach` / 血压 `wash-blue`）.
class BodyScreen extends ConsumerStatefulWidget {
  const BodyScreen({
    super.key,
    required this.selectedKind,
    required this.onKindChanged,
  });

  final MeasurementKind selectedKind;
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
    if (oldWidget.selectedKind != widget.selectedKind) {
      _selectedChartDate = null;
      _showAllHistory = false;
    }
  }

  Color _accentFor(BodyTraceTokens tokens, MeasurementKind kind) =>
      switch (kind) {
        MeasurementKind.weight => tokens.sage,
        MeasurementKind.bodyFat => tokens.peach,
        MeasurementKind.bloodPressure => tokens.blue,
      };

  Color _accentSoftFor(BodyTraceTokens tokens, MeasurementKind kind) =>
      switch (kind) {
        MeasurementKind.weight => tokens.sageSoft,
        MeasurementKind.bodyFat => tokens.peachSoft,
        MeasurementKind.bloodPressure => tokens.blueSoft,
      };

  String _stickerFor(MeasurementKind kind) => switch (kind) {
    MeasurementKind.weight => StickerAssets.scale,
    MeasurementKind.bodyFat => StickerAssets.bodyFat,
    MeasurementKind.bloodPressure => StickerAssets.bloodPressure,
  };

  void _showFloatingFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final tokens = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final dockOffset =
        (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(20, 0, 20, dockOffset),
          backgroundColor: isError ? tokens.coral : tokens.charcoal,
          shape: const StadiumBorder(),
          duration: const Duration(seconds: 3),
          content: Text(
            message,
            style: TextStyle(fontSize: 13, color: tokens.inkOnDark),
          ),
        ),
      );
  }

  Future<void> _openCreateSheet({
    String? initialDate,
    BpPeriod initialBpPeriod = BpPeriod.morning,
  }) async {
    final state = ref.read(bodyTraceControllerProvider);
    if (state.measurementWriteBusy) return;
    final kind = widget.selectedKind;
    final latest = state.measurements?.latestFor(kind);

    final payload = await showMeasurementEditorSheet(
      context: context,
      kind: kind,
      today: state.today,
      referenceLatest: latest,
      initialDate: initialDate,
      initialBpPeriod: initialBpPeriod,
    );
    if (payload == null || !mounted) return;
    HapticFeedback.lightImpact();
    final beforeNoticeId = ref
        .read(bodyTraceControllerProvider)
        .measurementNotice
        ?.id;
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .recordMeasurement(payload);
      if (!mounted) return;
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
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '保存失败：$error';
      _showFloatingFeedback(message, isError: true);
    }
  }

  Future<void> _openEditSheet(MeasurementEntry entry) async {
    final state = ref.read(bodyTraceControllerProvider);
    if (state.measurementWriteBusy) return;

    final payload = await showMeasurementEditorSheet(
      context: context,
      kind: entry.kind,
      today: state.today,
      existing: entry,
    );
    if (payload == null || !mounted) return;
    HapticFeedback.lightImpact();
    final beforeNoticeId = ref
        .read(bodyTraceControllerProvider)
        .measurementNotice
        ?.id;
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .updateMeasurement(existing: entry, payload: payload);
      if (!mounted) return;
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
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '更新失败：$error';
      _showFloatingFeedback(message, isError: true);
    }
  }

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
      final message = error is ApiException ? error.message : '保存目标失败：$error';
      _showFloatingFeedback(message, isError: true);
    }
  }

  Future<void> _changeRange(String range) async {
    setState(() => _selectedChartDate = null);
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .setMeasurementRange(range);
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '切换时间范围失败，请重试。';
      _showFloatingFeedback(message, isError: true);
    }
  }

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
    ref.listen<MeasurementNotice?>(
      bodyTraceControllerProvider.select((s) => s.measurementNotice),
      (prev, next) {
        if (next == null || next.id == prev?.id) return;
        _showFloatingFeedback(next.message, isError: next.isError);
      },
    );

    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final kind = widget.selectedKind;
    final dash = state.measurements;
    final latest = dash?.latestFor(kind);
    final previous = dash?.previousFor(kind);
    final kindEntries = dash?.entriesFor(kind) ?? const <MeasurementEntry>[];
    final todayLatest = kindEntries
        .where((e) => e.date == state.today)
        .firstOrNull;
    final targetWeightKg =
        dash?.targetWeightKg ?? state.profile.targetWeightKg;
    final busy = state.measurementWriteBusy;

    final accentColor = _accentFor(tokens, kind);
    final accentSoftColor = _accentSoftFor(tokens, kind);
    final topFadeColor = tokens.ambientGradient(kind.wash).colors.first;
    final pendingDelete = state.pendingMeasurementDeletion;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final undoBottom =
        (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;

    final visibleHistory = _showAllHistory || kindEntries.length <= 5
        ? kindEntries
        : kindEntries.take(5).toList();

    return Stack(
      children: [
        RefreshIndicator(
          color: tokens.charcoal,
          onRefresh: () =>
              ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              BodyTraceTokens.pagePaddingH,
              12,
              BodyTraceTokens.pagePaddingH,
              118,
            ),
            children: [
              // Clean single-CTA header: zero subtitle clutter or mismatched buttons.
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
                  _HeaderActionPill(
                    label: '+ 记一笔',
                    enabled: !busy,
                    onTap: () => _openCreateSheet(),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Proposal C · 3-Column Multi-Metric Bento Pocket
              Row(
                children: [
                  for (var i = 0; i < MeasurementKind.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 9),
                    Expanded(
                      child: _MetricPocketCard(
                        kind: MeasurementKind.values[i],
                        active: MeasurementKind.values[i] == kind,
                        latest: dash?.latestFor(MeasurementKind.values[i]),
                        previous: dash?.previousFor(MeasurementKind.values[i]),
                        accentColor: _accentFor(
                          tokens,
                          MeasurementKind.values[i],
                        ),
                        onTap: () {
                          final tapped = MeasurementKind.values[i];
                          if (tapped != kind) {
                            HapticFeedback.selectionClick();
                            widget.onKindChanged(tapped);
                          }
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),

              // Unified Focus Hero + Safe Actions + Interactive Trend Chart Card
              AiryCard(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        StickerHero(
                          assetPath: _stickerFor(kind),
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
                                  color: latest == null
                                      ? tokens.pill
                                      : accentSoftColor,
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
                                kind: kind,
                                latest: latest,
                                entries: kindEntries,
                                targetWeightKg: targetWeightKg,
                                range: state.measurementRange,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Contextual safe action pills (never silently write on stray taps)
                    _buildActionRow(
                      tokens: tokens,
                      kind: kind,
                      todayLatest: todayLatest,
                      accentColor: accentColor,
                      accentSoftColor: accentSoftColor,
                      busy: busy,
                      today: state.today,
                    ),

                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 12),

                    BodyTrendChart(
                      today: state.today,
                      range: state.measurementRange,
                      kind: kind,
                      entries: kindEntries,
                      accentColor: accentColor,
                      accentSoftColor: accentSoftColor,
                      targetWeightKg: targetWeightKg,
                      rangeBusy: state.measurementRangeBusy,
                      selectedDate: _selectedChartDate,
                      onSelectDate: (d) =>
                          setState(() => _selectedChartDate = d),
                      onRangeChanged: _changeRange,
                      bpFilter: _bpFilter,
                      onBpFilterChanged: (f) => setState(() {
                        _bpFilter = f;
                        _selectedChartDate = null;
                      }),
                      onCreateFirst: () => _openCreateSheet(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Dedicated Breathing Workout Entry Card (visible above the fold)
              _WorkoutEntryCard(onTap: () => openWorkouts(context)),
              const SizedBox(height: 12),

              // Hairline-separated History Card with tap-to-edit & undoable delete
              AiryCard(
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${kind.label}记录',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${kindEntries.length} 笔',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                        const Spacer(),
                        if (kindEntries.isNotEmpty)
                          Text(
                            '点按可编辑',
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.inkMuted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (kindEntries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Center(
                          child: Text(
                            '还没有${kind.label}记录，点上方「+ 记一笔」开始。',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                      )
                    else ...[
                      for (var i = 0; i < visibleHistory.length; i++) ...[
                        if (i > 0) const Divider(),
                        _MeasurementRow(
                          entry: visibleHistory[i],
                          enabled: !busy,
                          onTap: () => _openEditSheet(visibleHistory[i]),
                          onDelete: () => _stageDelete(visibleHistory[i]),
                        ),
                      ],
                      if (kindEntries.length > 5) ...[
                        const Divider(),
                        TextButton(
                          onPressed: () => setState(
                            () => _showAllHistory = !_showAllHistory,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: tokens.inkSecondary,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            minimumSize: const Size(0, 36),
                          ),
                          child: Text(
                            _showAllHistory
                                ? '收起记录'
                                : '展开全部 ${kindEntries.length} 笔记录',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // Subtle 12pt top pastel dissolve matching SupplementsScreen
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

        // Floating Charcoal Undo Bar for staged measurement deletion
        if (pendingDelete != null)
          Positioned(
            left: 20,
            right: 20,
            bottom: undoBottom,
            child: _MeasurementUndoBar(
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

  Widget _buildMicroMetaLine({
    required BuildContext context,
    required MeasurementKind kind,
    required MeasurementEntry? latest,
    required List<MeasurementEntry> entries,
    required double? targetWeightKg,
    required String range,
  }) {
    final tokens = context.tokens;

    if (kind == MeasurementKind.weight) {
      final curr = latest?.numericValue;
      final diffText = (curr != null && targetWeightKg != null)
          ? () {
              final d = curr - targetWeightKg;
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
                : '修改目标体重，当前 ${targetWeightKg.toStringAsFixed(1)} kg',
            child: GestureDetector(
              onTap: _openTargetWeightSheet,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      targetWeightKg == null
                          ? '设置目标体重'
                          : '目标 ${targetWeightKg.toStringAsFixed(1)} kg',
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
      return Text(
        '$range天均值 $avgStr  ·  共 ${entries.length} 笔',
        style: TextStyle(
          fontSize: 11.5,
          color: tokens.inkMuted,
          fontFeatures: AppTheme.tabularNums,
        ),
      );
    }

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

  Widget _buildActionRow({
    required BodyTraceTokens tokens,
    required MeasurementKind kind,
    required MeasurementEntry? todayLatest,
    required Color accentColor,
    required Color accentSoftColor,
    required bool busy,
    required String today,
  }) {
    if (kind == MeasurementKind.bloodPressure) {
      return Row(
        children: [
          Expanded(
            child: _ActionCapsule(
              label: '记晨间血压',
              bg: tokens.pill,
              fg: tokens.inkPrimary,
              enabled: !busy,
              onTap: () => _openCreateSheet(initialBpPeriod: BpPeriod.morning),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ActionCapsule(
              label: '记夜间血压',
              bg: tokens.blueSoft,
              fg: tokens.blue,
              enabled: !busy,
              onTap: () => _openCreateSheet(initialBpPeriod: BpPeriod.evening),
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
            child: _ActionCapsule(
              label: '修改今日',
              bg: tokens.pill,
              fg: tokens.inkPrimary,
              enabled: !busy,
              onTap: () => _openEditSheet(todayLatest),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: _ActionCapsule(
            label: '精准录入',
            bg: accentSoftColor,
            fg: accentColor,
            enabled: !busy,
            onTap: () => _openCreateSheet(),
          ),
        ),
        const SizedBox(width: 8),
        _ActionCapsule(
          label: todayLatest == null ? '补记往日' : '补记',
          bg: tokens.pill,
          fg: tokens.inkSecondary,
          enabled: !busy,
          horizontalPadding: 14,
          onTap: () => _openCreateSheet(initialDate: yesterday),
        ),
      ],
    );
  }

  String _deltaDescription(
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

  String _signedInt(int v) => v > 0 ? '+$v' : '$v';
}

class _HeaderActionPill extends StatelessWidget {
  const _HeaderActionPill({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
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

class _MetricPocketCard extends StatelessWidget {
  const _MetricPocketCard({
    required this.kind,
    required this.active,
    required this.latest,
    required this.previous,
    required this.accentColor,
    required this.onTap,
  });

  final MeasurementKind kind;
  final bool active;
  final MeasurementEntry? latest;
  final MeasurementEntry? previous;
  final Color accentColor;
  final VoidCallback onTap;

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
          boxShadow: active ? BodyTraceTokens.airyCardShadow : null,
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

class _ActionCapsule extends StatelessWidget {
  const _ActionCapsule({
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

class _WorkoutEntryCard extends StatelessWidget {
  const _WorkoutEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      radius: BodyTraceTokens.miniCardRadius,
      gradient: tokens.mealPouchGradient('lunch'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Row(
        children: [
          const StickerHero(
            assetPath: StickerAssets.workout,
            size: 46,
            showSparkles: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '力量训练',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.sageSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '训练手账',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.sage,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '记录动作组数、容量走势与周复盘',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: tokens.inkMuted,
          ),
        ],
      ),
    );
  }
}

class _MeasurementRow extends StatelessWidget {
  const _MeasurementRow({
    required this.entry,
    required this.enabled,
    required this.onTap,
    required this.onDelete,
  });

  final MeasurementEntry entry;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final subParts = <String>[
      if (entry.time != null && entry.time!.isNotEmpty) entry.time!,
      if (entry.period != null) entry.period!.label,
      if (entry.note != null && entry.note!.isNotEmpty) entry.note!,
    ];

    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          BizDate.displayHeader(entry.date),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        if (subParts.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${entry.displayPrimaryValue} ${entry.kind.unit}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        IconButton(
          onPressed: enabled ? onDelete : null,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 18,
            color: tokens.inkMuted,
          ),
          tooltip: '删除这条记录',
        ),
      ],
    );
  }
}

class _MeasurementUndoBar extends StatelessWidget {
  const _MeasurementUndoBar({required this.entry, required this.onUndo});

  final MeasurementEntry entry;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: tokens.charcoal,
      borderRadius: BorderRadius.circular(999),
      elevation: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        decoration: BoxDecoration(
          color: tokens.charcoal,
          borderRadius: BorderRadius.circular(999),
          boxShadow: BodyTraceTokens.floatingDockShadow,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '已删除 ${BizDate.displayMonthDay(entry.date)} 的${entry.kind.label}记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkOnDark,
                ),
              ),
            ),
            TextButton(
              onPressed: onUndo,
              style: TextButton.styleFrom(
                foregroundColor: tokens.honey,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '撤销',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
