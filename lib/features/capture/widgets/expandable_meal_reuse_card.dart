import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/domain/meal_reuse_helper.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';
import 'meal_reuse_card.dart';

/// 支持点击展开并按食物子条目勾选部分复用的历史餐次卡片。
class ExpandableMealReuseCard extends ConsumerStatefulWidget {
  const ExpandableMealReuseCard({
    super.key,
    required this.source,
    required this.target,
    this.onLogged,
  });

  final RecentMealSummary source;
  final MealType target;
  final VoidCallback? onLogged;

  @override
  ConsumerState<ExpandableMealReuseCard> createState() =>
      _ExpandableMealReuseCardState();
}

class _ExpandableMealReuseCardState
    extends ConsumerState<ExpandableMealReuseCard> {
  bool _expanded = false;
  late Set<int> _selectedIndices;

  @override
  void initState() {
    super.initState();
    _selectedIndices = _allIndices(widget.source.items.length);
  }

  bool _sameItems(List<RecentMealItem> a, List<RecentMealItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].grams != b[i].grams) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant ExpandableMealReuseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final mealChanged =
        oldWidget.source.date != widget.source.date ||
        oldWidget.source.mealType != widget.source.mealType;
    if (mealChanged || !_sameItems(oldWidget.source.items, widget.source.items)) {
      _selectedIndices = _allIndices(widget.source.items.length);
      if (mealChanged) _expanded = false;
    }
  }

  Set<int> _allIndices(int count) => {for (var i = 0; i < count; i++) i};

  /// 切换单个食物条目的勾选状态。
  void _toggleItem(int index) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIndices.contains(index)) {
        _selectedIndices.remove(index);
      } else {
        _selectedIndices.add(index);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
    final tokens = context.tokens;
    final source = widget.source;
    final items = source.items;
    final canPick = items.isNotEmpty;
    final selectedCount = canPick ? _selectedIndices.length : source.itemCount;
    final allSelected = !canPick || selectedCount == items.length;
    final noneSelected = canPick && selectedCount == 0;
    final selectedItems = [
      for (var i = 0; i < items.length; i++)
        if (_selectedIndices.contains(i)) items[i],
    ];
    final selectedCalories = allSelected
        ? source.totals.calories
        : selectedItems.fold<double>(0, (sum, item) => sum + item.calories);

    final baseDisabled =
        mealCopyBusy ||
        hasUncertainCopy ||
        busy ||
        BizDate.isFuture(selectedDate, referenceToday: today);
    final onCopy = (baseDisabled || noneSelected)
        ? null
        : () {
            final ctrl = ref.read(bodyTraceControllerProvider.notifier);
            if (allSelected) {
              runMealCopyAction(
                context,
                () => ctrl.copyMeal(
                  source: source,
                  targetMealType: widget.target,
                ),
                widget.target,
                widget.onLogged,
              );
            } else {
              runMealCopyAction(
                context,
                () => ctrl.copyMealItems(
                  source: source,
                  targetMealType: widget.target,
                  items: selectedItems,
                ),
                widget.target,
                widget.onLogged,
                successMessage:
                    '已复用 ${selectedItems.length} 项到${widget.target.label}',
              );
            }
          };

    final buttonLabel = mealCopyBusy
        ? '请稍候'
        : noneSelected
        ? '请勾选'
        : allSelected
        ? '复用'
        : '复用 $selectedCount 项';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: AiryCard(
        padding: EdgeInsets.zero,
        gradient: tokens.mealStripGradient(source.mealType.apiValue),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: canPick
                  ? () {
                      HapticFeedback.selectionClick();
                      setState(() => _expanded = !_expanded);
                    }
                  : null,
              borderRadius: _expanded && canPick
                  ? const BorderRadius.vertical(
                      top: Radius.circular(BodyTraceTokens.cardRadius),
                    )
                  : BorderRadius.circular(BodyTraceTokens.cardRadius),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                child: Row(
                  children: [
                    StickerHero(
                      assetPath: StickerAssets.forMealType(
                        source.mealType.apiValue,
                      ),
                      size: 44,
                      showSparkles: false,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${formatRelativeMealDate(source.date, today)} · ${source.label}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ),
                              if (canPick) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  _expanded
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: tokens.inkMuted,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            summarizeMealItems(items),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: tokens.inkSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            allSelected
                                ? '${source.itemCount} 项 · ${NutritionMath.formatNumber(selectedCalories)} kcal'
                                : '已选 $selectedCount/${items.length} 项 · ${NutritionMath.formatNumber(selectedCalories)} kcal',
                            style: TextStyle(
                              color: tokens.inkMuted,
                              fontSize: 11.5,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: onCopy,
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.charcoal,
                        foregroundColor: tokens.inkOnDark,
                        disabledBackgroundColor: tokens.pillMuted,
                        disabledForegroundColor: tokens.inkMuted,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(buttonLabel),
                    ),
                  ],
                ),
              ),
            ),
            if (_expanded && canPick) ...[
              const Divider(height: 1),
              ColoredBox(
                color: tokens.card.withValues(alpha: 0.9),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            '勾选需要复用的条目',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkSecondary,
                            ),
                          ),
                          const Spacer(),
                          if (!allSelected)
                            GestureDetector(
                              onTap: baseDisabled
                                  ? null
                                  : () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () => _selectedIndices = _allIndices(
                                          items.length,
                                        ),
                                      );
                                    },
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Text(
                                  '恢复全选',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.sage,
                                  ),
                                ),
                              ),
                            )
                          else
                            Text(
                              '全选将整餐复制',
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.inkMuted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _ReuseItemPickerRow(
                          key: ValueKey(
                            'reuse_pick_${source.date}_${source.mealType.apiValue}_$i',
                          ),
                          item: items[i],
                          checked: _selectedIndices.contains(i),
                          onTap: baseDisabled ? null : () => _toggleItem(i),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 展开态餐次卡片内的单个食物勾选行。
class _ReuseItemPickerRow extends StatelessWidget {
  const _ReuseItemPickerRow({
    super.key,
    required this.item,
    required this.checked,
    required this.onTap,
  });

  final RecentMealItem item;
  final bool checked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 19,
              height: 19,
              decoration: BoxDecoration(
                color: checked ? tokens.charcoal : tokens.pill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: checked
                  ? Icon(Icons.check_rounded, size: 13, color: tokens.inkOnDark)
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: item.name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: checked ? tokens.inkPrimary : tokens.inkMuted,
                        decoration: checked ? null : TextDecoration.lineThrough,
                      ),
                    ),
                    TextSpan(
                      text: '  ${NutritionMath.formatNumber(item.grams)}g',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkMuted,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${NutritionMath.formatNumber(item.calories)} kcal',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: checked ? tokens.inkSecondary : tokens.inkMuted,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
