import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import 'meal_reuse_card.dart';

/// 餐次复用结果待确认时的幂等核对横幅。
///
/// 当网络超时或 5xx 导致复制请求响应不确定时展示，引导用户刷新当日汇总核对、
/// 使用原 `requestId` 幂等重试，或在确认已入账后安全关闭提醒，防止重复记餐。
class UncertainCopyBanner extends ConsumerWidget {
  const UncertainCopyBanner({super.key, this.onLogged});

  final VoidCallback? onLogged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final (attempt, selectedDate, mealCopyBusy, busy, summary) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.uncertainMealCopy,
          s.selectedDate,
          s.mealCopyBusy,
          s.busy,
          s.summary,
        ),
      ),
    );
    if (attempt == null) return const SizedBox.shrink();
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    final isTargetDate = attempt.targetDate == selectedDate;
    final isBusy = mealCopyBusy || busy;
    final checkedEntries = summary?.byMeal
        .where((group) => group.mealType == attempt.targetMealType)
        .firstOrNull
        ?.entries;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AiryCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: tokens.coral,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${BizDate.displayMonthDay(attempt.targetDate)} · ${attempt.targetMealType.label}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              attempt.message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 10),
            if (!isTargetDate)
              BodyTraceSoftChip(
                label: '回到原日期核对',
                onTap: isBusy
                    ? null
                    : () => controller.selectDate(attempt.targetDate),
              )
            else ...[
              if (attempt.summaryChecked && checkedEntries != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    checkedEntries.isEmpty
                        ? '该餐次暂无条目'
                        : checkedEntries
                              .map(
                                (e) =>
                                    '${e.name} ${NutritionMath.formatNumber(e.grams)}g',
                              )
                              .join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  BodyTraceSoftChip(
                    label: '刷新核对',
                    onTap: isBusy
                        ? null
                        : () async {
                            try {
                              await controller.verifyUncertainMealCopy();
                            } catch (error) {
                              if (context.mounted) {
                                showMealCopyError(context, error);
                              }
                            }
                          },
                  ),
                  BodyTraceSoftChip(
                    label: '用原编号重试',
                    selected: true,
                    onTap: isBusy
                        ? null
                        : () => runMealCopyAction(
                            context,
                            controller.retryUncertainMealCopy,
                            attempt.targetMealType,
                            onLogged,
                          ),
                  ),
                  if (attempt.summaryChecked &&
                      checkedEntries?.isNotEmpty == true)
                    BodyTraceSoftChip(
                      label: '确认已入账，关闭提醒',
                      backgroundColor: tokens.sageSoft,
                      foregroundColor: tokens.sage,
                      onTap: isBusy
                          ? null
                          : controller.confirmUncertainMealCopy,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
