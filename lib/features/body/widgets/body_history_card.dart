import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/measurement_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';

/// 身体指标历史记录卡片：采用极细发丝线分隔条目，支持点按编辑、折叠展开与查看全部历史。
class BodyMeasurementHistoryCard extends StatelessWidget {
  const BodyMeasurementHistoryCard({
    super.key,
    required this.kind,
    required this.entries,
    required this.range,
    required this.rangeBusy,
    required this.writeBusy,
    required this.showAllHistory,
    required this.onToggleShowAll,
    required this.onViewAllRange,
    required this.onEditEntry,
    required this.onDeleteEntry,
  });

  /// 当前选中的身体指标类型。
  final MeasurementKind kind;

  /// 当前周期内的记录列表（按业务日期与时间倒序）。
  final List<MeasurementEntry> entries;

  /// 当前查询的时间周期（如 `'30'` / `'all'`）。
  final String range;

  /// 是否正在切换时间范围加载中。
  final bool rangeBusy;

  /// 是否正在写入或提交测量记录。
  final bool writeBusy;

  /// 是否已展开超过 5 条的折叠列表。
  final bool showAllHistory;

  /// 切换展开/收起回调。
  final VoidCallback onToggleShowAll;

  /// 切换到 `'all'` 查看全部历史记录回调。
  final VoidCallback onViewAllRange;

  /// 点击单条记录打开编辑弹层回调。
  final ValueChanged<MeasurementEntry> onEditEntry;

  /// 点击删除按钮进入延迟撤销删除回调。
  final ValueChanged<MeasurementEntry> onDeleteEntry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 默认展示最近 5 条记录，减少首屏长列表压迫感。
    final visibleHistory = showAllHistory || entries.length <= 5
        ? entries
        : entries.take(5).toList();

    return AiryCard(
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
                '${entries.length} 笔',
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
              const Spacer(),
              if (entries.isNotEmpty)
                Text(
                  '点按可编辑',
                  style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (entries.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  range == 'all'
                      ? '还没有${kind.label}记录，点上方「+ 记一笔」开始。'
                      : '当前周期内暂无${kind.label}记录。',
                  style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                ),
              ),
            ),
            if (range != 'all') ...[
              const Divider(),
              TextButton(
                onPressed: rangeBusy ? null : onViewAllRange,
                style: TextButton.styleFrom(
                  foregroundColor: tokens.inkSecondary,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  minimumSize: const Size(0, 36),
                ),
                child: const Text(
                  '查看全部历史',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ] else ...[
            for (var i = 0; i < visibleHistory.length; i++) ...[
              if (i > 0) const Divider(),
              BodyMeasurementRow(
                entry: visibleHistory[i],
                enabled: !writeBusy,
                onTap: () => onEditEntry(visibleHistory[i]),
                onDelete: () => onDeleteEntry(visibleHistory[i]),
              ),
            ],
            if (entries.length > 5 || range != 'all') ...[
              const Divider(),
              Row(
                children: [
                  if (entries.length > 5)
                    Expanded(
                      child: TextButton(
                        onPressed: onToggleShowAll,
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.inkSecondary,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          minimumSize: const Size(0, 36),
                        ),
                        child: Text(
                          showAllHistory
                              ? '收起记录'
                              : '展开全部 ${entries.length} 笔记录',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  if (range != 'all')
                    Expanded(
                      child: TextButton(
                        onPressed: rangeBusy ? null : onViewAllRange,
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.inkSecondary,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          minimumSize: const Size(0, 36),
                        ),
                        child: const Text(
                          '查看全部历史',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// 单条身体测量历史行：展示日期、时间/时段/备注副标、等宽数值与删除图标按钮。
class BodyMeasurementRow extends StatelessWidget {
  const BodyMeasurementRow({
    super.key,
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

/// 身体记录延迟删除悬浮炭黑撤销胶囊条（位于底部悬浮 Dock 上方）。
class BodyMeasurementUndoBar extends StatelessWidget {
  const BodyMeasurementUndoBar({
    super.key,
    required this.entry,
    required this.onUndo,
  });

  /// 当前处于待撤销窗口中的测量记录。
  final MeasurementEntry entry;

  /// 点击「撤销」恢复记录的回调。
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
          boxShadow: tokens.dockShadow,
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
                foregroundColor: tokens.honeyOnCharcoal,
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
