import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/auth_models.dart';
import '../../core/models/measurement_models.dart';
import '../../core/models/profile_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/sticker_hero.dart';
import '../ai/deepseek_config_sheet.dart';
import '../foods/food_library_screen.dart';
import '../workouts/workouts_screen.dart';
import 'profile_editor_sheets.dart';
import 'profile_settings_screen.dart';

/// Membership presentation state reserved for Phase 3C (RevenueCat + IAP).
enum ProfileProTier { preview, free, active }

/// Screen 07 · 我的档案（暖金手账通行证 · `wash-lavender`）.
///
/// Settings & account management are neatly tucked into [ProfileSettingsScreen]
/// via the top-right gear capsule so the primary surface stays airy, editorial,
/// and natively ready for BodyTrace Pro subscriptions.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({
    super.key,
    this.onOpenBody,
    this.proTier = ProfileProTier.preview,
  });

  final VoidCallback? onOpenBody;
  final ProfileProTier proTier;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _aligningMacros = false;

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

  Future<void> _openProfileEditor(UserProfile current) async {
    final saved = await showBodyProfileEditorSheet(context, current: current);
    if (saved != true || !mounted) return;
    showProfileFloatingFeedback(context, '身体基础资料已更新');
  }

  void _openSettings() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileSettingsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final user = state.user;
    final goals = state.goals;
    final profile = state.profile;
    final latestWeight = state.measurements?.latestWeight;
    final previousWeight = state.measurements?.previousWeight;
    final weightById = <String, MeasurementEntry>{
      for (final e
          in state.measurements?.entriesFor(MeasurementKind.weight) ??
              const <MeasurementEntry>[])
        e.id: e,
    };
    if (latestWeight != null) {
      weightById[latestWeight.id] = latestWeight;
    }
    if (previousWeight != null) {
      weightById[previousWeight.id] = previousWeight;
    }
    double? earliestWeightKg;
    String? earliestWeightDate;
    for (final entry in weightById.values) {
      final val = entry.numericValue;
      if (val == null) continue;
      if (earliestWeightDate == null ||
          entry.date.compareTo(earliestWeightDate) <= 0) {
        earliestWeightDate = entry.date;
        earliestWeightKg = val;
      }
    }
    final knownWeightCount = weightById.values
        .where((e) => e.numericValue != null)
        .length;
    final currentWeightKg = latestWeight?.numericValue ?? profile.weightKg;
    final displayWeightText = latestWeight?.value != null
        ? '${latestWeight!.value} kg'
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
              // Clean single-row header: title + lightweight frosted gear capsule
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
                  _SettingsCapsuleButton(onTap: _openSettings),
                ],
              ),
              const SizedBox(height: 14),

              // 1. Unified Warm Parchment Passport Identity + Pro Bookmark Card
              _PassportIdentityCard(
                user: user,
                profile: profile,
                currentWeightKg: currentWeightKg,
                isDemo: state.isDemo,
                proTier: widget.proTier,
                onEditProfile: () => _openProfileEditor(profile),
                onTapPro: () => showProPreviewSheet(context),
              ),
              const SizedBox(height: 14),

              // 2. Airy Daily Calories & 3-Col Silk Macro Formula Card
              _DailyGoalsCard(
                goals: goals,
                aligning: _aligningMacros,
                onTapEdit: () => _openGoalsEditor(goals),
                onAlignMacros: () => _alignMacrosToCalories(goals),
              ),
              const SizedBox(height: 14),

              // 3. Three-Tile Realistic Tool Shelf (Food Library / Workouts / AI)
              _ToolsShelfRow(
                foodsLoaded: state.foodsLoaded,
                foodsCount: state.foods.length,
                deepSeekConfigured: state.deepSeekKeyConfigured,
                onOpenFoods: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const FoodLibraryScreen(),
                  ),
                ),
                onOpenWorkouts: () => openWorkouts(context),
                onOpenDeepSeek: () => showDeepSeekConfig(context),
              ),
              const SizedBox(height: 14),

              // 4. Scale Sticker Weight Journey Strip -> Body tab
              _WeightJourneyCard(
                displayWeightText: displayWeightText,
                currentWeightKg: currentWeightKg,
                targetWeightKg: profile.targetWeightKg,
                earliestWeightKg: earliestWeightKg,
                weightEntryCount: knownWeightCount,
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (widget.onOpenBody != null) {
                    widget.onOpenBody!();
                  } else {
                    _openProfileEditor(profile);
                  }
                },
              ),
            ],
          ),
        ),

        // Top 12pt soft lavender dissolve preventing harsh card clipping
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

