import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../../../core/widgets/sticker_hero.dart';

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
