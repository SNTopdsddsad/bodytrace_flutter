import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/supplement_helper.dart';
import '../../core/models/supplement_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import 'supplement_style.dart';

Future<void> showSupplementEditor(
  BuildContext context, {
  SupplementItem? item,
  SupplementCreatePayload? template,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => SupplementEditorSheet(item: item, template: template),
);

class SupplementEditorSheet extends ConsumerStatefulWidget {
  const SupplementEditorSheet({super.key, this.item, this.template});

  final SupplementItem? item;
  final SupplementCreatePayload? template;

  @override
  ConsumerState<SupplementEditorSheet> createState() => _EditorState();
}

class _EditorState extends ConsumerState<SupplementEditorSheet> {
  final name = TextEditingController(),
      qty = TextEditingController(),
      unit = TextEditingController(),
      spec = TextEditingController(),
      note = TextEditingController();
  final quantities = {
    for (final s in SupplementSlot.values) s: TextEditingController(),
  };
  final slots = <SupplementSlot>{}, days = <int>{};
  late SupplementMode mode;
  bool customDays = false, saving = false, syncDayIntakes = true;
  String? error;
  late final int session;

  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    session = ctrl.sessionGeneration;
    fill(
      widget.item != null
          ? SupplementCreatePayload.fromItem(widget.item!)
          : ctrl.pendingSupplementCreate?.original ??
                widget.template ??
                const SupplementCreatePayload(
                  name: '',
                  defaultQuantity: 1,
                  unit: '粒',
                  mode: SupplementMode.scheduled,
                  schedule: [
                    SupplementScheduleItem(
                      slot: SupplementSlot.breakfast,
                      quantity: 1,
                    ),
                  ],
                ),
    );
  }

  void fill(SupplementCreatePayload p) {
    name.text = p.name;
    qty.text = formatQuantity(p.defaultQuantity);
    unit.text = p.unit;
    spec.text = p.spec ?? '';
    note.text = p.note ?? '';
    mode = p.mode;
    slots.clear();
    days
      ..clear()
      ..addAll(p.weekdays ?? []);
    customDays = days.isNotEmpty && days.length < 7;
    for (final s in p.schedule) {
      slots.add(s.slot);
      quantities[s.slot]!.text = formatQuantity(s.quantity);
    }
    error = null;
  }

  @override
  void dispose() {
    for (final c in [name, qty, unit, spec, note, ...quantities.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<({SupplementIntake intake, SupplementSlot targetSlot})>
  _computeIntakeMigrations(SupplementDashboard? dash) {
    final item = widget.item;
    if (item == null || dash == null || mode != SupplementMode.scheduled) {
      return const [];
    }
    final orderedNewSlots = SupplementSlot.values
        .where((s) => slots.contains(s))
        .toList();
    if (orderedNewSlots.isEmpty) return const [];

    final dayIntakes = dash.intakes
        .where((e) => e.supplementId == item.id && !e.isAdhoc)
        .toList();
    if (dayIntakes.isEmpty) return const [];

    final orphaned = dayIntakes
        .where((e) => !slots.contains(e.slot))
        .toList();
    if (orphaned.isEmpty) return const [];

    final occupiedSlots = dayIntakes.map((e) => e.slot).toSet();
    final targetSlots = orderedNewSlots
        .where((s) => !occupiedSlots.contains(s))
        .toList();
    if (targetSlots.isEmpty) return const [];

    final count = math.min(orphaned.length, targetSlots.length);
    return [
      for (var i = 0; i < count; i++)
        (intake: orphaned[i], targetSlot: targetSlots[i]),
    ];
  }

  Future<void> save({bool remove = false}) async {
    if (saving || ctrl.sessionGeneration != session) return;
    final item = widget.item;
    if (remove) {
      final tokens = context.tokens;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: tokens.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: Text(
            '删除补剂？',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          content: Text(
            '将从个人清单移除，已记录的服用日志和当时的剂量会保留。',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: tokens.inkSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              style: TextButton.styleFrom(foregroundColor: tokens.inkSecondary),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              style: TextButton.styleFrom(foregroundColor: tokens.coral),
              child: const Text(
                '确认删除',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || ctrl.sessionGeneration != session) return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (remove) {
        await ctrl.deleteSupplement(item!);
      } else {
        double number(TextEditingController c) =>
            double.tryParse(c.text.trim()) ?? double.nan;
        if (mode == SupplementMode.scheduled && customDays && days.isEmpty) {
          throw const FormatException('请选择至少一天。');
        }
        final value = SupplementCreatePayload(
          name: name.text,
          defaultQuantity: number(qty),
          unit: unit.text,
          spec: spec.text,
          note: note.text,
          mode: mode,
          status: item?.status ?? 'active',
          weekdays: customDays ? days.toList() : null,
          schedule: mode == SupplementMode.scheduled
              ? [
                  for (final s in slots)
                    SupplementScheduleItem(
                      slot: s,
                      quantity: number(quantities[s]!),
                    ),
                ]
              : [],
        );
        if (item == null) {
          await ctrl.createSupplement(value);
        } else {
          final dash = ref.read(bodyTraceControllerProvider).supplements;
          final migrations = syncDayIntakes
              ? _computeIntakeMigrations(dash)
              : const <({SupplementIntake intake, SupplementSlot targetSlot})>[];
          await ctrl.updateSupplement(
            item,
            value,
            migrateIntakes: migrations,
          );
        }
      }
      if (mounted && ctrl.sessionGeneration == session) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is FormatException
              ? e.message
              : e is ApiException
              ? e.message
              : '保存失败，请重试。';
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _sectionLabel(String text) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: tokens.inkMuted,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(bodyTraceControllerProvider, (prev, next) {
      if (ctrl.sessionGeneration != session && mounted) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      }
    });

    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final dash = state.supplements;
    final item = widget.item;
    final activeSlots = SupplementSlot.values
        .where((s) => slots.contains(s))
        .toList();
    final migrations = _computeIntakeMigrations(dash);
    final migrationDayLabel = dash == null || dash.date == state.today
        ? '今日'
        : BizDate.displayMonthDay(dash.date);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .91,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle + refined sheet header.
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 14, 6),
                  child: Column(
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: tokens.pillMuted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item == null ? '新建补剂' : '编辑补剂',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                          BodyTraceSheetCloseButton(
                            onTap: saving ? null : () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Scrollable form body.
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (item == null) ...[
                          if (ctrl.pendingSupplementCreate != null)
                            Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.honeySoft,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                '上次提交结果待确认，保存时会先核对原记录。',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                            ),
                          _sectionLabel('常用模板 · 轻点预填'),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final p in supplementTemplates)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 7),
                                    child: BodyTraceSoftChip(
                                      label: p.name,
                                      selected: name.text.trim() == p.name,
                                      onTap: saving
                                          ? null
                                          : () => setState(() => fill(p)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        BodyTraceLabeledField(
                          label: '名称',
                          controller: name,
                          enabled: !saving,
                          maxLength: 80,
                          hintText: '例如：深海鱼油、维生素 D3',
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 12),

                        // Quantity & Unit side-by-side to keep form compact.
                        Row(
                          children: [
                            Expanded(
                              child: BodyTraceLabeledField(
                                label: '默认数量',
                                controller: qty,
                                enabled: !saving,
                                tabularNumbers: true,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: BodyTraceLabeledField(
                                label: '单位',
                                controller: unit,
                                enabled: !saving,
                                maxLength: 16,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),

                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final u in supplementUnits)
                              BodyTraceSoftChip(
                                label: u,
                                selected: unit.text.trim() == u,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                onTap: saving
                                    ? null
                                    : () => setState(() => unit.text = u),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        BodyTraceLabeledField(
                          label: '单份规格',
                          controller: spec,
                          enabled: !saving,
                          maxLength: 80,
                          hintText: '选填，例如：1000mg、D3 2000IU',
                        ),
                        const SizedBox(height: 16),

                        // Mode toggle with visible warm-grey onCard track.
                        Center(
                          child: SegmentedPill<SupplementMode>(
                            style: SegmentedPillStyle.onCard,
                            selected: mode,
                            items: const [
                              (SupplementMode.scheduled, '常规计划'),
                              (SupplementMode.asNeeded, '按需常备'),
                            ],
                            onChanged: (m) {
                              if (!saving) setState(() => mode = m);
                            },
                          ),
                        ),

                        if (mode == SupplementMode.scheduled) ...[
                          const SizedBox(height: 16),
                          Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 7),
                            child: Row(
                              children: [
                                Text(
                                  '服用时段（可多选）',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8.5,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: activeSlots.isEmpty
                                        ? tokens.coralSoft
                                        : activeSlots.length > 1
                                        ? tokens.honeySoft
                                        : tokens.pill,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    activeSlots.isEmpty
                                        ? '请至少选 1 个'
                                        : activeSlots.length > 1
                                        ? '每日 ${activeSlots.length} 次 · 点已选可取消'
                                        : '每日 1 次',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: activeSlots.length > 1
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: activeSlots.isEmpty
                                          ? tokens.coral
                                          : activeSlots.length > 1
                                          ? tokens.inkPrimary
                                          : tokens.inkSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: [
                              for (final s in SupplementSlot.values)
                                _SlotToggleChip(
                                  slot: s,
                                  selected: slots.contains(s),
                                  onTap: saving
                                      ? null
                                      : () => setState(() {
                                          if (!slots.remove(s)) {
                                            slots.add(s);
                                            quantities[s]!.text = qty.text;
                                          }
                                        }),
                                ),
                            ],
                          ),

                          if (activeSlots.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                14,
                                12,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.canvas,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var i = 0;
                                    i < activeSlots.length;
                                    i++
                                  ) ...[
                                    if (i > 0) const SizedBox(height: 10),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: BodyTraceLabeledField(
                                            label: '${activeSlots[i].label}份数',
                                            controller:
                                                quantities[activeSlots[i]]!,
                                            enabled: !saving,
                                            compact: true,
                                            tabularNumbers: true,
                                            suffixText: unit.text.trim().isEmpty
                                                ? '粒'
                                                : unit.text.trim(),
                                            keyboardType:
                                                const TextInputType.numberWithOptions(
                                                  decimal: true,
                                                ),
                                          ),
                                        ),
                                        if (activeSlots.length > 1) ...[
                                          const SizedBox(width: 8),
                                          Tooltip(
                                            message:
                                                '移除${activeSlots[i].label}',
                                            child: GestureDetector(
                                              onTap: saving
                                                  ? null
                                                  : () {
                                                      HapticFeedback.selectionClick();
                                                      setState(
                                                        () => slots.remove(
                                                          activeSlots[i],
                                                        ),
                                                      );
                                                    },
                                              behavior: HitTestBehavior.opaque,
                                              child: Container(
                                                width: 36,
                                                height: 40,
                                                alignment: Alignment.center,
                                                child: Container(
                                                  width: 28,
                                                  height: 28,
                                                  decoration: BoxDecoration(
                                                    color: tokens.pill,
                                                    shape: BoxShape.circle,
                                                  ),
                                                  alignment: Alignment.center,
                                                  child: Icon(
                                                    Icons.close_rounded,
                                                    size: 14,
                                                    color: tokens.inkSecondary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],

                          if (migrations.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: saving
                                  ? null
                                  : () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () =>
                                            syncDayIntakes = !syncDayIntakes,
                                      );
                                    },
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(
                                  13,
                                  10,
                                  13,
                                  10,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.honeySoft,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 1),
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 160,
                                        ),
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: syncDayIntakes
                                              ? tokens.charcoal
                                              : tokens.card,
                                        ),
                                        child: syncDayIntakes
                                            ? Icon(
                                                Icons.check_rounded,
                                                size: 13,
                                                color: tokens.inkOnDark,
                                              )
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            migrations.length == 1
                                                ? '同步将$migrationDayLabel已打卡记录移至「${migrations.single.targetSlot.label}」'
                                                : '同步迁移$migrationDayLabel ${migrations.length} 条旧时段打卡至新时段',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: tokens.inkPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '避免打卡页同时出现未完成计划与原时段记录',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: tokens.inkSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 14),
                          _sectionLabel('服用频率'),
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: [
                              BodyTraceSoftChip(
                                label: '每天',
                                selected: !customDays,
                                onTap: saving
                                    ? null
                                    : () => setState(() {
                                        customDays = false;
                                        days.clear();
                                      }),
                              ),
                              BodyTraceSoftChip(
                                label: '自定义星期',
                                selected: customDays,
                                onTap: saving
                                    ? null
                                    : () => setState(() => customDays = true),
                              ),
                            ],
                          ),
                          if (customDays) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (var i = 0; i < 7; i++)
                                  BodyTraceSoftChip(
                                    label: '周${weekdayLabels[i]}',
                                    selected: days.contains(i),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    onTap: saving
                                        ? null
                                        : () => setState(() {
                                            if (!days.remove(i)) days.add(i);
                                            if (days.length == 7) {
                                              customDays = false;
                                              days.clear();
                                            }
                                          }),
                                  ),
                              ],
                            ),
                          ],
                        ],

                        const SizedBox(height: 14),
                        BodyTraceLabeledField(
                          label: '备注',
                          controller: note,
                          enabled: !saving,
                          maxLength: 200,
                          hintText: '选填，例如：随含油脂餐吸收更好',
                        ),

                        if (item != null) ...[
                          const SizedBox(height: 16),
                          Material(
                            color: tokens.coralSoft,
                            borderRadius: BorderRadius.circular(999),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: saving ? null : () => save(remove: true),
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Center(
                                  child: Text(
                                    '删除补剂',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.coral,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Sticky bottom bar separated cleanly by a hairline divider.
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  decoration: BoxDecoration(
                    color: tokens.card,
                    border: Border(top: BorderSide(color: tokens.hairline)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (error != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            error!,
                            style: TextStyle(fontSize: 12, color: tokens.coral),
                          ),
                        ),
                      ],
                      FilledButton(
                        onPressed: saving ? null : () => save(),
                        child: Text(saving ? '正在保存…' : '保存补剂'),
                      ),
                    ],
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

class _SlotToggleChip extends StatelessWidget {
  const _SlotToggleChip({
    required this.slot,
    required this.selected,
    required this.onTap,
  });

  final SupplementSlot slot;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final visual = SupplementSlotStyle.of(slot, tokens);
    final bg = onTap == null
        ? tokens.pillMuted
        : selected
        ? tokens.charcoal
        : tokens.pill;
    final fg = onTap == null
        ? tokens.inkMuted
        : selected
        ? tokens.inkOnDark
        : tokens.inkPrimary;
    final dotColor = onTap == null
        ? tokens.inkMuted
        : selected
        ? tokens.inkOnDark
        : visual.accent;

    return Material(
      color: bg,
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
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
              const SizedBox(width: 6),
              Text(
                slot.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 5),
                Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: fg.withValues(alpha: 0.78),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
