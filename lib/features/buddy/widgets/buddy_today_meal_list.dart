import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/buddy/buddy_models.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 方案 A 双人今日饮食摘要并排卡片 + 搭子今日餐单明细 + 细粒度共享隐私设置卡片。
class BuddyComparisonSummaryCard extends StatelessWidget {
  const BuddyComparisonSummaryCard({
    super.key,
    required this.buddy,
    required this.me,
    required this.streakDays,
  });

  final BuddyPersonSummary buddy;
  final BuddyPersonSummary me;
  final int streakDays;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      radius: BodyTraceTokens.cardRadius,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '今日双人食光',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.sageSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  streakDays > 0 ? '共同打卡 $streakDays 天 ✦' : '今天一起打卡 ✦',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.sage,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _PersonColumn(
                    person: buddy,
                    accentColor: tokens.peach,
                    isMe: false,
                  ),
                ),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  color: tokens.hairline,
                ),
                Expanded(
                  child: _PersonColumn(
                    person: me,
                    accentColor: tokens.sage,
                    isMe: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonColumn extends StatelessWidget {
  const _PersonColumn({
    required this.person,
    required this.accentColor,
    required this.isMe,
  });

  final BuddyPersonSummary person;
  final Color accentColor;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final latest = person.latestMeal;
    final progress = (person.consumedKcal != null &&
            person.goalKcal != null &&
            person.goalKcal! > 0)
        ? (person.consumedKcal! / person.goalKcal!).clamp(0.0, 1.0)
        : (person.mealsCount / 4.0).clamp(0.0, 1.0);
    final isOver =
        person.remainingKcal != null && person.remainingKcal! < 0;

    final kcalText = !person.caloriesShared
        ? '${person.mealsCount}/4 餐'
        : isMe && person.remainingKcal != null
        ? (isOver
              ? '超 ${person.remainingKcal!.abs()}'
              : '余 ${person.remainingKcal} kcal')
        : '${person.consumedKcal ?? 0} kcal';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            BuddyMealThumbnail(
              thumbUrl: person.photosShared ? latest?.thumbUrl : null,
              mealType: latest?.mealType ?? MealType.lunch,
              size: 44,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMe ? '我' : person.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    latest == null ? '暂未记餐' : latest.foodName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            BuddyMealSlotDots(slots: person.mealSlots),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                kcalText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isOver ? tokens.coral : tokens.inkSecondary,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 4,
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: tokens.pillMuted,
              valueColor: AlwaysStoppedAnimation<Color>(
                isOver ? tokens.coral : accentColor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 四餐打卡圆点（早·暖金 / 午·鼠尾草 / 晚·蜜桃 / 加·薰衣草）。
class BuddyMealSlotDots extends StatelessWidget {
  const BuddyMealSlotDots({super.key, required this.slots});

  final BuddyMealSlots slots;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final items = <(bool, Color)>[
      (slots.breakfast, tokens.honey),
      (slots.lunch, tokens.sage),
      (slots.dinner, tokens.peach),
      (slots.snack, tokens.lavender),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: items[i].$1 ? items[i].$2 : tokens.pillMuted,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ],
    );
  }
}

/// 餐照缩略图容器：有餐照展示圆角实拍，关闭餐照或无图时无缝回退至对应餐次的写实白边贴纸。
class BuddyMealThumbnail extends StatelessWidget {
  const BuddyMealThumbnail({
    super.key,
    required this.thumbUrl,
    required this.mealType,
    this.size = 44,
  });

  final String? thumbUrl;
  final MealType mealType;
  final double size;

  String get _fallbackSticker => switch (mealType) {
    MealType.breakfast => StickerAssets.bun,
    MealType.lunch => StickerAssets.salad,
    MealType.dinner => StickerAssets.salmon,
    MealType.snack => StickerAssets.mealSnack,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final url = thumbUrl?.trim() ?? '';
    final radius = size * 0.28;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tokens.pill,
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: url.isNotEmpty
          ? Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Padding(
                padding: const EdgeInsets.all(4),
                child: Image.asset(_fallbackSticker, fit: BoxFit.contain),
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(4),
              child: Image.asset(_fallbackSticker, fit: BoxFit.contain),
            ),
    );
  }
}

/// 搭子今日餐单卡片。
class BuddyTodayMealListCard extends StatelessWidget {
  const BuddyTodayMealListCard({super.key, required this.buddy});

  final BuddyPersonSummary buddy;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      radius: BodyTraceTokens.cardRadius,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${buddy.displayName} 的今日餐单',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              Text(
                buddy.caloriesShared && buddy.consumedKcal != null
                    ? '已摄入 ${buddy.consumedKcal} kcal'
                    : '${buddy.mealsCount} 餐已打卡',
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (buddy.meals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  const StickerHero(
                    assetPath: StickerAssets.bun,
                    size: 46,
                    showSparkles: false,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${buddy.displayName} 今天还没记录第一餐，点上方温柔提醒一下吧',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < buddy.meals.length; i++) ...[
                  if (i > 0)
                    Divider(height: 18, thickness: 1, color: tokens.hairline),
                  Row(
                    children: [
                      BuddyMealThumbnail(
                        thumbUrl:
                            buddy.photosShared ? buddy.meals[i].thumbUrl : null,
                        mealType: buddy.meals[i].mealType,
                        size: 42,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              buddy.meals[i].foodSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${buddy.meals[i].label} · ${buddy.meals[i].timeHHmm}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.inkMuted,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (buddy.caloriesShared &&
                          buddy.meals[i].calories != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          '${buddy.meals[i].calories} kcal',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// 共享隐私开关、iOS 桌面小组件添加指引与随时解绑卡片。
class BuddyPrivacyAndWidgetCard extends StatelessWidget {
  const BuddyPrivacyAndWidgetCard({
    super.key,
    required this.preferences,
    required this.busy,
    required this.onTogglePhotos,
    required this.onToggleCalories,
    required this.onUnbind,
  });

  final BuddyPreferences preferences;
  final bool busy;
  final ValueChanged<bool> onTogglePhotos;
  final ValueChanged<bool> onToggleCalories;
  final VoidCallback onUnbind;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      radius: BodyTraceTokens.cardRadius,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '共享隐私与桌面小组件',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 10),
          _PrivacySwitchRow(
            key: const ValueKey('buddy-share-photos-switch'),
            title: '向搭子展示我的餐照缩略图',
            subtitle: '关闭后对方桌面自动显示写实食物贴纸',
            value: preferences.sharePhotos,
            enabled: !busy,
            onChanged: onTogglePhotos,
          ),
          Divider(height: 18, thickness: 1, color: tokens.hairline),
          _PrivacySwitchRow(
            key: const ValueKey('buddy-share-calories-switch'),
            title: '向搭子展示我的具体热量数值',
            subtitle: '关闭后仅展示早/午/晚/加餐打卡点阵',
            value: preferences.shareCalories,
            enabled: !busy,
            onChanged: onToggleCalories,
          ),
          Divider(height: 20, thickness: 1, color: tokens.hairline),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.pill,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.widgets_rounded, size: 17, color: tokens.sage),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '添加桌面组件：长按 iPhone 桌面空白处 → 点左上角「+」→ 搜索 BodyTrace → 选择「饭搭子食光」中号或大号卡片。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.55,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '解绑后将立即清空双方桌面共享卡片',
                  style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                ),
              ),
              TextButton(
                key: const ValueKey('buddy-unbind-btn'),
                onPressed: busy
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        onUnbind();
                      },
                child: Text(
                  '解除绑定',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.coral,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PrivacySwitchRow extends StatelessWidget {
  const _PrivacySwitchRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Switch.adaptive(
          value: value,
          activeTrackColor: tokens.sage,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}
