import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/supplement_helper.dart';
import '../../core/models/supplement_models.dart';
import '../../core/network/api_client.dart';
import '../../core/notifications/supplement_reminder_models.dart';
import '../../core/notifications/supplement_reminder_provider.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import 'supplement_editor_sheet.dart';
import 'supplement_habit_matrix.dart';
import 'supplement_reminder_sheet.dart';
import 'supplement_style.dart';

enum _SupplementsView { today, library, calendar }

const _adhocPresets = [
  (name: '维 C 泡腾片', qty: '1', unit: '片'),
  (name: '电解质冲剂', qty: '1', unit: '袋'),
  (name: '益生菌', qty: '1', unit: '粒'),
];

/// Screen 06 · 每日补剂（`wash-yellow`，昼夜节律流方案）.
class SupplementsScreen extends ConsumerStatefulWidget {
  const SupplementsScreen({super.key});

  @override
  ConsumerState<SupplementsScreen> createState() => _SupplementsScreenState();
}

class _SupplementsScreenState extends ConsumerState<SupplementsScreen> {
  _SupplementsView _view = _SupplementsView.today;
  bool _regularLogsExpanded = false;
  bool _pickingDate = false;

  Future<void> _pickDate(String selectedDate, String today) async {
    if (_pickingDate) return;
    _pickingDate = true;
    HapticFeedback.selectionClick();
    try {
      final picked = await pickPastBizDate(
        context,
        initialDate: selectedDate,
        today: today,
      );
      if (picked == null || !mounted) return;
      if (_view != _SupplementsView.today) {
        setState(() => _view = _SupplementsView.today);
      }
      final currentSelected = ref.read(bodyTraceControllerProvider).selectedDate;
      if (picked == currentSelected) return;
      await ref.read(bodyTraceControllerProvider.notifier).selectDate(picked);
    } finally {
      _pickingDate = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    ref.listen<SupplementReminderTapEvent?>(
      supplementReminderControllerProvider.select((s) => s.lastConsumedTap),
      (prev, next) {
        if (next != null &&
            next.id != prev?.id &&
            _view != _SupplementsView.today) {
          setState(() => _view = _SupplementsView.today);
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
    final state = ref.watch(bodyTraceControllerProvider);
    final dash = state.supplements;
    final date = state.selectedDate;
    final canWrite =
        dash?.date == date && !state.busy && !state.supplementWriteBusy;
    final isToday = date == state.today;
    final dayLabel = isToday ? '今日打卡' : '${BizDate.displayMonthDay(date)}补记';
    final weekday = BizDate.weekdayMonday0(date);

    // Group active scheduled supplements by slot.
    final slotPlan = <SupplementSlot, List<(SupplementItem, double)>>{};
    int plannedTotal = 0;
    int completedTotal = 0;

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

    // Split logs into supplementary (adhoc / as-needed / deleted snapshots) vs
    // regular scheduled check-ins already toggleable inside the slot cards.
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
          onRefresh: () =>
              ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
            children: [
              // Top header: title + quick actions + date selector strip.
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '每日补剂',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _TopActionPill(
                        label: '临时',
                        filled: false,
                        onTap: canWrite
                            ? () => _openAdhocSheet(
                                context,
                                date: date,
                                isToday: isToday,
                              )
                            : null,
                      ),
                      const SizedBox(width: 8),
                      _TopActionPill(
                        label: '+ 新建',
                        filled: true,
                        onTap: canWrite
                            ? () => showSupplementEditor(context)
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _DateSelectorPill(
                        key: const ValueKey('supplements-date-picker-pill'),
                        label: isToday
                            ? '今日 ▾'
                            : '${BizDate.displayMonthDay(date)} ▾',
                        onTap: () => _pickDate(date, state.today),
                      ),
                      if (!isToday)
                        BodyTraceSoftChip(
                          key: const ValueKey('supplements-back-today-pill'),
                          label: '回今天',
                          selected: true,
                          fontSize: 11.5,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4.5,
                          ),
                          onTap: () {
                            if (_view != _SupplementsView.today) {
                              setState(() => _view = _SupplementsView.today);
                            }
                            unawaited(ctrl.selectDate(state.today));
                          },
                        ),
                      _ReminderEntryPill(
                        key: const ValueKey('supplements-reminder-pill'),
                        enabled: reminderBadge.$1,
                        mode: reminderBadge.$2,
                        eveningTime: reminderBadge.$3,
                        enabledSlotCount: reminderBadge.$4,
                        permissionStatus: reminderBadge.$5,
                        onTap: () => showSupplementReminderSheet(context),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 3-way top segmented switch.
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SegmentedPill<_SupplementsView>(
                    selected: _view,
                    onChanged: (next) => setState(() => _view = next),
                    items: [
                      (_SupplementsView.today, dayLabel),
                      (_SupplementsView.library, '补剂库'),
                      (_SupplementsView.calendar, '习惯月历'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              if (_view == _SupplementsView.today) ...[
                // Compact horizontal Hero Banner: sticker + 4pt honey progress
                // thread + integrated 7-day rhythm strip.
                _RhythmHeroBanner(
                  completed: completedTotal,
                  planned: plannedTotal,
                  recent7: recent7,
                  todayDate: dash?.today ?? state.today,
                  selectedDate: date,
                  onSelectDate: (ymd) => unawaited(ctrl.selectDate(ymd)),
                ),
                const SizedBox(height: 14),

                // Grouped rhythm slot cards with inline batch CTA pills.
                for (final slot in SupplementSlot.values)
                  if (slotPlan[slot] != null && slotPlan[slot]!.isNotEmpty) ...[
                    _SupplementSlotCard(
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

                // Empty guidance when no scheduled items exist for this day.
                if (dash != null &&
                    slotPlan.isEmpty &&
                    asNeeded.isEmpty &&
                    logs.isEmpty) ...[
                  _EmptySupplementsCard(
                    enabled: canWrite,
                    onPickTemplate: (template) =>
                        showSupplementEditor(context, template: template),
                  ),
                  const SizedBox(height: 12),
                ],

                // As-needed quick check-in card (custom hairline rows).
                if (asNeeded.isNotEmpty) ...[
                  _AsNeededCard(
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

                // Supplementary (adhoc / as-needed / orphaned snapshot) logs.
                if (extraLogs.isNotEmpty) ...[
                  _IntakeLogCard(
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

                // Regular scheduled check-ins collapsed into a whisper-light
                // drawer so they never visually duplicate the slot cards above.
                if (regularLogs.isNotEmpty)
                  _CollapsibleRegularLogsCard(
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
              ] else if (dash != null &&
                  _view == _SupplementsView.library) ...[
                _SupplementLibraryView(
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
                    setState(() => _view = _SupplementsView.today);
                    unawaited(ctrl.selectDate(ymd));
                  },
                ),
              ],
            ],
          ),
        ),
        // Subtle top pastel fade so scrolled cards dissolve softly instead of
        // clipping flat under the status bar.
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

  Future<void> _submit(Future<void> Function() save) async {
    try {
      await save();
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '提交失败，请重试。';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _openAdhocSheet(
    BuildContext context, {
    required String date,
    required bool isToday,
  }) async {
    final tokens = context.tokens;
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(text: '片');
    final dayText = isToday ? '今天' : BizDate.displayMonthDay(date);

    bool? confirmed;
    try {
      confirmed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          String? errorText;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              return BodyTraceSheetFrame(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '记录临时服用',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$dayText · 不改动常规计划清单',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        BodyTraceSheetCloseButton(
                          onTap: () => Navigator.of(sheetCtx).pop(false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 7),
                      child: Text(
                        '快捷填充',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final preset in _adhocPresets)
                          BodyTraceSoftChip(
                            label: preset.name,
                            selected: nameCtrl.text.trim() == preset.name,
                            onTap: () => setSheetState(() {
                              nameCtrl.text = preset.name;
                              qtyCtrl.text = preset.qty;
                              unitCtrl.text = preset.unit;
                              errorText = null;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    BodyTraceLabeledField(
                      label: '补剂名称',
                      controller: nameCtrl,
                      hintText: '例如：维 C 泡腾片、电解质',
                      maxLength: 80,
                      onChanged: (_) {
                        if (errorText != null) {
                          setSheetState(() => errorText = null);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: BodyTraceLabeledField(
                            label: '数量',
                            controller: qtyCtrl,
                            tabularNumbers: true,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) {
                              if (errorText != null) {
                                setSheetState(() => errorText = null);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: BodyTraceLabeledField(
                            label: '单位',
                            controller: unitCtrl,
                            maxLength: 16,
                          ),
                        ),
                      ],
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorText!,
                        style: TextStyle(fontSize: 12, color: tokens.coral),
                      ),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () {
                        final name = nameCtrl.text.trim();
                        final qty = double.tryParse(qtyCtrl.text.trim());
                        if (name.isEmpty) {
                          setSheetState(() => errorText = '请填写补剂名称。');
                          return;
                        }
                        if (qty == null || !qty.isFinite || qty <= 0) {
                          setSheetState(() => errorText = '请填写大于 0 的数量。');
                          return;
                        }
                        Navigator.of(sheetCtx).pop(true);
                      },
                      child: const Text('记录本次服用'),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );

      if (confirmed != true || !mounted) return;
      final name = nameCtrl.text.trim();
      final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1;
      final unit = unitCtrl.text.trim().isEmpty ? '粒' : unitCtrl.text.trim();
      if (name.isEmpty || qty <= 0) return;

      await _submit(
        () => ref
            .read(bodyTraceControllerProvider.notifier)
            .recordAdhocSupplement(
              date: date,
              name: name,
              quantity: qty,
              unit: unit,
            ),
      );
    } finally {
      nameCtrl.dispose();
      qtyCtrl.dispose();
      unitCtrl.dispose();
    }
  }
}

class _TopActionPill extends StatelessWidget {
  const _TopActionPill({
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final enabled = onTap != null;
    final bg = !enabled
        ? tokens.pillMuted
        : filled
        ? tokens.charcoal
        : tokens.card;
    final fg = !enabled
        ? tokens.inkMuted
        : filled
        ? tokens.inkOnDark
        : tokens.inkPrimary;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        boxShadow: filled || !enabled ? null : BodyTraceTokens.airyCardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: filled ? FontWeight.w600 : FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact open-air horizontal Hero combining the die-cut supplement sticker,
/// today's primary ratio, a 4pt honey progress thread, and the 7-day dot strip.
class _RhythmHeroBanner extends StatelessWidget {
  const _RhythmHeroBanner({
    required this.completed,
    required this.planned,
    required this.recent7,
    required this.todayDate,
    required this.selectedDate,
    required this.onSelectDate,
  });

  final int completed;
  final int planned;
  final List<SupplementRecentDay> recent7;
  final String todayDate;
  final String selectedDate;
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
                // 4pt ultra-thin honey progress thread (`docs/design.md`).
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
                        _MiniDayDot(
                          key: ValueKey('supplement-mini-day-${day.date}'),
                          day: day,
                          isToday: day.date == todayDate,
                          isSelected: day.date == selectedDate,
                          onTap:
                              BizDate.isFuture(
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

class _MiniDayDot extends StatelessWidget {
  const _MiniDayDot({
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

class _SupplementSlotCard extends StatelessWidget {
  const _SupplementSlotCard({
    required this.slot,
    required this.items,
    required this.intakes,
    required this.onToggle,
    required this.onBatchComplete,
  });

  final SupplementSlot slot;
  final List<(SupplementItem, double)> items;
  final List<SupplementIntake> intakes;
  final void Function(
    SupplementItem supplement,
    double quantity,
    SupplementIntake? existing,
  )?
  onToggle;
  final void Function(List<(SupplementItem, double)> pending)? onBatchComplete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final visual = SupplementSlotStyle.of(slot, tokens);

    final pending = <(SupplementItem, double)>[];
    for (final pair in items) {
      final done = intakes.any(
        (e) => e.supplementId == pair.$1.id && e.slot == slot,
      );
      if (!done) pending.add(pair);
    }
    final doneCount = items.length - pending.length;
    final allDone = pending.isEmpty;

    return AiryCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Soft horizontal pastel slot header with inline batch CTA pill.
          Container(
            padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: const [0.0, 0.72, 1.0],
                colors: [visual.soft, tokens.card, tokens.card],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: tokens.card,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(visual.icon, size: 13.5, color: visual.accent),
                ),
                const SizedBox(width: 8),
                Text(
                  slot.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '$doneCount/${items.length}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const Spacer(),
                if (!allDone)
                  Material(
                    color: onBatchComplete == null
                        ? tokens.pillMuted
                        : tokens.charcoal,
                    borderRadius: BorderRadius.circular(999),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onBatchComplete == null
                          ? null
                          : () => onBatchComplete!(pending),
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5.5,
                        ),
                        child: Text(
                          '打完本段 (${pending.length})',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: onBatchComplete == null
                                ? tokens.inkMuted
                                : tokens.inkOnDark,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.sageSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '已全部完成',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tokens.sage,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Checklist rows separated by #F1EFEA hairlines.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  Builder(
                    builder: (_) {
                      final (supp, qty) = items[i];
                      final existing = intakes
                          .where(
                            (e) => e.supplementId == supp.id && e.slot == slot,
                          )
                          .firstOrNull;
                      final done = existing != null;
                      final spec = existing == null ? supp.spec : existing.spec;

                      return InkWell(
                        onTap: onToggle == null
                            ? null
                            : () => onToggle!(supp, qty, existing),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11.5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: done ? tokens.charcoal : tokens.pill,
                                  ),
                                  child: done
                                      ? Icon(
                                          Icons.check_rounded,
                                          size: 14,
                                          color: tokens.inkOnDark,
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      existing?.name ?? supp.name,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        height: 1.35,
                                        color: done
                                            ? tokens.inkMuted
                                            : tokens.inkPrimary,
                                        decoration: done
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    if (spec != null &&
                                        spec.trim().isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        spec,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          height: 1.45,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Text(
                                  '${formatQuantity(existing?.quantity ?? qty)} ${existing?.unit ?? supp.unit}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: done
                                        ? tokens.inkMuted
                                        : tokens.inkSecondary,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  if (i < items.length - 1) const Divider(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AsNeededCard extends StatelessWidget {
  const _AsNeededCard({
    required this.items,
    required this.logs,
    required this.canWrite,
    required this.isToday,
    required this.hasPendingRetry,
    required this.onRecord,
  });

  final List<SupplementItem> items;
  final List<SupplementIntake> logs;
  final bool canWrite;
  final bool isToday;
  final bool Function(String id) hasPendingRetry;
  final void Function(SupplementItem item, bool retry) onRecord;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: tokens.sage,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '按需常备',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < items.length; i++) ...[
            Builder(
              builder: (_) {
                final s = items[i];
                final retry = hasPendingRetry(s.id);
                final takenCount = logs
                    .where((e) => e.supplementId == s.id)
                    .length;
                final doseText = formatSupplementDose(
                  s.defaultQuantity,
                  s.unit,
                  s.spec,
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              takenCount > 0
                                  ? '$doseText · ${isToday ? '今日' : '当日'}已服 $takenCount 次'
                                  : doseText,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.inkMuted,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      BodyTraceSoftChip(
                        label: retry ? '重试上次' : '+ 记一次',
                        backgroundColor: retry ? tokens.honeySoft : tokens.pill,
                        foregroundColor: tokens.inkPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6.5,
                        ),
                        fontSize: 12,
                        onTap: canWrite ? () => onRecord(s, retry) : null,
                      ),
                    ],
                  ),
                );
              },
            ),
            if (i < items.length - 1) const Divider(),
          ],
        ],
      ),
    );
  }
}

class _IntakeLogCard extends StatelessWidget {
  const _IntakeLogCard({
    required this.title,
    required this.logs,
    required this.canWrite,
    required this.onUndo,
  });

  final String title;
  final List<SupplementIntake> logs;
  final bool canWrite;
  final ValueChanged<SupplementIntake> onUndo;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.inkSecondary,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < logs.length; i++) ...[
            _IntakeLogRow(
              intake: logs[i],
              canWrite: canWrite,
              onUndo: () => onUndo(logs[i]),
            ),
            if (i < logs.length - 1) const Divider(),
          ],
        ],
      ),
    );
  }
}

class _CollapsibleRegularLogsCard extends StatelessWidget {
  const _CollapsibleRegularLogsCard({
    required this.logs,
    required this.expanded,
    required this.canWrite,
    required this.onToggleExpand,
    required this.onUndo,
  });

  final List<SupplementIntake> logs;
  final bool expanded;
  final bool canWrite;
  final VoidCallback onToggleExpand;
  final ValueChanged<SupplementIntake> onUndo;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      radius: BodyTraceTokens.miniCardRadius,
      padding: EdgeInsets.fromLTRB(16, 10, 16, expanded ? 6 : 10),
      child: Column(
        children: [
          GestureDetector(
            onTap: onToggleExpand,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Text(
                    '已打卡明细（${logs.length} 条）',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.inkSecondary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    expanded ? '收起' : '展开核对',
                    style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: tokens.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: 8),
            const Divider(),
            for (var i = 0; i < logs.length; i++) ...[
              _IntakeLogRow(
                intake: logs[i],
                canWrite: canWrite,
                onUndo: () => onUndo(logs[i]),
              ),
              if (i < logs.length - 1) const Divider(),
            ],
          ],
        ],
      ),
    );
  }
}

class _IntakeLogRow extends StatelessWidget {
  const _IntakeLogRow({
    required this.intake,
    required this.canWrite,
    required this.onUndo,
  });

  final SupplementIntake intake;
  final bool canWrite;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final tag = intake.isAdhoc ? '临时服用' : intake.slot.label;
    final subtitle =
        '$tag · ${formatSupplementDose(intake.quantity, intake.unit, intake.spec)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  intake.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          BodyTraceSoftChip(
            label: '撤销',
            backgroundColor: tokens.pill,
            foregroundColor: tokens.inkSecondary,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
            fontSize: 11.5,
            onTap: canWrite ? onUndo : null,
          ),
        ],
      ),
    );
  }
}

class _EmptySupplementsCard extends StatelessWidget {
  const _EmptySupplementsCard({
    required this.enabled,
    required this.onPickTemplate,
  });

  final bool enabled;
  final ValueChanged<SupplementCreatePayload> onPickTemplate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '常用模板 · 轻点快速创建',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '挑选常吃的补剂，自动带入推荐剂量与时段',
            style: TextStyle(fontSize: 12, color: tokens.inkMuted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final p in supplementTemplates)
                BodyTraceSoftChip(
                  label: p.name,
                  onTap: enabled ? () => onPickTemplate(p) : null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SupplementLibraryView extends StatelessWidget {
  const _SupplementLibraryView({
    required this.supplements,
    required this.canWrite,
    required this.onCreateFromTemplate,
    required this.onEdit,
    required this.onTogglePause,
  });

  final List<SupplementItem> supplements;
  final bool canWrite;
  final ValueChanged<SupplementCreatePayload> onCreateFromTemplate;
  final ValueChanged<SupplementItem> onEdit;
  final ValueChanged<SupplementItem> onTogglePause;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (supplements.isEmpty) {
      return _EmptySupplementsCard(
        enabled: canWrite,
        onPickTemplate: onCreateFromTemplate,
      );
    }

    final scheduled = supplements
        .where((s) => s.isActive && s.mode == SupplementMode.scheduled)
        .toList();
    final asNeeded = supplements
        .where((s) => s.isActive && s.mode == SupplementMode.asNeeded)
        .toList();
    final paused = supplements.where((s) => !s.isActive).toList();

    final groups = [
      ('常规计划', scheduled),
      ('按需常备', asNeeded),
      ('已暂停', paused),
    ].where((g) => g.$2.isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '共 ${supplements.length} 项 · 常规 ${scheduled.length} · 按需 ${asNeeded.length}${paused.isNotEmpty ? ' · 暂停 ${paused.length}' : ''}',
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
              Text(
                '轻点条目编辑',
                style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
              ),
            ],
          ),
        ),
        for (final (title, list) in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${list.length} 项',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  _SupplementLibraryRow(
                    key: ValueKey('supplement-library-row-${list[i].id}'),
                    item: list[i],
                    canWrite: canWrite,
                    onTap: canWrite ? () => onEdit(list[i]) : null,
                    onTogglePause: canWrite
                        ? () => onTogglePause(list[i])
                        : null,
                  ),
                  if (i < list.length - 1) const Divider(),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _SupplementLibraryRow extends StatelessWidget {
  const _SupplementLibraryRow({
    super.key,
    required this.item,
    required this.canWrite,
    required this.onTap,
    required this.onTogglePause,
  });

  final SupplementItem item;
  final bool canWrite;
  final VoidCallback? onTap;
  final VoidCallback? onTogglePause;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final paused = !item.isActive;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: paused ? tokens.inkMuted : tokens.inkPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                BodyTraceSoftChip(
                  label: item.isActive ? '暂停' : '恢复',
                  backgroundColor: item.isActive
                      ? tokens.pill
                      : tokens.sageSoft,
                  foregroundColor: item.isActive
                      ? tokens.inkSecondary
                      : tokens.sage,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  fontSize: 11.5,
                  onTap: onTogglePause,
                ),
              ],
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (item.mode == SupplementMode.scheduled) ...[
                  for (final sc in item.schedule)
                    _SlotMetaPill(
                      slot: sc.slot,
                      quantity: sc.quantity,
                      unit: item.unit,
                      muted: paused,
                    ),
                  _NeutralMetaPill(label: formatWeekdaysLabel(item.weekdays)),
                ] else
                  _NeutralMetaPill(
                    label:
                        '按需 · ${formatQuantity(item.defaultQuantity)} ${item.unit}',
                  ),
              ],
            ),
            if (item.spec != null && item.spec!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.spec!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SlotMetaPill extends StatelessWidget {
  const _SlotMetaPill({
    required this.slot,
    required this.quantity,
    required this.unit,
    required this.muted,
  });

  final SupplementSlot slot;
  final double quantity;
  final String unit;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final visual = SupplementSlotStyle.of(slot, tokens);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
      decoration: BoxDecoration(
        color: muted ? tokens.pill : visual.soft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(
              color: muted ? tokens.inkMuted : visual.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '${visual.shortLabel} ${formatQuantity(quantity)}$unit',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: muted ? tokens.inkMuted : tokens.inkPrimary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ],
      ),
    );
  }
}

class _NeutralMetaPill extends StatelessWidget {
  const _NeutralMetaPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
      decoration: BoxDecoration(
        color: tokens.pill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: tokens.inkSecondary,
          fontFeatures: AppTheme.tabularNums,
        ),
      ),
    );
  }
}

class _DateSelectorPill extends StatelessWidget {
  const _DateSelectorPill({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        boxShadow: BodyTraceTokens.airyCardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 11.5,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tokens.inkPrimary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReminderEntryPill extends StatelessWidget {
  const _ReminderEntryPill({
    super.key,
    required this.enabled,
    required this.mode,
    required this.eveningTime,
    required this.enabledSlotCount,
    required this.permissionStatus,
    required this.onTap,
  });

  final bool enabled;
  final SupplementReminderMode mode;
  final ReminderTimeOfDay eveningTime;
  final int enabledSlotCount;
  final ReminderPermissionStatus permissionStatus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final denied = permissionStatus == ReminderPermissionStatus.denied;
    final unsupported =
        permissionStatus == ReminderPermissionStatus.unsupported;
    final active = enabled && !denied && !unsupported;
    final label = unsupported
        ? '提醒'
        : denied && enabled
        ? '通知未开'
        : !enabled
        ? '提醒'
        : mode == SupplementReminderMode.eveningDigest
        ? '晚间 ${eveningTime.formatted}'
        : enabledSlotCount > 0
        ? '$enabledSlotCount 段提醒'
        : '分时段提醒';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        boxShadow: BodyTraceTokens.airyCardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  active
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  size: 12.5,
                  color: denied && enabled
                      ? tokens.coral
                      : active
                      ? tokens.sage
                      : tokens.inkSecondary,
                ),
                const SizedBox(width: 4.5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: denied && enabled
                        ? tokens.coral
                        : active
                        ? tokens.inkPrimary
                        : tokens.inkSecondary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
