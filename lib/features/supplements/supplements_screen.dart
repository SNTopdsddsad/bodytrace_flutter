import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/supplement_models.dart';
import '../../core/notifications/supplement_reminder_models.dart';
import '../../core/notifications/supplement_reminder_provider.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import 'supplement_editor_sheet.dart';
import 'supplement_habit_matrix.dart';
import 'supplement_reminder_sheet.dart';
import 'widgets/adhoc_supplement_sheet.dart';
import 'widgets/supplement_intake_cards.dart';
import 'widgets/supplement_library_view.dart';
import 'widgets/supplement_rhythm_hero.dart';
import 'widgets/supplement_slot_card.dart';
import 'widgets/supplements_top_header.dart';

export 'widgets/adhoc_supplement_sheet.dart';
export 'widgets/supplement_intake_cards.dart';
export 'widgets/supplement_library_view.dart';
export 'widgets/supplement_rhythm_hero.dart';
export 'widgets/supplement_slot_card.dart';
export 'widgets/supplements_top_header.dart';

/// 「每日补剂」顶部分段切换模式：今日/历史打卡、补剂库管理、习惯月历。
enum SupplementsView { today, library, calendar }

/// Screen 06 · 每日补剂（`wash-yellow` 氛围页，昼夜节律流方案）。
///
/// 负责编排顶部快捷入口与日期/提醒胶囊、三段式视图切换器、琥珀鱼油贴纸完成度横幅、
/// 昼夜节律分时段打卡浮卡、按需常备与补充记录卡片、补剂库以及习惯月历。
class SupplementsScreen extends ConsumerStatefulWidget {
  const SupplementsScreen({super.key});

  /// 仅在 Debug / 测试断言下递增的主屏 `build` 计数器（Release 零开销），
  /// 用于自动化验证 4-Tab `.select(...)` 跨页面重建隔离。
  static int debugBuildCount = 0;

  @override
  ConsumerState<SupplementsScreen> createState() => _SupplementsScreenState();
}

class _SupplementsScreenState extends ConsumerState<SupplementsScreen> {
  SupplementsView _view = SupplementsView.today;
  bool _regularLogsExpanded = false;
  bool _pickingDate = false;

  /// 打开历史业务日期选择器（禁止未来日期），选中后自动切回打卡视图并刷新对应日期快照。
  Future<void> _pickDate(String selectedDate, String today) async {
    if (_pickingDate) return;
    _pickingDate = true;
    HapticFeedback.selectionClick();
    try {
      final dash = ref.read(bodyTraceControllerProvider).supplements;
      final recordedDates = <String>{
        if (dash != null) ...[
          for (final intake in dash.windowIntakes) intake.date,
          for (final intake in dash.intakes) intake.date,
        ],
      };
      final picked = await pickPastBizDate(
        context,
        initialDate: selectedDate,
        today: today,
        wash: AmbientWash.yellow,
        recordedDates: recordedDates,
        recordedLabel: '有补剂记录',
        confirmVerb: '查看',
      );
      if (picked == null || !mounted) return;
      if (_view != SupplementsView.today) {
        setState(() => _view = SupplementsView.today);
      }
      final currentSelected =
          ref.read(bodyTraceControllerProvider).selectedDate;
      if (picked == currentSelected) return;
      await ref.read(bodyTraceControllerProvider.notifier).selectDate(picked);
    } finally {
      _pickingDate = false;
    }
  }

  /// 统一包裹补剂写入操作并在异常时弹出友好浮动错误提示。
  Future<void> _submit(Future<void> Function() save) async {
    try {
      await save();
    } catch (error) {
      if (!mounted) return;
      showBodyTraceToast(
        context,
        formatUserError(error, fallback: '提交失败，请重试。'),
        isError: true,
      );
    }
  }

