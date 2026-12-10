import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/auth_models.dart';
import '../../core/models/profile_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../ai/deepseek_config_sheet.dart';
import '../buddy/widgets/journal_buddy_pill.dart';
import '../foods/food_library_screen.dart';
import '../workouts/workouts_screen.dart';
import 'profile_editor_sheets.dart';
import 'profile_settings_screen.dart';
import 'widgets/daily_goals_card.dart';
import 'widgets/passport_identity_card.dart';
import 'widgets/tools_shelf_row.dart';
import 'widgets/weight_journey_card.dart';

export 'widgets/passport_identity_card.dart' show ProfileProTier;

/// 个人档案页通过 `.select` 订阅的最小状态切片（仅含标量、布尔值与稳定模型引用）。
typedef _ProfileScreenSlice = ({
  AuthUser? user,
  DailyGoals goals,
  UserProfile profile,
  bool isDemo,
  bool foodsLoaded,
  int foodsCount,
  bool deepSeekKeyConfigured,
  ProfileWeightScalarTuple weight,
});

/// Screen 07 · 我的档案（暖金手账通行证 · `wash-lavender`）。
///
/// 设置与账号管理已收纳至右上角「设置」胶囊进入的 [ProfileSettingsScreen]；
/// 根页面通过 Riverpod `.select` 隔离无关状态更新（补剂打卡、饮食拍记、血压/体脂录入、
/// 时间窗口切换、训练记录与 AI 草稿均零重建）。
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({
    super.key,
    this.onOpenBody,
    this.proTier = ProfileProTier.preview,
  });

  /// 调试态构建计数器（仅在 `assert` 下自增，Release 编译零开销，用于自动化测试验证 4-Tab 重建隔离）。
  static int debugBuildCount = 0;

  /// 点击底部体重追踪卡切换到「身体变化」Tab 的回调。
  final VoidCallback? onOpenBody;

  /// 会员书签条展示档位。
  final ProfileProTier proTier;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _aligningMacros = false;
  final ProfileWeightAnchorSelector _weightSelector =
      ProfileWeightAnchorSelector();

  /// 打开每日热量与宏量营养素配方编辑弹层。
  Future<void> _openGoalsEditor(DailyGoals current) async {
    final saved = await showDailyGoalsEditorSheet(
      context,
      initialGoals: current,
    );
    if (saved == null || !mounted) return;
    showProfileFloatingFeedback(
      context,
      '已保存每日目标 ${ProfileFormatters.formatCommaInt(saved.calories)} kcal',
    );
  }

  /// 按当前热量目标与既有宏量比例一键重新对齐碳水、蛋白质、脂肪克数。
  Future<void> _alignMacrosToCalories(DailyGoals current) async {
    if (_aligningMacros) return;
    final pct = ProfileFormatters.macroPercents(current);
    final allocated = ProfileFormatters.allocateMacrosForCalories(
      calories: current.calories,
      carbsPct: pct.carbsPct,
      proteinPct: pct.proteinPct,
      fatPct: pct.fatPct,
    );
    final next = current.copyWith(
      carbs: allocated.carbs,
      protein: allocated.protein,
      fat: allocated.fat,
    );
    setState(() => _aligningMacros = true);
    try {
      await ref.read(bodyTraceControllerProvider.notifier).saveGoals(next);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      showProfileFloatingFeedback(
        context,
        '已按 ${ProfileFormatters.formatCommaInt(next.calories)} kcal 对齐三大营养素',
      );
    } catch (error) {
      if (!mounted) return;
      showProfileFloatingFeedback(
        context,
        formatUserError(error, fallback: '对齐失败，请稍后重试。'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _aligningMacros = false);
    }
  }

  /// 打开身体基础资料编辑弹层。
  Future<void> _openProfileEditor(UserProfile current) async {
    final saved = await showBodyProfileEditorSheet(context, current: current);
    if (saved != true || !mounted) return;
    showProfileFloatingFeedback(context, '身体基础资料已更新');
  }

  /// 推入「档案与设置」二级页面。
  void _openSettings() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileSettingsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    assert(() {
      ProfileScreen.debugBuildCount++;
      return true;
    }());

    final tokens = context.tokens;
    // 严格通过 `.select` 只订阅个人档案页所需的标量与稳定对象引用。
    final _ProfileScreenSlice slice = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          user: s.user,
          goals: s.goals,
          profile: s.profile,
          isDemo: s.isDemo,
          foodsLoaded: s.foodsLoaded,
          foodsCount: s.foods.length,
          deepSeekKeyConfigured: s.deepSeekKeyConfigured,
          weight: _weightSelector.select(s),
        ),
      ),
    );

    final user = slice.user;
    final goals = slice.goals;
    final profile = slice.profile;
    final weight = slice.weight;
    final currentWeightKg = weight.latestWeightNumeric ?? profile.weightKg;
    final displayWeightText = weight.latestWeightValue != null
        ? '${weight.latestWeightValue} kg'
        : profile.weightKg != null
        ? '${profile.weightKg!.toStringAsFixed(2)} kg'
        : null;
    final topFadeColor = tokens
        .ambientGradient(AmbientWash.lavender)
        .colors
        .first;

    return Stack(
      children: [
        RefreshIndicator(
          color: tokens.charcoal,
          onRefresh: () =>
              ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              BodyTraceTokens.pagePaddingH,
              12,
              BodyTraceTokens.pagePaddingH,
              118,
            ),
            children: [
              // 顶部标题行：左侧「我的」大标题 + 右侧轻磨砂「设置」胶囊按钮。
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        '我的',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  ProfileSettingsCapsuleButton(onTap: _openSettings),
                ],
              ),
              const SizedBox(height: 14),

              // 1. 暖金手账通行证身份卡 + Pro 会员书签条。
              PassportIdentityCard(
                user: user,
                profile: profile,
                currentWeightKg: currentWeightKg,
                isDemo: slice.isDemo,
                proTier: widget.proTier,
                onEditProfile: () => _openProfileEditor(profile),
                onTapPro: () => showProPreviewSheet(context),
              ),
              const SizedBox(height: 14),

              // 2. 每日热量目标与三列 4pt 营养素丝线卡片。
              DailyGoalsCard(
                goals: goals,
                aligning: _aligningMacros,
                onTapEdit: () => _openGoalsEditor(goals),
                onAlignMacros: () => _alignMacrosToCalories(goals),
              ),
              const SizedBox(height: 14),

              // 3. 三格写实贴纸工具架（食物库 / 力量训练 / AI 估算）。
              ProfileToolsShelfRow(
                foodsLoaded: slice.foodsLoaded,
                foodsCount: slice.foodsCount,
                deepSeekConfigured: slice.deepSeekKeyConfigured,
                onOpenFoods: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const FoodLibraryScreen(),
                  ),
                ),
                onOpenWorkouts: () => openWorkouts(context),
                onOpenDeepSeek: () => showDeepSeekConfig(context),
              ),
              const SizedBox(height: 14),

              // 4. 体重秤贴纸进度横卡 -> 直达「身体变化」Tab。
              WeightJourneyCard(
                displayWeightText: displayWeightText,
                currentWeightKg: currentWeightKg,
                targetWeightKg: profile.targetWeightKg,
                earliestWeightKg: weight.earliestWeightKg,
                weightEntryCount: weight.weightEntryCount,
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (widget.onOpenBody != null) {
                    widget.onOpenBody!();
                  } else {
                    _openProfileEditor(profile);
                  }
                },
              ),
              const SizedBox(height: 14),

              // 5. 饭搭子与桌面共享小组件常驻入口（独占窄切片订阅，零引发档案页重建）。
              const ProfileBuddyEntryCard(),
            ],
          ),
        ),

        // 顶部 12pt 薰衣草粉彩渐变溶解遮罩。
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 12,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [topFadeColor, topFadeColor.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
