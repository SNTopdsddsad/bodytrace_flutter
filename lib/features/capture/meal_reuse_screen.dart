import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import 'meal_reuse_panel.dart';
import 'sheets/capture_action_helpers.dart';

/// 独立的「复用历史」二级页面。
///
/// 与「营养趋势」同源的极简二级页结构：
/// 1. 顶部圆形返回按钮 + 标题 + 右侧「复用到今日 / 日期」轻柔胶囊；
/// 2. 动态餐次粉彩氛围渐变 + 全宽四餐次分段切换胶囊；
/// 3. 下方直接承接近 14 天历史餐次列表，支持整餐复用与展开单品勾选复用。
class MealReuseScreen extends ConsumerStatefulWidget {
  const MealReuseScreen({super.key, this.initialMealType});

  /// 默认选中的目标餐次；留空时按东八区当前时段自动推断。
  final MealType? initialMealType;

  @override
  ConsumerState<MealReuseScreen> createState() => _MealReuseScreenState();
}

class _MealReuseScreenState extends ConsumerState<MealReuseScreen> {
  late MealType _mealType;

  BodyTraceController get _ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _mealType = resolveDefaultCaptureMealType(widget.initialMealType);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..clearSnackBars()
        ..removeCurrentSnackBar();
      final state = ref.read(bodyTraceControllerProvider);
      if (state.recentMealsDate != state.selectedDate &&
          state.recentMealsError == null &&
          !state.busy) {
        unawaited(_ctrl.loadRecentMeals());
      }
    });
  }

  Future<void> _refreshRecentMeals() => _ctrl.loadRecentMeals();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 精细化 `.select` 订阅：仅提取本页顶栏与禁用态所需标量，避免无关状态抖动触发整页重建。
    final (today, selectedDate, mealCopyBusy, busy) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (s.today, s.selectedDate, s.mealCopyBusy, s.busy),
      ),
    );
    final isToday = selectedDate == today;
    final writing = mealCopyBusy || busy;

    return AmbientScaffold(
      wash: tokens.mealAmbientWash(_mealType.apiValue),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: RefreshIndicator(
            color: tokens.charcoal,
            onRefresh: _refreshRecentMeals,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                BodyTraceTokens.pagePaddingH,
                12,
                BodyTraceTokens.pagePaddingH,
                32,
              ),
              children: [
                _MealReuseHeader(
                  targetDateLabel: isToday
                      ? '复用到今日'
                      : '复用到 ${BizDate.displayMonthDay(selectedDate)}',
                  onBack: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(height: 14),
                AbsorbPointer(
                  absorbing: writing,
                  child: _MealTargetSegmentedBar(
                    selected: _mealType,
                    onChanged: (next) => setState(() => _mealType = next),
                  ),
                ),
                const SizedBox(height: 14),
                MealReusePanel(
                  target: _mealType,
                  onLogged: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 复用历史独立二级页顶栏：圆形返回按钮 + 主标题 + 目标日期轻胶囊。
class _MealReuseHeader extends StatelessWidget {
  const _MealReuseHeader({
    required this.targetDateLabel,
    required this.onBack,
  });

  final String targetDateLabel;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        Tooltip(
          message: '返回',
          child: Material(
            color: tokens.card.withValues(alpha: 0.72),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onBack,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  Icons.chevron_left_rounded,
                  size: 22,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('复用历史', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: tokens.card.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                targetDateLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkSecondary,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 全宽等分四餐次目标切换胶囊（早餐 / 午餐 / 晚餐 / 加餐）。
class _MealTargetSegmentedBar extends StatelessWidget {
  const _MealTargetSegmentedBar({
    required this.selected,
    required this.onChanged,
  });

  final MealType selected;
  final ValueChanged<MealType> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final trackColor = tokens.card.withValues(
      alpha: tokens.isDark ? 0.86 : 0.78,
    );

    return Container(
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(999),
        boxShadow: tokens.cardShadow,
      ),
      child: Row(
        children: [
          for (final type in MealType.values)
            Expanded(
              child: Tooltip(
                message: type.label,
                child: Semantics(
                  button: true,
                  selected: type == selected,
                  label: type.label,
                  child: GestureDetector(
                    onTap: () {
                      if (type != selected) {
                        HapticFeedback.selectionClick();
                        onChanged(type);
                      }
                    },
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7.5,
                      ),
                      decoration: BoxDecoration(
                        color: type == selected
                            ? tokens.charcoal
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        type.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: type == selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: type == selected
                              ? tokens.inkOnDark
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
