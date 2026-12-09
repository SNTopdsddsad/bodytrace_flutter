import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/domain/meal_reuse_helper.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/network/api_client.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';
import 'expandable_meal_reuse_card.dart';

export 'expandable_meal_reuse_card.dart' show ExpandableMealReuseCard;

/// 执行历史餐次或子条目复制动作，并在成功后弹出 SnackBar 与触发完成回调。
Future<void> runMealCopyAction(
  BuildContext context,
  Future<bool> Function() action,
  MealType target,
  VoidCallback? onLogged, {
  String? successMessage,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final route = ModalRoute.of(context);
  try {
    final copied = await action();
    if (!messenger.mounted || !copied) return;
    messenger.showSnackBar(
      SnackBar(content: Text(successMessage ?? '已复用到${target.label}')),
    );
    if (route?.isCurrent == true) onLogged?.call();
  } catch (error) {
    if (context.mounted) showMealCopyError(context, error);
  }
}

/// 统一展示餐次复用错误提示。
void showMealCopyError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(error is ApiException ? error.message : '操作失败，请稍后重试。'),
    ),
  );
}

/// 历史餐次复用卡片组件。
///
/// 当传入 [onOpenHistory] 时渲染为紧凑胶囊型快捷复用条（用于今日口袋空餐次推荐）；
/// 未传入时委托给 [ExpandableMealReuseCard] 渲染支持展开按单品勾选复用的完整渐变贴纸卡片。
class MealReuseCard extends ConsumerWidget {
  const MealReuseCard({
    super.key,
    required this.source,
    required this.target,
    this.onLogged,
    this.onOpenHistory,
  });

  final RecentMealSummary source;
  final MealType target;
  final VoidCallback? onLogged;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (onOpenHistory == null) {
      return ExpandableMealReuseCard(
        source: source,
        target: target,
        onLogged: onLogged,
      );
    }

    final tokens = context.tokens;
    final (today, selectedDate, mealCopyBusy, hasUncertainCopy, busy) = ref
        .watch(
          bodyTraceControllerProvider.select(
            (s) => (
              s.today,
              s.selectedDate,
              s.mealCopyBusy,
              s.uncertainMealCopy != null,
              s.busy,
            ),
          ),
        );
    final disabled =
        mealCopyBusy ||
        hasUncertainCopy ||
        busy ||
        BizDate.isFuture(selectedDate, referenceToday: today);
    final onCopy = disabled
        ? null
        : () => runMealCopyAction(
            context,
            () => ref
                .read(bodyTraceControllerProvider.notifier)
                .copyMeal(source: source, targetMealType: target),
            target,
            onLogged,
          );

    return AiryCard(
      radius: 999,
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
      gradient: tokens.mealStripGradient(target.apiValue),
      onTap: onOpenHistory,
      child: Row(
        children: [
          StickerHero(
            assetPath: StickerAssets.forMealType(target.apiValue),
            size: 34,
            showSparkles: false,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        formatQuickReuseTitle(source, today),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${NutritionMath.formatNumber(source.totals.calories)} kcal',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 11,
                        color: tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  summarizeMealItems(source.items),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: tokens.inkSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onCopy,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.pill,
              foregroundColor: tokens.inkPrimary,
              disabledBackgroundColor: tokens.pillMuted,
              disabledForegroundColor: tokens.inkMuted,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(mealCopyBusy ? '请稍候' : '复用'),
          ),
        ],
      ),
    );
  }
}
