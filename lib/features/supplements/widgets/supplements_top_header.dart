import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/notifications/supplement_reminder_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 「每日补剂」顶部标题栏、快捷操作胶囊与日期/提醒选择器横条。
class SupplementsTopHeader extends StatelessWidget {
  const SupplementsTopHeader({
    super.key,
    required this.selectedDate,
    required this.isToday,
    required this.canWrite,
    required this.reminderEnabled,
    required this.reminderMode,
    required this.reminderEveningTime,
    required this.reminderEnabledSlotCount,
    required this.reminderPermissionStatus,
    required this.onOpenAdhoc,
    required this.onCreateSupplement,
    required this.onPickDate,
    required this.onBackToday,
    required this.onOpenReminder,
  });

  final String selectedDate;
  final bool isToday;
  final bool canWrite;
  final bool reminderEnabled;
  final SupplementReminderMode reminderMode;
  final ReminderTimeOfDay reminderEveningTime;
  final int reminderEnabledSlotCount;
  final ReminderPermissionStatus reminderPermissionStatus;
  final VoidCallback onOpenAdhoc;
  final VoidCallback onCreateSupplement;
  final VoidCallback onPickDate;
  final VoidCallback onBackToday;
  final VoidCallback onOpenReminder;

  @override
  Widget build(BuildContext context) {
    return Column(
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
            SupplementTopActionPill(
              label: '临时',
              filled: false,
              onTap: canWrite ? onOpenAdhoc : null,
            ),
            const SizedBox(width: 8),
            SupplementTopActionPill(
              label: '+ 新建',
              filled: true,
              onTap: canWrite ? onCreateSupplement : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SupplementDateSelectorPill(
              key: const ValueKey('supplements-date-picker-pill'),
              label: isToday
                  ? '今日 ▾'
                  : '${BizDate.displayMonthDay(selectedDate)} ▾',
              onTap: onPickDate,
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
                onTap: onBackToday,
              ),
            SupplementReminderEntryPill(
              key: const ValueKey('supplements-reminder-pill'),
              enabled: reminderEnabled,
              mode: reminderMode,
              eveningTime: reminderEveningTime,
              enabledSlotCount: reminderEnabledSlotCount,
              permissionStatus: reminderPermissionStatus,
              onTap: onOpenReminder,
            ),
          ],
        ),
      ],
    );
  }
}

/// 顶部右侧操作胶囊（支持深炭黑主按钮 `+ 新建` 与纯白次级浮卡按钮 `临时`）。
class SupplementTopActionPill extends StatelessWidget {
  const SupplementTopActionPill({
    super.key,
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
        boxShadow: filled || !enabled ? null : tokens.cardShadow,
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

/// 补剂页业务日期切换胶囊按钮（如 `今日 ▾` 或 `12月08日 ▾`）。
class SupplementDateSelectorPill extends StatelessWidget {
  const SupplementDateSelectorPill({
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
        boxShadow: tokens.cardShadow,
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

/// 本地补剂通知提醒状态入口胶囊（动态展示晚间汇总时间、分时段启用数或权限未开告警）。
class SupplementReminderEntryPill extends StatelessWidget {
  const SupplementReminderEntryPill({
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
        boxShadow: tokens.cardShadow,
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
