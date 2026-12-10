import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/buddy/buddy_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../buddy_space_screen.dart';

/// 「今日食光」顶栏右侧克制「饭搭子」轻胶囊入口。
///
/// 独占订阅极窄切片 [buddyHeaderBadgeProvider]，搭子数据刷新、收到提醒或冷却倒计时
/// 绝不引发 `JournalScreen` 或其他三个根 Tab 重建。
class JournalBuddyPill extends ConsumerWidget {
  const JournalBuddyPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final badge = ref.watch(buddyHeaderBadgeProvider);

    final label = badge.isBound
        ? '${badge.buddyName ?? '搭子'}·${badge.buddyMealsCount}餐'
        : '搭子';
    final hasDot = badge.unreadNudgeCount > 0 || badge.needsRemindBuddy;
    final dotColor = badge.unreadNudgeCount > 0 ? tokens.coral : tokens.peach;

    return AiryCard(
      key: const ValueKey('journal-buddy-entry-pill'),
      radius: 999,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const BuddySpaceScreen()),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                badge.isBound
                    ? Icons.favorite_rounded
                    : Icons.person_add_alt_1_rounded,
                size: 14,
                color: badge.isBound ? tokens.peach : tokens.inkSecondary,
              ),
              if (hasDot)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 82),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 「我的档案」工具架下方常驻饭搭子轻卡片（独占订阅 [buddyHeaderBadgeProvider]，零引发档案页重建）。
class ProfileBuddyEntryCard extends ConsumerWidget {
  const ProfileBuddyEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final badge = ref.watch(buddyHeaderBadgeProvider);

    final subtitle = badge.isBound
        ? (badge.unreadNudgeCount > 0
              ? '收到 ${badge.unreadNudgeCount} 条搭子提醒 · 点击查看'
              : '已绑定 ${badge.buddyName ?? '饭搭子'} · 今日已记 ${badge.buddyMealsCount} 餐')
        : '1 对 1 绑定好友，桌面共享双人日常饮食并提醒打卡';

    return AiryCard(
      key: const ValueKey('profile-buddy-entry-card'),
      radius: BodyTraceTokens.cardRadius,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const BuddySpaceScreen()),
        );
      },
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: badge.isBound ? tokens.peachSoft : tokens.sageSoft,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              badge.isBound
                  ? Icons.favorite_rounded
                  : Icons.group_add_rounded,
              size: 20,
              color: badge.isBound ? tokens.peach : tokens.sage,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '饭搭子与共享小组件',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    if (badge.unreadNudgeCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: tokens.coral,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: badge.unreadNudgeCount > 0
                        ? tokens.peach
                        : tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: tokens.inkMuted,
          ),
        ],
      ),
    );
  }
}
