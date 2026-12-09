import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../../../core/widgets/sticker_hero.dart';
import '../../capture/meal_reuse_panel.dart';

/// 近期同餐次一键复用横滑快捷条（单条时满宽展示，多条时支持横向滑动）。
class QuickReuseStrip extends StatelessWidget {
  const QuickReuseStrip({
    super.key,
    required this.shortcuts,
    required this.onOpenHistory,
  });

  /// 待复用的（目标餐次，最近一次同餐次历史快照）列表。
  final List<(MealType, RecentMealSummary)> shortcuts;

  /// 点击打开完整近 14 天历史餐次复用面板。
  final void Function(MealType target) onOpenHistory;

  @override
  Widget build(BuildContext context) {
    if (shortcuts.length == 1) {
      final (type, source) = shortcuts.single;
      return MealReuseCard(
        source: source,
        target: type,
        onOpenHistory: () => onOpenHistory(type),
      );
    }

    final cardWidth = (MediaQuery.sizeOf(context).width - 68).clamp(
      260.0,
      324.0,
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < shortcuts.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            SizedBox(
              width: cardWidth,
              child: MealReuseCard(
                source: shortcuts[i].$2,
                target: shortcuts[i].$1,
                onOpenHistory: () => onOpenHistory(shortcuts[i].$1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 当日尚未记录任何食物/餐照的餐次粉彩快捷补记芯片横条。
class MissingMealsQuickStrip extends StatelessWidget {
  const MissingMealsQuickStrip({
    super.key,
    required this.missingMeals,
    required this.onTapMeal,
  });

  final List<MealType> missingMeals;
  final ValueChanged<MealType> onTapMeal;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SingleChildScrollView(
      key: const ValueKey('journal-missing-meals-strip'),
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < missingMeals.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            BodyTraceSoftChip(
              key: ValueKey('journal-quick-add-${missingMeals[i].apiValue}'),
              label: '+ ${missingMeals[i].label}',
              backgroundColor: tokens.mealSoft(missingMeals[i].apiValue),
              foregroundColor: tokens.inkPrimary,
              fontSize: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              onTap: () => onTapMeal(missingMeals[i]),
            ),
          ],
        ],
      ),
    );
  }
}

/// 当日无任何餐食贴纸、餐照或历史复用推荐时的空状态引导浮卡。
class JournalEmptyPocketCard extends StatelessWidget {
  const JournalEmptyPocketCard({
    super.key,
    required this.selectedDate,
    required this.isToday,
    required this.onTap,
  });

  final String selectedDate;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      onTap: onTap,
      child: Row(
        children: [
          const StickerHero(
            assetPath: StickerAssets.mealLunch,
            size: 62,
            showSparkles: false,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '口袋还是空的',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isToday
                      ? '点底部 + 拍张餐照，或输入吃了什么贴进今天'
                      : '点底部 + 拍张餐照，或输入吃了什么贴进${BizDate.displayMonthDay(selectedDate)}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.inkSecondary,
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

/// 「今日食光」底部双列迷你贴纸摘要卡（每日补剂打卡进度 + 最新体重速览）。
///
/// 仅接收标量原始类型（[suppCompleted]、[suppPlanned]、[latestWeightValue]），
/// 配合上层 `.select` 保证血压/体脂录入或时间窗口切换不会引起无效重建。
class JournalMiniSummaryRow extends StatelessWidget {
  const JournalMiniSummaryRow({
    super.key,
    required this.suppCompleted,
    required this.suppPlanned,
    required this.latestWeightValue,
    required this.onOpenSupplements,
    required this.onOpenBody,
  });

  /// 所选业务日期已打卡的补剂次数；若当日不在近期摘要中则为 `null`。
  final int? suppCompleted;

  /// 所选业务日期计划服用的补剂总次数；若当日不在近期摘要中则为 `null`。
  final int? suppPlanned;

  /// 最新体重数值字符串（如 `"68.40"`）；未记录时为 `null`。
  final String? latestWeightValue;

  /// 点击跳转至「每日补剂」标签页。
  final VoidCallback onOpenSupplements;

  /// 点击跳转至「身体变化」标签页。
  final VoidCallback onOpenBody;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasSuppSummary = suppCompleted != null && suppPlanned != null;

    return Row(
      children: [
        Expanded(
          child: AiryCard(
            radius: BodyTraceTokens.miniCardRadius,
            padding: const EdgeInsets.all(14),
            onTap: onOpenSupplements,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const StickerHero(
                      assetPath: StickerAssets.supplements,
                      size: 46,
                      showSparkles: false,
                    ),
                    const Spacer(),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '每日补剂',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hasSuppSummary
                      ? '$suppCompleted / $suppPlanned 已打卡'
                      : '点击打卡',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AiryCard(
            radius: BodyTraceTokens.miniCardRadius,
            padding: const EdgeInsets.all(14),
            onTap: onOpenBody,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const StickerHero(
                      assetPath: StickerAssets.scale,
                      size: 46,
                      showSparkles: false,
                    ),
                    const Spacer(),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '最新体重',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  latestWeightValue != null ? '$latestWeightValue kg' : '暂未记录',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
