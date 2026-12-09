import 'package:flutter/material.dart';

import '../../../core/domain/supplement_helper.dart';
import '../../../core/models/supplement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../supplement_style.dart';

/// 昼夜节律分时段补剂打卡纯白浮卡（随早餐 / 随午餐 / 随晚餐 / 睡前等）。
///
/// 顶部采用柔和横向粉彩渐变头部 + 内联深炭黑批量幂等打卡胶囊（「打完本段 (N)」），
/// 列表内使用 `#F1EFEA` 1pt 发丝线分隔单条打卡项。
class SupplementSlotCard extends StatelessWidget {
  const SupplementSlotCard({
    super.key,
    required this.slot,
    required this.items,
    required this.intakes,
    required this.onToggle,
    required this.onBatchComplete,
  });

  /// 当前补剂服用时段枚举。
  final SupplementSlot slot;

  /// 该时段今日排期的（补剂定义，计划剂量）列表。
  final List<(SupplementItem, double)> items;

  /// 当日全部补剂服用流水（用于匹配是否已打卡及历史快照规格）。
  final List<SupplementIntake> intakes;

  /// 单条补剂打卡/取消打卡切换回调；不可写时为 `null`。
  final void Function(
    SupplementItem supplement,
    double quantity,
    SupplementIntake? existing,
  )? onToggle;

  /// 按时段批量幂等完成剩余未打卡项回调；不可写时为 `null`。
  final void Function(List<(SupplementItem, double)> pending)? onBatchComplete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final visual = SupplementSlotStyle.of(slot, tokens);

    // 筛选本时段尚未打卡的计划项，用于计算进度比例与批量打卡参数。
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

          // 发丝线分隔的清单条目。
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
