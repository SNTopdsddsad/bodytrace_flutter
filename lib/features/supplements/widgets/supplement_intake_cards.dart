import 'package:flutter/material.dart';

import '../../../core/domain/supplement_helper.dart';
import '../../../core/models/supplement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 按需常备补剂快捷记一次浮卡（支持失败请求幂等重试提示）。
class SupplementAsNeededCard extends StatelessWidget {
  const SupplementAsNeededCard({
    super.key,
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

/// 补充服用流水卡片（展示临时服用、按需常备以及原计划已删除的历史快照记录）。
class SupplementIntakeLogCard extends StatelessWidget {
  const SupplementIntakeLogCard({
    super.key,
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
            SupplementIntakeLogRow(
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

/// 常规计划已打卡明细折叠抽屉（默认收起，避免与上方分时段打卡卡片产生视觉重复）。
class CollapsibleRegularLogsCard extends StatelessWidget {
  const CollapsibleRegularLogsCard({
    super.key,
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
              SupplementIntakeLogRow(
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

/// 单条补剂服用记录行（含时段/临时标签、剂量规格与「撤销」胶囊）。
class SupplementIntakeLogRow extends StatelessWidget {
  const SupplementIntakeLogRow({
    super.key,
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

/// 空补剂清单时的常用模板引导卡片（点击芯片自动带入推荐剂量与时段创建）。
class EmptySupplementsCard extends StatelessWidget {
  const EmptySupplementsCard({
    super.key,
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