  /// 打开「记录临时服用」底部表单并写入当日补充记录。
  Future<void> _openAdhocSheet({
    required String date,
    required bool isToday,
  }) async {
    final payload = await showAdhocSupplementSheet(
      context,
      date: date,
      isToday: isToday,
    );
    if (payload == null || !mounted) return;
    await _submit(
      () => ref
          .read(bodyTraceControllerProvider.notifier)
          .recordAdhocSupplement(
            date: date,
            name: payload.name,
            quantity: payload.quantity,
            unit: payload.unit,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    assert(() {
      SupplementsScreen.debugBuildCount++;
      return true;
    }());

    final tokens = context.tokens;
    ref.listen<SupplementReminderTapEvent?>(
      supplementReminderControllerProvider.select((s) => s.lastConsumedTap),
      (prev, next) {
        if (next != null &&
            next.id != prev?.id &&
            _view != SupplementsView.today) {
          setState(() => _view = SupplementsView.today);
        }
      },
    );

    final reminderBadge = ref.watch(
      supplementReminderControllerProvider.select(
        (s) => (
          s.preferences.masterEnabled,
          s.preferences.mode,
          s.preferences.eveningTime,
          s.preferences.enabledSlotCount,
          s.permissionStatus,
        ),
      ),
    );

    // 精细化 `.select` 订阅：仅监听补剂看板对象、业务日期、今日日期与补剂写入忙碌态。
    // 如此饮食记录、餐照上传、AI 营养草稿、食物库编辑、力量训练及身体指标修改均保持本页 0 次重建。
    final (dash, date, today, busy, supplementWriteBusy) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.supplements,
          s.selectedDate,
          s.today,
          s.busy,
          s.supplementWriteBusy,
        ),
      ),
    );

    final canWrite = dash?.date == date && !busy && !supplementWriteBusy;
    final isToday = date == today;
    final dayLabel = isToday ? '今日打卡' : '${BizDate.displayMonthDay(date)}补记';
    final weekday = BizDate.weekdayMonday0(date);

    // 按服用时段归组当日生效的常规排期补剂，并统计完成数与计划数。
    final slotPlan = <SupplementSlot, List<(SupplementItem, double)>>{};
    var plannedTotal = 0;
    var completedTotal = 0;

    if (dash != null) {
      for (final supp in dash.supplements) {
        if (supp.startDate != null && date.compareTo(supp.startDate!) < 0) {
          continue;
        }
        if (!supp.isScheduledOnWeekday(weekday)) continue;
        for (final item in supp.schedule) {
          plannedTotal++;
          slotPlan.putIfAbsent(item.slot, () => []).add((supp, item.quantity));
          final done = dash.intakes.any(
            (i) => i.supplementId == supp.id && i.slot == item.slot,
          );
          if (done) completedTotal++;
        }
      }
    }

    final recent7 = dash == null
        ? const <SupplementRecentDay>[]
        : (dash.recentDays.length > 7
              ? dash.recentDays.sublist(dash.recentDays.length - 7)
              : dash.recentDays);

    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final asNeeded =
        dash?.supplements
            .where((s) => s.isActive && s.mode == SupplementMode.asNeeded)
            .toList() ??
        const <SupplementItem>[];
    final logs = dash?.intakes ?? const <SupplementIntake>[];

    // 将打卡流水拆分为「额外补充记录（临时/按需/已删快照）」与「已在上方时段卡内展示的常规打卡」。
    bool isCoveredBySlotCard(SupplementIntake intake) {
      if (intake.isAdhoc || intake.supplementId == null) return false;
      final list = slotPlan[intake.slot];
      if (list == null) return false;
      return list.any((pair) => pair.$1.id == intake.supplementId);
    }

    final extraLogs = <SupplementIntake>[];
    final regularLogs = <SupplementIntake>[];
    for (final intake in logs) {
      if (isCoveredBySlotCard(intake)) {
        regularLogs.add(intake);
      } else {
        extraLogs.add(intake);
      }
    }

    final topFadeColor = tokens
        .ambientGradient(AmbientWash.yellow)
        .colors
        .first;

