import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/supplement_helper.dart';
import '../../core/models/supplement_models.dart';
import '../../core/notifications/supplement_reminder_models.dart';
import '../../core/notifications/supplement_reminder_planner.dart';
import '../../core/notifications/supplement_reminder_provider.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import 'supplement_style.dart';

const _eveningPresets = <ReminderTimeOfDay>[
  ReminderTimeOfDay(hour: 20, minute: 30),
  ReminderTimeOfDay(hour: 21, minute: 0),
  ReminderTimeOfDay(hour: 21, minute: 30),
  ReminderTimeOfDay(hour: 22, minute: 0),
];

/// Opens the gentle bottom sheet for configuring supplement reminders
/// (default evening digest or optional per-slot circadian schedule).
Future<void> showSupplementReminderSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const SupplementReminderSheet(),
  );
}

class SupplementReminderSheet extends ConsumerStatefulWidget {
  const SupplementReminderSheet({super.key});

  @override
  ConsumerState<SupplementReminderSheet> createState() =>
      _SupplementReminderSheetState();
}

class _SupplementReminderSheetState
    extends ConsumerState<SupplementReminderSheet> {
  bool _updating = false;
  bool _testing = false;
  String? _inlineFeedback;
  bool _inlineFeedbackIsError = false;

  void _setFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _inlineFeedback = message;
      _inlineFeedbackIsError = isError;
    });
  }

  Future<void> _toggleMaster(bool next) async {
    if (_updating) return;
    _updating = true;
    HapticFeedback.selectionClick();
    try {
      final ok = await ref
          .read(supplementReminderControllerProvider.notifier)
          .setMasterEnabled(next);
      if (!mounted) return;
      if (!ok && next) {
        _setFeedback('未获得系统通知权限，请在系统设置中开启 BodyTrace 通知。', isError: true);
      } else if (!next) {
        _setFeedback('已关闭补剂提醒，本机待触发通知已清空。');
      } else {
        setState(() => _inlineFeedback = null);
      }
    } finally {
      _updating = false;
    }
  }

  Future<void> _toggleSlot(SupplementSlot slot, bool next) async {
    if (_updating) return;
    _updating = true;
    HapticFeedback.selectionClick();
    try {
      final ok = await ref
          .read(supplementReminderControllerProvider.notifier)
          .setSlotEnabled(slot, next);
      if (!mounted) return;
      if (!ok && next) {
        _setFeedback('未获得系统通知权限，请在系统设置中开启 BodyTrace 通知。', isError: true);
      } else {
        setState(() => _inlineFeedback = null);
      }
    } finally {
      _updating = false;
    }
  }

  Future<void> _pickTime({
    required String title,
    required ReminderTimeOfDay initial,
    required Future<void> Function(ReminderTimeOfDay picked) onSelected,
  }) async {
    HapticFeedback.selectionClick();
    final picked = await _showReminderTimePickerSheet(
      context,
      title: title,
      initial: initial,
    );
    if (picked == null || !mounted) return;
    await onSelected(picked);
  }

  Future<void> _sendTestReminder() async {
    if (_testing) return;
    HapticFeedback.lightImpact();
    setState(() {
      _testing = true;
      _inlineFeedback = null;
    });
    try {
      final result = await ref
          .read(supplementReminderControllerProvider.notifier)
          .scheduleTestReminder();
      if (!mounted) return;
      _setFeedback(result.message, isError: !result.ok);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final reminder = ref.watch(supplementReminderControllerProvider);
    final supplements = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => s.supplements?.supplements ?? const <SupplementItem>[],
      ),
    );
    final isDemo = ref.watch(
      bodyTraceControllerProvider.select((s) => s.isDemo),
    );

    final prefs = reminder.preferences;
    final ctrl = ref.read(supplementReminderControllerProvider.notifier);
    final slotSummaries = SupplementReminderPlanner.summarizeBySlot(
      supplements,
    );
    final activeScheduledCount =
        SupplementReminderPlanner.activeScheduledSupplementCount(supplements);
    final showPermissionBanner =
        reminder.permissionStatus == ReminderPermissionStatus.denied;
    final showUnsupportedNote =
        reminder.permissionStatus == ReminderPermissionStatus.unsupported;

    final masterSubtitle = !prefs.masterEnabled
        ? '默认关闭，首次开启时再申请通知权限'
        : showPermissionBanner
        ? '已保留偏好 · 前往系统设置开启通知后自动恢复'
        : showUnsupportedNote
        ? '偏好已保存 · 当前版本本机推送优先支持 iOS'
        : prefs.mode == SupplementReminderMode.eveningDigest
        ? '每日最多 1 条 · 晚间 ${prefs.eveningTime.formatted} 汇总未打卡项'
        : prefs.enabledSlotCount > 0
        ? '已选 ${prefs.enabledSlotCount} 个时段 · 仅在有活跃补剂时提醒'
        : '请至少开启 1 个需要提醒的昼夜时段';

    return BodyTraceSheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '补剂提醒',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '按 UTC+8 业务时钟触发 · 打完卡当日自动静音',
                      style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                    ),
                  ],
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (showPermissionBanner) ...[
            _PermissionDeniedCard(
              onOpenSettings: () async {
                HapticFeedback.selectionClick();
                await ctrl.openSystemNotificationSettings();
              },
              onRefresh: () async {
                HapticFeedback.selectionClick();
                final status = await ctrl.refreshPermissionStatus();
                if (!mounted) return;
                if (status == ReminderPermissionStatus.granted) {
                  _setFeedback('已检测到系统通知权限开启。');
                } else {
                  _setFeedback('系统通知仍未开启，请先在设置中允许通知。', isError: true);
                }
              },
            ),
            const SizedBox(height: 12),
          ] else if (showUnsupportedNote) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: tokens.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '当前版本本地推送优先支持 iOS，本页偏好设置已为您保存。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Master toggle card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '开启补剂提醒',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        masterSubtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _SoftSwitch(
                  key: const ValueKey('supplement-reminder-master-switch'),
                  value: prefs.masterEnabled,
                  semanticsLabel: '开启补剂提醒',
                  onChanged: _toggleMaster,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Dual-mode switch: Evening Digest (default) | By Circadian Slot
          Center(
            child: SegmentedPill<SupplementReminderMode>(
              selected: prefs.mode,
              onChanged: (next) {
                HapticFeedback.selectionClick();
                ctrl.setMode(next);
              },
              items: const [
                (SupplementReminderMode.eveningDigest, '晚间统一'),
                (SupplementReminderMode.bySlot, '按昼夜时段'),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (prefs.mode == SupplementReminderMode.eveningDigest)
            _EveningDigestPanel(
              time: prefs.eveningTime,
              masterEnabled: prefs.masterEnabled,
              activeScheduledCount: activeScheduledCount,
              onPickCustomTime: () => _pickTime(
                title: '晚间统一提醒时间',
                initial: prefs.eveningTime,
                onSelected: ctrl.setEveningTime,
              ),
              onSelectPreset: (preset) {
                HapticFeedback.selectionClick();
                ctrl.setEveningTime(preset);
              },
            )
          else
            _BySlotPanel(
              preferences: prefs,
              slotSummaries: slotSummaries,
              onToggleSlot: _toggleSlot,
              onPickSlotTime: (slot, current) => _pickTime(
                title: '${slot.label}提醒时间',
                initial: current,
                onSelected: (picked) => ctrl.setSlotTime(slot, picked),
              ),
            ),

          if (_inlineFeedback != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: _inlineFeedbackIsError
                    ? tokens.coralSoft
                    : tokens.sageSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _inlineFeedback!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: _inlineFeedbackIsError ? tokens.coral : tokens.sage,
                ),
              ),
            ),
          ],

          if (ctrl.isPlatformSupported &&
              prefs.masterEnabled &&
              reminder.permissionStatus ==
                  ReminderPermissionStatus.granted) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isDemo
                        ? '演示模式提醒仅在当前会话有效，退出后自动清空'
                        : reminder.scheduledCount > 0
                        ? '已就绪 · 当前已安排 ${reminder.scheduledCount} 条本机计划'
                        : '当前暂无活跃常规补剂，添加后会自动安排提醒',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                BodyTraceSoftChip(
                  key: const ValueKey('supplement-reminder-test-btn'),
                  label: _testing ? '安排中…' : '1 分钟测试',
                  icon: Icons.notifications_active_outlined,
                  backgroundColor: tokens.pill,
                  foregroundColor: tokens.inkPrimary,
                  fontSize: 11.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  onTap: _testing ? null : _sendTestReminder,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PermissionDeniedCard extends StatelessWidget {
  const _PermissionDeniedCard({
    required this.onOpenSettings,
    required this.onRefresh,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      key: const ValueKey('supplement-reminder-permission-banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.coralSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.notifications_off_outlined,
                size: 16,
                color: tokens.coral,
              ),
              const SizedBox(width: 6),
              Text(
                '系统通知未开启',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.coral,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '请在系统设置中允许 BodyTrace 发送通知，开启后回到此页会自动同步。',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: tokens.inkSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              BodyTraceSoftChip(
                key: const ValueKey('supplement-reminder-open-settings-btn'),
                label: '去系统设置',
                selected: true,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                onTap: onOpenSettings,
              ),
              BodyTraceSoftChip(
                key: const ValueKey('supplement-reminder-refresh-perm-btn'),
                label: '刷新状态',
                backgroundColor: tokens.card,
                foregroundColor: tokens.inkPrimary,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                onTap: onRefresh,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EveningDigestPanel extends StatelessWidget {
  const _EveningDigestPanel({
    required this.time,
    required this.masterEnabled,
    required this.activeScheduledCount,
    required this.onPickCustomTime,
    required this.onSelectPreset,
  });

  final ReminderTimeOfDay time;
  final bool masterEnabled;
  final int activeScheduledCount;
  final VoidCallback onPickCustomTime;
  final ValueChanged<ReminderTimeOfDay> onSelectPreset;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final muted = !masterEnabled;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: muted ? 0.65 : 1.0,
      child: Container(
        key: const ValueKey('supplement-reminder-evening-panel'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.canvas,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: tokens.lavenderSoft,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.bedtime_outlined,
                    size: 15,
                    color: tokens.lavender,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '晚间统一提醒时间',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '汇总全天尚未打卡的活跃常规补剂，最多 1 条',
                        style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _TimePill(
                  key: const ValueKey('supplement-reminder-evening-time'),
                  label: time.formatted,
                  emphasized: masterEnabled,
                  onTap: onPickCustomTime,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final preset in _eveningPresets)
                  BodyTraceSoftChip(
                    label: preset.formatted,
                    selected: time == preset,
                    backgroundColor: tokens.card,
                    foregroundColor: tokens.inkPrimary,
                    fontSize: 11.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5.5,
                    ),
                    onTap: () => onSelectPreset(preset),
                  ),
                BodyTraceSoftChip(
                  label: '自定义',
                  backgroundColor: tokens.card,
                  foregroundColor: tokens.inkSecondary,
                  fontSize: 11.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5.5,
                  ),
                  onTap: onPickCustomTime,
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 10),
            Text(
              activeScheduledCount > 0
                  ? '当前覆盖 $activeScheduledCount 项活跃常规补剂；当日全部打完后自动静音，不会重复打扰。'
                  : '当前暂无活跃常规补剂；添加常规计划后将自动按星期排班生效。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: tokens.inkMuted,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BySlotPanel extends StatelessWidget {
  const _BySlotPanel({
    required this.preferences,
    required this.slotSummaries,
    required this.onToggleSlot,
    required this.onPickSlotTime,
  });

  final SupplementReminderPreferences preferences;
  final Map<SupplementSlot, SlotSupplementSummary> slotSummaries;
  final Future<void> Function(SupplementSlot slot, bool enabled) onToggleSlot;
  final Future<void> Function(SupplementSlot slot, ReminderTimeOfDay current)
  onPickSlotTime;

  String _summaryText(SlotSupplementSummary? summary) {
    if (summary == null || !summary.hasActive) {
      return '暂无活跃常规补剂 · 添加后生效';
    }
    final first = summary.supplements.first.name;
    final count = summary.supplements.length;
    final days = formatWeekdaysLabel(summary.weekdays);
    return count == 1 ? '$first · $days' : '$first 等 $count 项 · $days';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      key: const ValueKey('supplement-reminder-byslot-panel'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          for (var i = 0; i < SupplementSlot.values.length; i++) ...[
            Builder(
              builder: (context) {
                final slot = SupplementSlot.values[i];
                final cfg = preferences.configFor(slot);
                final summary = slotSummaries[slot];
                final visual = SupplementSlotStyle.of(slot, tokens);
                final hasActive = summary?.hasActive == true;
                final activeOn = preferences.masterEnabled && cfg.enabled;

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: hasActive ? visual.soft : tokens.pill,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          visual.icon,
                          size: 14,
                          color: hasActive ? visual.accent : tokens.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              slot.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: hasActive || cfg.enabled
                                    ? tokens.inkPrimary
                                    : tokens.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _summaryText(summary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _TimePill(
                        key: ValueKey(
                          'supplement-reminder-slot-time-${slot.apiValue}',
                        ),
                        label: cfg.time.formatted,
                        emphasized: activeOn,
                        onTap: () => onPickSlotTime(slot, cfg.time),
                      ),
                      const SizedBox(width: 8),
                      _SoftSwitch(
                        key: ValueKey(
                          'supplement-reminder-slot-switch-${slot.apiValue}',
                        ),
                        value: cfg.enabled,
                        muted: !preferences.masterEnabled,
                        semanticsLabel: '${slot.label}提醒开关',
                        onChanged: (next) => onToggleSlot(slot, next),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (i < SupplementSlot.values.length - 1) const Divider(),
          ],
        ],
      ),
    );
  }
}

class _TimePill extends StatelessWidget {
  const _TimePill({
    super.key,
    required this.label,
    required this.emphasized,
    required this.onTap,
  });

  final String label;
  final bool emphasized;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: emphasized ? tokens.card : tokens.pill,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
              color: emphasized ? tokens.inkPrimary : tokens.inkSecondary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ),
      ),
    );
  }
}

/// Borderless charcoal pill switch matching `docs/design.md` v2 minimalism.
class _SoftSwitch extends StatelessWidget {
  const _SoftSwitch({
    super.key,
    required this.value,
    required this.semanticsLabel,
    required this.onChanged,
    this.muted = false,
  });

  final bool value;
  final bool muted;
  final String semanticsLabel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final trackColor = value
        ? (muted ? tokens.inkMuted : tokens.charcoal)
        : tokens.pillMuted;

    return Semantics(
      toggled: value,
      button: true,
      label: semanticsLabel,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: 42,
            height: 24,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(999),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: value
                      ? tokens.inkOnDark
                      : (tokens.isDark ? tokens.inkSecondary : tokens.card),
                  shape: BoxShape.circle,
                  boxShadow: tokens.pillShadow,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<ReminderTimeOfDay?> _showReminderTimePickerSheet(
  BuildContext context, {
  required String title,
  required ReminderTimeOfDay initial,
}) {
  var selected = initial;
  return showModalBottomSheet<ReminderTimeOfDay>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final tokens = sheetCtx.tokens;
      return BodyTraceSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '按 UTC+8（Asia/Shanghai）时间触发',
                        style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 188,
              child: CupertinoTheme(
                data: CupertinoThemeData(
                  brightness: tokens.brightness,
                  textTheme: CupertinoTextThemeData(
                    dateTimePickerTextStyle: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: tokens.inkPrimary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  use24hFormat: true,
                  initialDateTime: DateTime(
                    2026,
                    1,
                    1,
                    initial.hour,
                    initial.minute,
                  ),
                  onDateTimeChanged: (dt) {
                    selected = ReminderTimeOfDay(
                      hour: dt.hour,
                      minute: dt.minute,
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(sheetCtx).pop(selected),
              child: const Text('确认时间'),
            ),
          ],
        ),
      );
    },
  );
}
