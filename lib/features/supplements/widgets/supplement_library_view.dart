import 'package:flutter/material.dart';

import '../../../core/domain/supplement_helper.dart';
import '../../../core/models/supplement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../supplement_style.dart';
import 'supplement_intake_cards.dart';

/// 「补剂库」分段管理视图：按「常规计划 / 按需常备 / 已暂停」分组展示个人补剂清单。
class SupplementLibraryView extends StatelessWidget {
  const SupplementLibraryView({
    super.key,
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
      return EmptySupplementsCard(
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
                  SupplementLibraryRow(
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

/// 补剂库单条记录行（支持轻点编辑、一键暂停/恢复以及展示时段剂量与星期胶囊标签）。
class SupplementLibraryRow extends StatelessWidget {
  const SupplementLibraryRow({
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
                    SupplementSlotMetaPill(
                      slot: sc.slot,
                      quantity: sc.quantity,
                      unit: item.unit,
                      muted: paused,
                    ),
                  SupplementNeutralMetaPill(
                    label: formatWeekdaysLabel(item.weekdays),
                  ),
                ] else
                  SupplementNeutralMetaPill(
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

/// 补剂库行内的时段+剂量色彩微胶囊标签（如 `早餐 2粒`）。
class SupplementSlotMetaPill extends StatelessWidget {
  const SupplementSlotMetaPill({
    super.key,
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

/// 补剂库行内的中性灰底微胶囊标签（如 `每天` 或 `按需 · 1 粒`）。
class SupplementNeutralMetaPill extends StatelessWidget {
  const SupplementNeutralMetaPill({super.key, required this.label});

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
