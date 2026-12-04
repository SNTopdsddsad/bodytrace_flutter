import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/domain/supplement_helper.dart';
import '../../core/models/supplement_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/segmented_pill.dart';

Future<void> showSupplementEditor(
  BuildContext context, {
  SupplementItem? item,
  SupplementCreatePayload? template,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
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
  bool customDays = false, saving = false;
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

  Future<void> save({bool remove = false}) async {
    if (saving || ctrl.sessionGeneration != session) return;
    final item = widget.item;
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('删除补剂？'),
          content: const Text('将从个人清单移除，已记录的服用日志和当时的剂量会保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确认删除'),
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
          await ctrl.updateSupplement(item, value);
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

  Widget field(
    String label,
    TextEditingController c, {
    bool number = false,
    int? max,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      enabled: !saving,
      maxLength: max,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(labelText: label, counterText: ''),
    ),
  );
  Widget chip(String label, bool selected, VoidCallback change) => ChoiceChip(
    label: Text(label),
    selected: selected,
    side: BorderSide.none,
    onSelected: saving ? null : (_) => setState(change),
  );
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
    final item = widget.item;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .91,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  item == null ? '新建补剂' : '编辑补剂',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (item == null) ...[
                          if (ctrl.pendingSupplementCreate != null)
                            const Text('上次提交结果待确认，保存时会先核对原记录。'),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final p in supplementTemplates)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ActionChip(
                                      label: Text(p.name),
                                      side: BorderSide.none,
                                      onPressed: saving
                                          ? null
                                          : () => setState(() => fill(p)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        field('名称', name, max: 80),
                        field('默认数量', qty, number: true),
                        field('单位', unit, max: 16),
                        Wrap(
                          spacing: 4,
                          children: [
                            for (final s in supplementUnits)
                              chip(s, unit.text == s, () => unit.text = s),
                          ],
                        ),
                        field('单份规格', spec, max: 80),
                        Center(
                          child: SegmentedPill<SupplementMode>(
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
                          const SizedBox(height: 12),
                          const Text('服用时段'),
                          Wrap(
                            spacing: 4,
                            children: [
                              for (final s in SupplementSlot.values)
                                chip(s.label, slots.contains(s), () {
                                  if (!slots.remove(s)) {
                                    slots.add(s);
                                    quantities[s]!.text = qty.text;
                                  }
                                }),
                            ],
                          ),
                          for (final s in SupplementSlot.values)
                            if (slots.contains(s))
                              field(
                                '${s.label}份数',
                                quantities[s]!,
                                number: true,
                              ),
                          Wrap(
                            spacing: 6,
                            children: [
                              chip('每天', !customDays, () {
                                customDays = false;
                                days.clear();
                              }),
                              chip(
                                '自定义星期',
                                customDays,
                                () => customDays = true,
                              ),
                            ],
                          ),
                          if (customDays)
                            Wrap(
                              spacing: 4,
                              children: [
                                for (var i = 0; i < 7; i++)
                                  chip(
                                    '周${weekdayLabels[i]}',
                                    days.contains(i),
                                    () {
                                      if (!days.remove(i)) days.add(i);
                                      if (days.length == 7) {
                                        customDays = false;
                                        days.clear();
                                      }
                                    },
                                  ),
                              ],
                            ),
                        ],
                        field('备注', note, max: 200),
                        if (item != null)
                          TextButton(
                            onPressed: saving ? null : () => save(remove: true),
                            child: Text(
                              '删除补剂',
                              style: TextStyle(color: context.tokens.coral),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (error != null)
                  Text(error!, style: TextStyle(color: context.tokens.coral)),
                FilledButton(
                  onPressed: saving ? null : () => save(),
                  child: Text(saving ? '正在保存…' : '保存补剂'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