    return Stack(
      children: [
        RefreshIndicator(
          color: tokens.charcoal,
          onRefresh: ctrl.refreshAll,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
            children: [
              SupplementsTopHeader(
                selectedDate: date,
                isToday: isToday,
                canWrite: canWrite,
                reminderEnabled: reminderBadge.$1,
                reminderMode: reminderBadge.$2,
                reminderEveningTime: reminderBadge.$3,
                reminderEnabledSlotCount: reminderBadge.$4,
                reminderPermissionStatus: reminderBadge.$5,
                onOpenAdhoc: () =>
                    _openAdhocSheet(date: date, isToday: isToday),
                onCreateSupplement: () => showSupplementEditor(context),
                onPickDate: () => _pickDate(date, today),
                onBackToday: () {
                  if (_view != SupplementsView.today) {
                    setState(() => _view = SupplementsView.today);
                  }
                  unawaited(ctrl.selectDate(today));
                },
                onOpenReminder: () => showSupplementReminderSheet(context),
              ),
              const SizedBox(height: 12),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SegmentedPill<SupplementsView>(
                    selected: _view,
                    onChanged: (next) => setState(() => _view = next),
                    items: [
                      (SupplementsView.today, dayLabel),
                      (SupplementsView.library, '补剂库'),
                      (SupplementsView.calendar, '习惯月历'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              if (_view == SupplementsView.today) ...[
                SupplementRhythmHeroBanner(
                  completed: completedTotal,
                  planned: plannedTotal,
                  recent7: recent7,
                  todayDate: dash?.today ?? today,
                  selectedDate: date,
                  onSelectDate: (ymd) => unawaited(ctrl.selectDate(ymd)),
                ),
                const SizedBox(height: 14),
                for (final slot in SupplementSlot.values)
                  if (slotPlan[slot] != null && slotPlan[slot]!.isNotEmpty) ...[
                    SupplementSlotCard(
                      slot: slot,
                      items: slotPlan[slot]!,
                      intakes: logs,
                      onToggle: !canWrite
                          ? null
                          : (supp, qty, existing) {
                              HapticFeedback.lightImpact();
                              _submit(
                                () => ctrl.toggleSupplementCheckIn(
                                  date: date,
                                  supplement: supp,
                                  slot: slot,
                                  quantity: qty,
                                  existingIntake: existing,
                                ),
                              );
                            },
                      onBatchComplete: !canWrite
                          ? null
                          : (pending) {
                              HapticFeedback.mediumImpact();
                              _submit(
                                () => ctrl.completeSlotSupplements(
                                  slot,
                                  pending,
                                  date: date,
                                ),
                              );
                            },
                    ),
                    const SizedBox(height: 12),
                  ],
                if (dash != null &&
                    slotPlan.isEmpty &&
                    asNeeded.isEmpty &&
                    logs.isEmpty) ...[
                  EmptySupplementsCard(
                    enabled: canWrite,
                    onPickTemplate: (template) =>
                        showSupplementEditor(context, template: template),
                  ),
                  const SizedBox(height: 12),
                ],
                if (asNeeded.isNotEmpty) ...[
                  SupplementAsNeededCard(
                    items: asNeeded,
                    logs: logs,
                    canWrite: canWrite,
                    isToday: isToday,
                    hasPendingRetry: (id) => ctrl.hasPendingAsNeeded(id, date),
                    onRecord: (s, retry) {
                      HapticFeedback.lightImpact();
                      _submit(() => ctrl.recordAsNeeded(s, date, retry: retry));
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                if (extraLogs.isNotEmpty) ...[
                  SupplementIntakeLogCard(
                    title: isToday ? '今日补充记录' : '当日补充记录',
                    logs: extraLogs,
                    canWrite: canWrite,
                    onUndo: (intake) {
                      HapticFeedback.lightImpact();
                      _submit(() => ctrl.undoSupplementIntake(intake));
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                if (regularLogs.isNotEmpty)
                  CollapsibleRegularLogsCard(
                    logs: regularLogs,
                    expanded: _regularLogsExpanded,
                    canWrite: canWrite,
                    onToggleExpand: () => setState(
                      () => _regularLogsExpanded = !_regularLogsExpanded,
                    ),
                    onUndo: (intake) {
                      HapticFeedback.lightImpact();
                      _submit(() => ctrl.undoSupplementIntake(intake));
                    },
                  ),
              ] else if (dash != null && _view == SupplementsView.library) ...[
                SupplementLibraryView(
                  supplements: dash.supplements,
                  canWrite: canWrite,
                  onCreateFromTemplate: (template) =>
                      showSupplementEditor(context, template: template),
                  onEdit: (item) => showSupplementEditor(context, item: item),
                  onTogglePause: (item) {
                    HapticFeedback.selectionClick();
                    _submit(() => ctrl.setSupplementPaused(item, item.isActive));
                  },
                ),
              ] else if (dash != null) ...[
                SupplementHabitMatrix(
                  dashboard: dash,
                  onSelectDate: (ymd) {
                    HapticFeedback.selectionClick();
                    setState(() => _view = SupplementsView.today);
                    unawaited(ctrl.selectDate(ymd));
                  },
                ),
              ],
            ],
          ),
        ),
        // 顶部 12pt 极淡暖黄渐变遮罩，让上滑卡片柔和消融在状态栏下方。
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
      ],
    );
  }
}
