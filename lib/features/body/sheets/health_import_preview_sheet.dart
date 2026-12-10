/// Step 10 · Apple 健康新身体指标预览与一键幂等导入底部弹层。
///
/// 基于 `BodyTraceSheetFrame` 构建无边框圆角底部抽屉：
/// - 默认全选待导入的体重 / 体脂率 / 血压记录，支持逐条勾选或取消；
/// - 展示柔和色彩指标标签、等宽对齐读数、上海业务日期时间与硬件/应用来源；
/// - 点击底部哑光炭黑「一键导入」胶囊时，按确定性 UUID v5 `requestId` 顺序落库。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/health/health_sync_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../widgets/body_metric_pockets.dart';

/// 弹出 Apple 健康新身体指标预览与选择性导入抽屉，返回成功导入的记录条数。
Future<int?> showHealthImportPreviewSheet({
  required BuildContext context,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _HealthImportPreviewSheet(),
  );
}

class _HealthImportPreviewSheet extends ConsumerStatefulWidget {
  const _HealthImportPreviewSheet();

  @override
  ConsumerState<_HealthImportPreviewSheet> createState() =>
      _HealthImportPreviewSheetState();
}

class _HealthImportPreviewSheetState
    extends ConsumerState<_HealthImportPreviewSheet> {
  final Set<String> _selectedIds = <String>{};
  bool _initializedSelection = false;
  String? _submitError;

  void _syncInitialSelection(List<HealthMeasurementCandidate> candidates) {
    if (!_initializedSelection) {
      _selectedIds
        ..clear()
        ..addAll(candidates.map((c) => c.requestId));
      _initializedSelection = true;
      return;
    }
    final activeIds = candidates.map((c) => c.requestId).toSet();
    _selectedIds.removeWhere((id) => !activeIds.contains(id));
  }

  void _toggleOne(String requestId, bool importing) {
    if (importing) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedIds.remove(requestId)) {
        _selectedIds.add(requestId);
      }
      _submitError = null;
    });
  }

  void _toggleAll(List<HealthMeasurementCandidate> candidates, bool importing) {
    if (importing || candidates.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIds.length == candidates.length) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(candidates.map((c) => c.requestId));
      }
      _submitError = null;
    });
  }

  Future<void> _submitImport(
    List<HealthMeasurementCandidate> candidates,
  ) async {
    final chosen = candidates
        .where((c) => _selectedIds.contains(c.requestId))
        .toList();
    if (chosen.isEmpty) return;
    HapticFeedback.lightImpact();
    setState(() => _submitError = null);

    try {
      final count = await ref
          .read(healthSyncControllerProvider.notifier)
          .importCandidates(chosen);
      if (!mounted) return;
      Navigator.of(context).pop(count);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = formatUserError(
          error,
          fallback: '导入健康指标失败，请稍后重试。',
        );
      });
    }
  }

  Future<void> _ignoreAll(List<HealthMeasurementCandidate> candidates) async {
    if (candidates.isEmpty) return;
    HapticFeedback.selectionClick();
    await ref
        .read(healthSyncControllerProvider.notifier)
        .dismissCandidates(candidates);
    if (!mounted) return;
    Navigator.of(context).pop(0);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 窄粒度仅订阅待导入候选列表与导入忙碌标志（零集合分配）。
    final (candidates, importing) = ref.watch(
      healthSyncControllerProvider.select(
        (s) => (s.pendingImportCandidates, s.importing),
      ),
    );
    _syncInitialSelection(candidates);

    final allSelected =
        candidates.isNotEmpty && _selectedIds.length == candidates.length;
    final selectedCount = _selectedIds.length;
    final canSubmit = !importing && selectedCount > 0;

    return PopScope(
      canPop: !importing,
      child: BodyTraceSheetFrame(
        footer: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_submitError != null) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Text(
                    _submitError!,
                    style: TextStyle(fontSize: 12, color: tokens.coral),
                  ),
                ),
              ],
              Row(
                children: [
                  Text(
                    '已选 $selectedCount / ${candidates.length} 条',
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                  const Spacer(),
                  if (candidates.isNotEmpty)
                    BodyTraceSoftChip(
                      label: '忽略本次',
                      fontSize: 11.5,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      foregroundColor: tokens.inkSecondary,
                      onTap: importing ? null : () => _ignoreAll(candidates),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton(
                key: const ValueKey('health-import-confirm-btn'),
                onPressed: canSubmit ? () => _submitImport(candidates) : null,
                child: Text(importing ? '导入中…' : '一键导入'),
              ),
            ],
          ),
        ),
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
                        '导入 Apple 健康指标',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '已自动过滤手账内已有记录，仅将勾选条目同步至个人手账',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: importing ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (candidates.length > 1) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: BodyTraceSoftChip(
                  label: allSelected ? '取消全选' : '全选全部',
                  fontSize: 12,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  onTap: importing
                      ? null
                      : () => _toggleAll(candidates, importing),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (candidates.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    '暂无待导入的新指标记录',
                    style: TextStyle(fontSize: 13.5, color: tokens.inkMuted),
                  ),
                ),
              )
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.canvas,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < candidates.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 48,
                          endIndent: 14,
                          color: tokens.hairline,
                        ),
                      _CandidateCheckRow(
                        candidate: candidates[i],
                        checked: _selectedIds.contains(candidates[i].requestId),
                        enabled: !importing,
                        onToggle: () =>
                            _toggleOne(candidates[i].requestId, importing),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 单条待导入健康指标无边框勾选行。
class _CandidateCheckRow extends StatelessWidget {
  const _CandidateCheckRow({
    required this.candidate,
    required this.checked,
    required this.enabled,
    required this.onToggle,
  });

  final HealthMeasurementCandidate candidate;
  final bool checked;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final kind = candidate.kind;
    final accent = BodyMetricVisuals.accentFor(tokens, kind);
    final accentSoft = BodyMetricVisuals.accentSoftFor(tokens, kind);
    final dateText = BizDate.displayMonthDay(candidate.date);
    final timePart = candidate.time == null ? '' : ' ${candidate.time}';
    final metaLine = '$dateText$timePart · ${candidate.sourceName}';

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('health-import-row-${candidate.requestId}'),
        onTap: enabled ? onToggle : null,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
          child: Row(
            children: [
              Checkbox(
                key: ValueKey('health-import-checkbox-${candidate.requestId}'),
                value: checked,
                onChanged: enabled ? (_) => onToggle() : null,
                activeColor: tokens.charcoal,
                checkColor: tokens.inkOnDark,
                side: BorderSide(color: tokens.inkMuted, width: 1.4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            kind.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            candidate.displayValue,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      metaLine,
                      maxLines: 1,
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
            ],
          ),
        ),
      ),
    );
  }
}