class _SettingsCapsuleButton extends StatelessWidget {
  const _SettingsCapsuleButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(999),
        boxShadow: tokens.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 15,
                  color: tokens.inkSecondary,
                ),
                const SizedBox(width: 5),
                Text(
                  '设置',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PassportIdentityCard extends StatelessWidget {
  const _PassportIdentityCard({
    required this.user,
    required this.profile,
    required this.currentWeightKg,
    required this.isDemo,
    required this.proTier,
    required this.onEditProfile,
    required this.onTapPro,
  });

  final AuthUser? user;
  final UserProfile profile;
  final double? currentWeightKg;
  final bool isDemo;
  final ProfileProTier proTier;
  final VoidCallback onEditProfile;
  final VoidCallback onTapPro;

  double? get _bmi {
    final h = profile.heightCm;
    final w = currentWeightKg;
    if (h == null || w == null || h <= 0) return null;
    final m = h / 100.0;
    return w / (m * m);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bmi = _bmi;
    final bmiSem = ProfileFormatters.bmiSemantics(bmi, tokens);
    final heightGenderText = profile.heightCm == null
        ? profile.genderLabel
        : '${NutritionMath.formatNumber(profile.heightCm!)}cm · ${profile.genderLabel}';
    final targetText = profile.targetWeightKg == null
        ? '未设置'
        : '${profile.targetWeightKg!.toStringAsFixed(1)} kg';

    return AiryCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Upper Passport Identity & Open-Air 3-Col Body Stats
          DecoratedBox(
            decoration: BoxDecoration(gradient: tokens.passportHeaderGradient),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      StickerHero(
                        assetPath: StickerAssets.profile,
                        size: 72,
                        sparkleColor: tokens.lavender.withValues(alpha: 0.62),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    user?.name ?? 'BodyTrace 用户',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.inkPrimary,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Tooltip(
                                  message: isDemo ? '本地演示模式' : '已同步 BodyTrace 云端',
                                  child: Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: isDemo
                                          ? tokens.lavender
                                          : tokens.sage,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user?.displayAccountLabel ?? '未登录',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.inkMuted,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                            const SizedBox(height: 9),
                            Material(
                              color: tokens.pill,
                              borderRadius: BorderRadius.circular(999),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: onEditProfile,
                                borderRadius: BorderRadius.circular(999),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    '编辑身体档案',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: tokens.inkSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 12),

                  // Strictly aligned 3-column open-air body summary
                  Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onEditProfile,
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                        child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '身高 · 性别',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  heightGenderText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  'BMI',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        bmi == null
                                            ? '--'
                                            : bmi.toStringAsFixed(1),
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: tokens.inkPrimary,
                                          fontFeatures: AppTheme.tabularNums,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        bmiSem.label,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: bmiSem.fg,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '目标体重',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  targetText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Lower Warm Parchment-Gold Pro Bookmark Strip
          if (AppConfig.enableProPreview || proTier != ProfileProTier.preview)
            _ProBookmarkStrip(tier: proTier, onTap: onTapPro),
        ],
      ),
    );
  }
}

class _ProBookmarkStrip extends StatelessWidget {
  const _ProBookmarkStrip({required this.tier, required this.onTap});

  final ProfileProTier tier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (title, subtitle) = switch (tier) {
      ProfileProTier.active => (
        'BodyTrace Pro · 会员生效中',
        '已解锁健康同步、桌面小组件与手账皮肤',
      ),
      ProfileProTier.free => (
        '加入 BodyTrace Pro 手账计划',
        '解锁健康自动同步 · 桌面小组件 · 限定皮肤',
      ),
      ProfileProTier.preview => (
        'BodyTrace Pro 手账计划 · 筹备中',
        '健康自动同步 · 桌面小组件 · 限定皮肤',
      ),
    };

    return DecoratedBox(
      decoration: BoxDecoration(gradient: tokens.proBookmarkGradient),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 13, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '✦',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.proGoldAccent,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.proGoldInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2.5),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.proGoldMutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: tokens.charcoal,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: tokens.inkOnDark,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DailyGoalsCard extends StatelessWidget {
  const _DailyGoalsCard({
    required this.goals,
    required this.aligning,
    required this.onTapEdit,
    required this.onAlignMacros,
  });

  final DailyGoals goals;
  final bool aligning;
  final VoidCallback onTapEdit;
  final VoidCallback onAlignMacros;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pct = ProfileFormatters.macroPercents(goals);
    final macroKcal = ProfileFormatters.macroCalories(goals);
    final diff = macroKcal - goals.calories;
    final showMismatch = diff.abs() >= 15;

    return AiryCard(
      padding: const EdgeInsets.all(18),
      onTap: onTapEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '每日热量目标',
                      style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              ProfileFormatters.formatCommaInt(goals.calories),
                              style: TextStyle(
                                fontSize: 30,
                                height: 1.08,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                color: tokens.inkPrimary,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'kcal / 天',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tokens.pill,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '调配方案',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Unified Carbs / Protein / Fat 3-col silk threads (mirrors JournalScreen)
          Row(
            children: [
              Expanded(
                child: _MacroSilkColumn(
                  label: '碳水',
                  percent: pct.carbsPct,
                  grams: goals.carbs,
                  color: tokens.macroCarbs,
                  fillFactor: (pct.carbsPct / 70).clamp(0.12, 1.0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MacroSilkColumn(
                  label: '蛋白质',
                  percent: pct.proteinPct,
                  grams: goals.protein,
                  color: tokens.macroProtein,
                  fillFactor: (pct.proteinPct / 65).clamp(0.12, 1.0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MacroSilkColumn(
                  label: '脂肪',
                  percent: pct.fatPct,
                  grams: goals.fat,
                  color: tokens.macroFat,
                  fillFactor: (pct.fatPct / 65).clamp(0.12, 1.0),
                ),
              ),
            ],
          ),

          if (showMismatch) ...[
            const SizedBox(height: 13),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '营养素折算 ${ProfileFormatters.formatCommaInt(macroKcal)} kcal（${diff > 0 ? '+' : ''}$diff）',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    enabled: !aligning,
                    label: '按热量对齐三大营养素',
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.card,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: tokens.pillShadow,
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        borderRadius: BorderRadius.circular(999),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: aligning ? null : onAlignMacros,
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: Text(
                              aligning ? '对齐中…' : '按热量对齐',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MacroSilkColumn extends StatelessWidget {
  const _MacroSilkColumn({
    required this.label,
    required this.percent,
    required this.grams,
    required this.color,
    required this.fillFactor,
  });

  final String label;
  final int percent;
  final int grams;
  final Color color;
  final double fillFactor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label · $percent%',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: tokens.inkMuted,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${grams}g',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: tokens.inkPrimary,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: 4,
            width: double.infinity,
            color: tokens.hairline,
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              widthFactor: fillFactor,
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToolsShelfRow extends StatelessWidget {
  const _ToolsShelfRow({
    required this.foodsLoaded,
    required this.foodsCount,
    required this.deepSeekConfigured,
    required this.onOpenFoods,
    required this.onOpenWorkouts,
    required this.onOpenDeepSeek,
  });

  final bool foodsLoaded;
  final int foodsCount;
  final bool deepSeekConfigured;
  final VoidCallback onOpenFoods;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenDeepSeek;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final foodSub = foodsLoaded ? '$foodsCount 种' : '常用收藏';

    return Row(
      children: [
        Expanded(
          child: _ToolTileCard(
            visual: const StickerHero(
              assetPath: StickerAssets.salad,
              size: 42,
              showSparkles: false,
            ),
            title: '食物库',
            subtitle: foodSub,
            onTap: onOpenFoods,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ToolTileCard(
            visual: const StickerHero(
              assetPath: StickerAssets.workout,
              size: 42,
              showSparkles: false,
            ),
            title: '力量训练',
            subtitle: '训练手账',
            onTap: onOpenWorkouts,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ToolTileCard(
            visual: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: tokens.blueSoft,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 20,
                color: tokens.blue,
              ),
            ),
            title: 'AI 估算',
            subtitle: deepSeekConfigured ? '● 已就绪' : '本机 Key',
            subtitleColor: deepSeekConfigured ? tokens.sage : tokens.inkMuted,
            onTap: onOpenDeepSeek,
          ),
        ),
      ],
    );
  }
}

class _ToolTileCard extends StatelessWidget {
  const _ToolTileCard({
    required this.visual,
    required this.title,
    required this.subtitle,
    this.subtitleColor,
    required this.onTap,
  });

  final Widget visual;
  final String title;
  final String subtitle;
  final Color? subtitleColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      radius: BodyTraceTokens.miniCardRadius,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          visual,
          const SizedBox(height: 9),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: subtitleColor ?? tokens.inkMuted,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ],
      ),
    );
  }
}

class _WeightJourneyCard extends StatelessWidget {
  const _WeightJourneyCard({
    required this.displayWeightText,
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.earliestWeightKg,
    required this.weightEntryCount,
    required this.onTap,
  });

  final String? displayWeightText;
  final double? currentWeightKg;
  final double? targetWeightKg;
  final double? earliestWeightKg;
  final int weightEntryCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasBoth = currentWeightKg != null && targetWeightKg != null;
    final diff = hasBoth ? currentWeightKg! - targetWeightKg! : null;
    final absDiff = diff?.abs() ?? 0.0;

    double? realProgress;
    if (hasBoth) {
      if (absDiff < 0.1) {
        realProgress = 1.0;
      } else if (weightEntryCount >= 2 && earliestWeightKg != null) {
        final totalSpan = targetWeightKg! - earliestWeightKg!;
        final moved = currentWeightKg! - earliestWeightKg!;
        if (totalSpan.abs() >= 0.1) {
          final ratio = moved / totalSpan;
          if (ratio > 0.0) {
            realProgress = ratio.clamp(0.0, 1.0);
          }
        }
      }
    }

    final statusLabel = !hasBoth
        ? (currentWeightKg == null ? '去记体重' : '设目标体重')
        : absDiff < 0.1
        ? '已达成目标 ✦'
        : '距目标 ${absDiff.toStringAsFixed(1)} kg';
    final sageInk = Color.lerp(tokens.sage, tokens.inkPrimary, 0.24)!;

    return AiryCard(
      radius: BodyTraceTokens.miniCardRadius,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: onTap,
      child: Row(
        children: [
          const StickerHero(
            assetPath: StickerAssets.scale,
            size: 42,
            showSparkles: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (realProgress != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          '当前 ${displayWeightText!}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          statusLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.sage,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 4,
                      width: double.infinity,
                      color: tokens.hairline,
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        widthFactor: realProgress,
                        child: Container(
                          decoration: BoxDecoration(
                            color: tokens.sage,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else if (hasBoth) ...[
                  Text(
                    '体重目标追踪',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.sageSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '当前 ${currentWeightKg!.toStringAsFixed(1)} → 目标 ${targetWeightKg!.toStringAsFixed(1)} · 距目标 ${absDiff.toStringAsFixed(1)} kg',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: sageInk,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                ] else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          displayWeightText != null
                              ? '当前 $displayWeightText'
                              : '暂未记录体重',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: tokens.inkMuted,
          ),
        ],
      ),
    );
  }
}
