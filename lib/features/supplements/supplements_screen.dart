import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/supplement_helper.dart';
import 'supplement_editor_sheet.dart';
import 'supplement_habit_matrix.dart';
import '../../core/models/supplement_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';

import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';

enum _SupplementsView { today, library, calendar }

/// Screen 06 · 每日补剂（`wash-yellow`）.
class SupplementsScreen extends ConsumerStatefulWidget {
  const SupplementsScreen({super.key});

  @override
  ConsumerState<SupplementsScreen> createState() => _SupplementsScreenState();
}

class _SupplementsScreenState extends ConsumerState<SupplementsScreen> {
  _SupplementsView _view = _SupplementsView.today;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final dash = state.supplements;
    final date = state.selectedDate;
    final canWrite =
        dash?.date == date && !state.busy && !state.supplementWriteBusy;
    final dayLabel = date == state.today
        ? '今日打卡'
        : '${BizDate.displayMonthDay(date)}补记';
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

    // Find first slot with pending items for the signature batch CTA pill.
    SupplementSlot? nextBatchSlot;
    List<(SupplementItem, double)> nextBatchPending = const [];
    for (final slot in SupplementSlot.values) {
      final list = slotPlan[slot];
      if (list == null || dash == null) continue;
      final pending = list.where((pair) {
        return !dash.intakes.any(
          (i) => i.supplementId == pair.$1.id && i.slot == slot,
        );
      }).toList();
      if (pending.isNotEmpty) {
        nextBatchSlot = slot;
        nextBatchPending = pending;
        break;
      }
    }

    final recent7 = dash == null
        ? const <SupplementRecentDay>[]
        : (dash.recentDays.length > 7
              ? dash.recentDays.sublist(dash.recentDays.length - 7)
              : dash.recentDays);

    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final library = _view == _SupplementsView.library;
    final asNeeded =
        dash?.supplements
            .where((s) => s.isActive && s.mode == SupplementMode.asNeeded)
            .toList() ??
        [];
    final logs = dash?.intakes ?? const <SupplementIntake>[];

