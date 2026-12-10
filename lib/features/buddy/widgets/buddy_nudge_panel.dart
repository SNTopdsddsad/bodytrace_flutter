import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/buddy/buddy_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';

/// 饭搭子温和提醒打卡控制面板（4 枚服务端预设语 + 15 分钟防打扰冷却倒计时 + 收发纸条回显）。
class BuddyNudgePanel extends StatelessWidget {
  const BuddyNudgePanel({
    super.key,
    required this.buddyName,
    required this.cooldownRemainingSeconds,
    required this.remainingToday,
    required this.busy,
    this.latestReceived,
    this.latestSent,
    required this.onSendNudge,
  });

  final String buddyName;
  final int cooldownRemainingSeconds;
  final int remainingToday;
  final bool busy;
  final BuddyNudgeItem? latestReceived;
  final BuddyNudgeItem? latestSent;
  final ValueChanged<BuddyNudgePresetKey> onSendNudge;

  String _formatCooldown(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isCooling = cooldownRemainingSeconds > 0;
    final exhausted = remainingToday <= 0;
    final disabled = busy || isCooling || exhausted;

    final statusHint = isCooling
        ? '防打扰冷却 ${_formatCooldown(cooldownRemainingSeconds)}'
        : exhausted
        ? '今日温柔提醒次数已用完'
        : '今日还可提醒 $remainingToday 次';

    return AiryCard(
      radius: BodyTraceTokens.cardRadius,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latestReceived != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.peachSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('💌', style: const TextStyle(fontSize: 14)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${latestReceived!.senderName} 戳了戳你',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.peach,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          latestReceived!.message,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '温柔提醒 $buddyName 打卡',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                statusHint,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: isCooling ? tokens.peach : tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 9,
            crossAxisSpacing: 9,
            childAspectRatio: 2.75,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final preset in BuddyNudgePresetKey.values)
                _PresetNudgeTile(
                  key: ValueKey('buddy-nudge-${preset.wireKey}'),
                  preset: preset,
                  emphasized: preset == BuddyNudgePresetKey.cheer && !disabled,
                  disabled: disabled,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    onSendNudge(preset);
                  },
                ),
            ],
          ),
          if (latestSent != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: 14,
                  color: tokens.sage,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '已发给 $buddyName：${latestSent!.message}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PresetNudgeTile extends StatelessWidget {
  const _PresetNudgeTile({
    super.key,
    required this.preset,
    required this.emphasized,
    required this.disabled,
    required this.onTap,
  });

  final BuddyNudgePresetKey preset;
  final bool emphasized;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bg = emphasized ? tokens.charcoal : tokens.pill;
    final fg = emphasized ? tokens.inkOnDark : tokens.inkPrimary;

    return Opacity(
      opacity: disabled ? 0.52 : 1.0,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: disabled ? null : onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(preset.emoji, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    preset.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fg,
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
