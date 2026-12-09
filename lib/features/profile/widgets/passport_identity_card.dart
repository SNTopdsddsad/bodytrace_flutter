import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/models/profile_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';
import '../profile_editor_sheets.dart';

/// BodyTrace Pro 会员展示档位（为 Phase 3C RevenueCat + IAP 预留）。
enum ProfileProTier { preview, free, active }

/// 个人档案页右上角轻磨砂「设置」胶囊按钮。
class ProfileSettingsCapsuleButton extends StatelessWidget {
  const ProfileSettingsCapsuleButton({super.key, required this.onTap});

  /// 点击跳转设置页回调。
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

/// 暖金手账通行证身份卡片：包含亚麻手账贴纸、用户昵称与同步状态点、三列无框身体概览及可选 Pro 书签条。
class PassportIdentityCard extends StatelessWidget {
  const PassportIdentityCard({
    super.key,
    required this.user,
    required this.profile,
    required this.currentWeightKg,
    required this.isDemo,
    required this.proTier,
    required this.onEditProfile,
    required this.onTapPro,
  });

  /// 当前登录用户信息（未登录或演示模式可能为空）。
  final AuthUser? user;

  /// 用户基础身体档案（性别、身高、目标体重）。
  final UserProfile profile;

  /// 当前最新体重（kg，优先取身体变化最新记录）。
  final double? currentWeightKg;

  /// 是否处于本地演示模式。
  final bool isDemo;

  /// 会员书签展示状态。
  final ProfileProTier proTier;

  /// 点击编辑身体档案回调。
  final VoidCallback onEditProfile;

  /// 点击底部暖金 Pro 书签条回调。
  final VoidCallback onTapPro;

  /// 根据当前身高与最新体重实时计算 BMI（任一缺失时返回 `null`）。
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
          // 上半部通行证身份头与三列空气感无框身体指标。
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

                  // 严格对齐的三列无框身体基础指标（身高·性别 / BMI / 目标体重）。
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

          // 下半部暖羊皮纸金 Pro 书签横条（严格受 AppConfig.enableProPreview 审核开关保护）。
          if (AppConfig.enableProPreview || proTier != ProfileProTier.preview)
            ProBookmarkStrip(tier: proTier, onTap: onTapPro),
        ],
      ),
    );
  }
}

/// 通行证底部的暖金 BodyTrace Pro 会员书签入口横条。
class ProBookmarkStrip extends StatelessWidget {
  const ProBookmarkStrip({
    super.key,
    required this.tier,
    required this.onTap,
  });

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