    return RefreshIndicator(
      color: tokens.charcoal,
      onRefresh: () =>
          ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '每日补剂',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '不计入热量统计 · 按时段轻松打完',
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                ],
              ),
              const Spacer(),
              GestureDetector(
                onTap: canWrite
                    ? () => library
                          ? showSupplementEditor(context)
                          : _openAdhocSheet(context, date, dayLabel)
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: library ? tokens.charcoal : tokens.card,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: BodyTraceTokens.airyCardShadow,
                  ),
                  child: Text(
                    library ? '+ 新建补剂' : '+ 临时服用',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: library ? tokens.inkOnDark : tokens.inkPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          Center(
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
          const SizedBox(height: 16),

          Center(
            child: Column(
              children: [
                StickerHero(
                  assetPath: StickerAssets.supplements,
                  size: 114,
                  sparkleColor: tokens.honey,
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '$completedTotal',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                    Text(
                      ' / $plannedTotal 已服用',
                      style: TextStyle(
                        fontSize: 15,
                        color: tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_view == _SupplementsView.today) ...[
            // 7-day honey dot strip + batch CTA
            AiryCard(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final day in recent7)
                        Column(
                          children: [
                            Text(
                              BizDate.shortWeekday(day.date),
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.inkMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: day.isFullyDone
                                    ? tokens.honey
                                    : day.isPartial
                                    ? tokens.honey.withValues(alpha: 0.42)
                                    : tokens.hairline,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  if (nextBatchSlot != null) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: !canWrite
                            ? null
                            : () {
                                HapticFeedback.mediumImpact();
                                _submit(
                                  () => ref
                                      .read(
                                        bodyTraceControllerProvider.notifier,
                                      )
                                      .completeSlotSupplements(
                                        nextBatchSlot!,
                                        nextBatchPending,
                                        date: date,
                                      ),
                                );
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.charcoal,
                          foregroundColor: tokens.inkOnDark,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          '一键打完${nextBatchSlot.label}（${nextBatchPending.length} 项）',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Grouped pure-white slot cards
            for (final slot in SupplementSlot.values)
              if (slotPlan[slot] != null && slotPlan[slot]!.isNotEmpty) ...[
                _SupplementSlotCard(
                  slot: slot,
                  items: slotPlan[slot]!,
                  intakes: dash?.intakes ?? const [],
                  onToggle: !canWrite
                      ? null
                      : (supp, qty, existing) {
                          HapticFeedback.lightImpact();
                          _submit(
                            () => ref
                                .read(bodyTraceControllerProvider.notifier)
                                .toggleSupplementCheckIn(
                                  date: date,
                                  supplement: supp,
                                  slot: slot,
                                  quantity: qty,
                                  existingIntake: existing,
                                ),
                          );
                        },
                ),
                const SizedBox(height: 12),
              ],

            if (asNeeded.isNotEmpty)
              AiryCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '按需常备',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    ...asNeeded.map((s) {
                      final retry = ctrl.hasPendingAsNeeded(s.id, date);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.name),
                        subtitle: Text(
                          '${formatSupplementDose(s.defaultQuantity, s.unit, s.spec)} · 已服 ${logs.where((e) => e.supplementId == s.id).length} 次',
                        ),
                        trailing: TextButton(
                          onPressed: canWrite
                              ? () => _submit(
                                  () => ctrl.recordAsNeeded(
                                    s,
                                    date,
                                    retry: retry,
                                  ),
                                )
                              : null,
                          child: Text(retry ? '重试上次' : '+ 记一次'),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            if (logs.isNotEmpty) ...[
              const SizedBox(height: 12),
              AiryCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '服用记录',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final e in logs)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.name),
                        subtitle: Text(
                          '${e.slot.label} · ${formatSupplementDose(e.quantity, e.unit, e.spec)}',
                        ),
                        trailing: TextButton(
                          onPressed: canWrite
                              ? () =>
                                    _submit(() => ctrl.undoSupplementIntake(e))
                              : null,
                          child: const Text('撤销'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ] else if (dash != null && library) ...[
            if (dash.supplements.isEmpty)
              AiryCard(
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final p in supplementTemplates)
                      ActionChip(
                        label: Text(p.name),
                        side: BorderSide.none,
                        onPressed: () =>
                            showSupplementEditor(context, template: p),
                      ),
                  ],
                ),
              ),
            for (final group in ['常规计划', '按需常备', '已暂停'])
              if (dash.supplements.any((s) => _group(s) == group))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AiryCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        for (final s in dash.supplements.where(
                          (s) => _group(s) == group,
                        ))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(s.name),
                            subtitle: Text(
                              [
                                formatSupplementDose(
                                  s.defaultQuantity,
                                  s.unit,
                                  s.spec,
                                ),
                                if (s.mode == SupplementMode.scheduled) ...[
                                  s.schedule
                                      .map((e) => e.slot.label)
                                      .join(' · '),
                                  formatWeekdaysLabel(s.weekdays),
                                ],
                              ].join('\n'),
                            ),
                            onTap: canWrite
                                ? () => showSupplementEditor(context, item: s)
                                : null,
                            trailing: TextButton(
                              onPressed: canWrite
                                  ? () => _submit(
                                      () => ctrl.setSupplementPaused(
                                        s,
                                        s.isActive,
                                      ),
                                    )
                                  : null,
                              child: Text(s.isActive ? '暂停' : '恢复'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
          ] else if (dash != null)
            SupplementHabitMatrix(dashboard: dash),
        ],
      ),
    );
  }

  String _group(SupplementItem s) => !s.isActive
      ? '已暂停'
      : s.mode == SupplementMode.asNeeded
      ? '按需常备'
      : '常规计划';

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
    BuildContext context,
    String date,
    String dayLabel,
  ) async {
    final tokens = context.tokens;
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(text: '片');

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '记录临时服用 · $dayLabel',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(hintText: '补剂名称，例如：维 C 泡腾片'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: '数量'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      decoration: const InputDecoration(labelText: '单位'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.charcoal,
                  foregroundColor: tokens.inkOnDark,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const StadiumBorder(),
                ),
                child: const Text('记录服用'),
              ),
            ],
          ),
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
  }
}

class _SupplementSlotCard extends StatelessWidget {
  const _SupplementSlotCard({
    required this.slot,
    required this.items,
    required this.intakes,
    required this.onToggle,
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dotColor = slot == SupplementSlot.bedtime
        ? tokens.lavender
        : slot == SupplementSlot.breakfast
        ? tokens.honey
        : tokens.sage;

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                slot.label,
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
                final (supp, qty) = items[i];
                final existing = intakes
                    .where((e) => e.supplementId == supp.id && e.slot == slot)
                    .firstOrNull;
                final done = existing != null;

                return InkWell(
                  onTap: onToggle == null
                      ? null
                      : () => onToggle!(supp, qty, existing),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: [
                        AnimatedContainer(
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
                                  color: done
                                      ? tokens.inkMuted
                                      : tokens.inkPrimary,
                                  decoration: done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if ((existing == null ? supp.spec : existing.spec)
                                      ?.isNotEmpty ==
                                  true)
                                Text(
                                  (existing == null
                                      ? supp.spec
                                      : existing.spec)!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          '${formatQuantity(existing?.quantity ?? qty)} ${existing?.unit ?? supp.unit}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkSecondary,
                            fontFeatures: AppTheme.tabularNums,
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
    );
  }
}
