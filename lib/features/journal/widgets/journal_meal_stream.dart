import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../capture/meal_reuse_panel.dart';
import 'journal_quick_strips.dart';

/// 「今日食光」加载、异常、离线无缓存与待确认复制结果状态提示区。
class JournalStatusNotices extends StatelessWidget {
  const JournalStatusNotices({
    super.key,
    required this.selectedDate,
    required this.isToday,
    required this.hasSummary,
    required this.busy,
    required this.isOfflineCached,
    required this.hasUncertainMealCopy,
    required this.errorMessage,
    required this.onRetryRefresh,
  });

  final String selectedDate;
  final bool isToday;
  final bool hasSummary;
  final bool busy;
  final bool isOfflineCached;
  final bool hasUncertainMealCopy;
  final String? errorMessage;
  final VoidCallback onRetryRefresh;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorMessage != null)
          AiryCard(
            child: Row(
              children: [
                Expanded(child: Text(errorMessage!)),
                TextButton(
                  onPressed: busy ? null : onRetryRefresh,
                  child: const Text('重试刷新'),
                ),
              ],
            ),
          ),
        if (!hasSummary && busy)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: '正在加载日记'),
            ),
          ),
        if (!hasSummary && !busy && isOfflineCached)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AiryCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isToday
                        ? '今日暂无离线缓存'
                        : '${BizDate.displayMonthDay(selectedDate)}暂无离线缓存',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '可点击上方日期条回看近期已同步记录，或恢复网络后点击顶部「重试连接」。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (hasUncertainMealCopy) const UncertainCopyBanner(),
      ],
    );
  }
}

/// 「今日餐食贴纸」流区域：含复用历史入口、近期同餐次推荐、餐袋卡片流、空口袋引导与未记餐次快捷补记条。
class JournalMealStreamSection extends StatelessWidget {
  const JournalMealStreamSection({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.isToday,
    required this.groups,
    required this.recordedMealTypes,
    required this.missingMeals,
    required this.shortcuts,
    required this.recentMealsError,
    required this.onRetryRecentMeals,
    required this.onOpenHistory,
    required this.onOpenCapture,
    required this.onQuickLogMeal,
    required this.buildMealPouchCard,
  });

  final String selectedDate;
  final String today;
  final bool isToday;
  final List<MealGroup> groups;
  final Set<MealType> recordedMealTypes;
  final List<MealType> missingMeals;
  final Map<MealType, RecentMealSummary> shortcuts;
  final String? recentMealsError;
  final VoidCallback onRetryRecentMeals;
  final void Function([MealType? target]) onOpenHistory;
  final VoidCallback onOpenCapture;
  final ValueChanged<MealType> onQuickLogMeal;
  final Widget Function(String date, MealGroup group) buildMealPouchCard;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              isToday ? '今日餐食贴纸' : '当日餐食贴纸',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => onOpenHistory(),
              borderRadius: BorderRadius.circular(999),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 36),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '复用历史',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: tokens.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (recentMealsError != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onRetryRecentMeals,
              child: const Text('历史餐次加载失败，重试'),
            ),
          ),
        if (shortcuts.isEmpty && recordedMealTypes.isEmpty)
          JournalEmptyPocketCard(
            selectedDate: selectedDate,
            isToday: isToday,
            onTap: onOpenCapture,
          )
        else ...[
          if (shortcuts.isNotEmpty) ...[
            QuickReuseStrip(
              shortcuts: [
                for (final type in MealType.values)
                  if (shortcuts[type] case final source?) (type, source),
              ],
              onOpenHistory: (type) => onOpenHistory(type),
            ),
            const SizedBox(height: 12),
          ],
          for (final group in groups)
            if (recordedMealTypes.contains(group.mealType)) ...[
              buildMealPouchCard(selectedDate, group),
              const SizedBox(height: 12),
            ],
        ],
        if (!BizDate.isFuture(selectedDate, referenceToday: today) &&
            missingMeals.isNotEmpty) ...[
          if (recordedMealTypes.isEmpty) const SizedBox(height: 12),
          MissingMealsQuickStrip(
            missingMeals: missingMeals,
            onTapMeal: onQuickLogMeal,
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
