import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../meal_action_widgets.dart';
import '../meal_photo_card.dart';

/// 统一餐次贴纸口袋卡片（「一餐一袋」）。
///
/// 将单餐的写实美食贴纸/餐照缩略槽、`+ 记餐` 与拍餐照快捷胶囊、
/// 待核对餐照提示以及 `#F1EFEA` 发丝线分隔的食物条目整合在同一张柔和渐变浮卡内。
class MealPouchCard extends ConsumerWidget {
  const MealPouchCard({
    super.key,
    required this.date,
    required this.group,
    required this.openSwipeKey,
    required this.onTapEntry,
    required this.onDeleteEntry,
    required this.onLongPressEntry,
    required this.onClearMeal,
    required this.onLongPressHeader,
    required this.onQuickLog,
  });

  /// 所属业务日期（`YYYY-MM-DD`）。
  final String date;

  /// 当前餐次分组数据（含食物明细、已上传餐照与乐观并发版本号）。
  final MealGroup group;

  /// 页面级共享左滑展开句柄，保证同一时刻仅有一行处于左滑露出态。
  final ValueNotifier<String?> openSwipeKey;

  /// 轻点单条食物进入贴纸营养详情页。
  final void Function(MealEntry entry) onTapEntry;

  /// 左滑删除单条食物（进入延迟撤销窗口）。
  final void Function(MealEntry entry) onDeleteEntry;

  /// 长按单条食物弹出胶囊快捷菜单（改克数 / 删除 / 清空本餐）。
  final void Function(MealEntry entry, MealGroup group, Rect anchorRect)
  onLongPressEntry;

  /// 左滑餐次头部触发清空本餐流程。
  final void Function(MealType mealType) onClearMeal;

  /// 长按餐次头部弹出清空本餐胶囊菜单。
  final void Function(MealGroup group, Rect anchorRect) onLongPressHeader;

  /// 点击 `+ 记餐` 胶囊直接进入该餐次的文字/食物库录入页。
  final void Function(MealType mealType) onQuickLog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    // 仅订阅与当前餐次卡片交互直接相关的 3 个原始布尔值（避免分配新集合字面量）：
    // 1. isFuture：判断该业务日期是否处于未来禁用态；
    // 2. clearBusy：餐次清空或餐照清理进行中时锁定滑块与记餐按钮；
    // 3. hasPending：当前日期与餐次是否存在待核对/待重试餐照。
    // 如此身体指标、补剂打卡、AI 草稿或其他餐次的待传照片变更均不会触发本卡片重建。
    final (isFuture, clearBusy, hasPending) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          BizDate.isFuture(date, referenceToday: s.today),
          s.mealClearBusy || s.photoClearing,
          s.pendingPhotos.any(
            (p) => p.slot.date == date && p.slot.mealType == group.mealType,
          ),
        ),
      ),
    );

    final entries = group.entries;
    final hasEntries = entries.isNotEmpty;
    final canClearHeader =
        !isFuture && !clearBusy && (hasEntries || group.photos.isNotEmpty);
    final totalCarbs = entries.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalProtein = entries.fold<double>(0, (sum, e) => sum + e.protein);
    final totalFat = entries.fold<double>(0, (sum, e) => sum + e.fat);

    return AiryCard(
      padding: EdgeInsets.fromLTRB(16, 14, 16, hasEntries ? 6 : 14),
      gradient: tokens.mealPouchGradient(group.mealType.apiValue),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwipeableMealActionTile(
            key: ValueKey('meal-header-$date-${group.mealType.apiValue}'),
            swipeKey: 'header:$date:${group.mealType.apiValue}',
            openSwipeKey: openSwipeKey,
            actionLabel: '清空${group.label}',
            actionSemanticLabel: '清空${group.label}',
            actionWidth: 96,
            enabled: canClearHeader,
            onTriggerAction: () => onClearMeal(group.mealType),
            onLongPress: canClearHeader
                ? (rect) => onLongPressHeader(group, rect)
                : null,
            child: Row(
              children: [
                MealPhotoHeroSlot(
                  group: group,
                  heroTag: entries.length == 1
                      ? 'meal-sticker-${entries.single.id}'
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  group.label,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.card.withValues(alpha: 0.86),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    hasEntries ? '${entries.length} 项' : '餐照',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: tokens.inkSecondary,
                                      fontFeatures: AppTheme.tabularNums,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                MealQuickLogPill(
                                  mealType: group.mealType,
                                  disabled: isFuture || clearBusy,
                                  onTap: () => onQuickLog(group.mealType),
                                ),
                                MealPhotoCapturePill(date: date, group: group),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
                      if (hasEntries)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: NutritionMath.formatNumber(
                                  group.totalCalories,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              TextSpan(
                                text:
                                    ' kcal · 碳${NutritionMath.formatNumber(totalCarbs)} 蛋${NutritionMath.formatNumber(totalProtein)} 脂${NutritionMath.formatNumber(totalFat)}',
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        )
                      else
                        Text(
                          group.photos.isNotEmpty
                              ? '${group.photos.length} 张餐照贴纸'
                              : '餐照待核对',
                          style: TextStyle(
                            fontSize: 12,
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
          if (hasPending) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: tokens.hairline),
            const SizedBox(height: 8),
            MealPendingPhotosNotice(date: date, group: group),
          ],
          if (hasEntries) ...[
            const SizedBox(height: 12),
            for (final entry in entries) ...[
              Divider(height: 1, thickness: 1, color: tokens.hairline),
              SwipeableMealActionTile(
                key: ValueKey('meal-row-${entry.id}'),
                swipeKey: 'entry:${entry.id}',
                openSwipeKey: openSwipeKey,
                actionLabel: '删除',
                fullSwipeLabel: '松手即删',
                actionSemanticLabel: '删除 ${entry.name}',
                enabled: !clearBusy,
                onTap: () => onTapEntry(entry),
                onTriggerAction: () => onDeleteEntry(entry),
                onLongPress: (rect) => onLongPressEntry(entry, group, rect),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    entry.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${NutritionMath.formatNumber(entry.grams)}g',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.inkMuted,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '蛋白 ${NutritionMath.formatNumber(entry.protein)}g · 碳水 ${NutritionMath.formatNumber(entry.carbs)}g · 脂肪 ${NutritionMath.formatNumber(entry.fat)}g',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.inkMuted,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            NutritionMath.formatNumber(entry.calories),
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                          Text(
                            'kcal',
                            style: TextStyle(
                              fontSize: 10,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// 与 [MealPhotoCapturePill] 视觉对齐的半透磨砂「+ 记餐」胶囊按钮，
/// 点击直达该餐次的文字/食物库录入模式而无需先启动相机。
class MealQuickLogPill extends StatelessWidget {
  const MealQuickLogPill({
    super.key,
    required this.mealType,
    required this.disabled,
    required this.onTap,
  });

  final MealType mealType;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return TextButton(
      key: ValueKey('meal-quick-log-${mealType.apiValue}'),
      onPressed: disabled ? null : onTap,
      style: TextButton.styleFrom(
        backgroundColor: disabled
            ? tokens.pill
            : tokens.card.withValues(alpha: 0.92),
        foregroundColor: tokens.inkPrimary,
        disabledForegroundColor: tokens.inkMuted,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
      child: const Text('+ 记餐'),
    );
  }
}
