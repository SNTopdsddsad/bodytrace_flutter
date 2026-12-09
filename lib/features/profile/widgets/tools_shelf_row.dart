import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 个人档案页三格写实贴纸工具架（我的食物库 / 力量训练手账 / DeepSeek AI 本机估算配置）。
class ProfileToolsShelfRow extends StatelessWidget {
  const ProfileToolsShelfRow({
    super.key,
    required this.foodsLoaded,
    required this.foodsCount,
    required this.deepSeekConfigured,
    required this.onOpenFoods,
    required this.onOpenWorkouts,
    required this.onOpenDeepSeek,
  });

  /// 食物库列表是否已加载。
  final bool foodsLoaded;

  /// 已加载的食物库总条数（仅订阅整型 `length`，避免食物列表引用或写入状态变化触发无效重建）。
  final int foodsCount;

  /// 本机安全存储是否已配置 DeepSeek API Key。
  final bool deepSeekConfigured;

  /// 打开个人食物库页面回调。
  final VoidCallback onOpenFoods;

  /// 打开力量训练手账页面回调。
  final VoidCallback onOpenWorkouts;

  /// 打开本机 DeepSeek AI Key 配置弹层回调。
  final VoidCallback onOpenDeepSeek;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final foodSub = foodsLoaded ? '$foodsCount 种' : '常用收藏';

    return Row(
      children: [
        Expanded(
          child: ProfileToolTileCard(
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
          child: ProfileToolTileCard(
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
          child: ProfileToolTileCard(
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

/// 工具架单格迷你悬浮圆角卡片。
class ProfileToolTileCard extends StatelessWidget {
  const ProfileToolTileCard({
    super.key,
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
