import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 引导页第 4 页视觉舞台：贴纸雨爆发定格簇 + 招牌微笑生煎包主角。
///
/// 致敬最后一页高密度贴纸爆发成团的惊喜感：12 枚全品类生活贴纸由外向内盖章弹入，
/// 中心前景定格大号微笑生煎包与四角星芒，点按生煎包可触发轻柔弹性回弹。
class OnboardingStickerBurstStage extends StatefulWidget {
  const OnboardingStickerBurstStage({super.key, required this.isActive});

  final bool isActive;

  @override
  State<OnboardingStickerBurstStage> createState() =>
      _OnboardingStickerBurstStageState();
}

class _OnboardingStickerBurstStageState
    extends State<OnboardingStickerBurstStage>
    with SingleTickerProviderStateMixin {
  static const List<double> _hapticMilestones = [0.08, 0.24, 0.40, 0.54, 0.62];

  late final AnimationController _controller;
  bool _heroPopped = false;
  int _playedHapticCount = 0;

  // 外围与中层 12 枚贴纸相对圆心的预设坐标，保证视觉饱满而有序。
  static const List<_BurstItem> _ringItems = [
    _BurstItem(
      asset: StickerAssets.salad,
      offset: Offset(-86, -68),
      size: 62,
      tilt: -0.16,
      start: 0.00,
    ),
    _BurstItem(
      asset: StickerAssets.salmon,
      offset: Offset(86, -62),
      size: 62,
      tilt: 0.14,
      start: 0.05,
    ),
    _BurstItem(
      asset: StickerAssets.mealBreakfast,
      offset: Offset(-18, -94),
      size: 56,
      tilt: -0.06,
      start: 0.10,
    ),
    _BurstItem(
      asset: StickerAssets.supplements,
      offset: Offset(44, -92),
      size: 54,
      tilt: 0.12,
      start: 0.15,
    ),
    _BurstItem(
      asset: StickerAssets.workout,
      offset: Offset(-104, 2),
      size: 58,
      tilt: -0.22,
      start: 0.20,
    ),
    _BurstItem(
      asset: StickerAssets.scale,
      offset: Offset(104, 4),
      size: 56,
      tilt: 0.14,
      start: 0.24,
    ),
    _BurstItem(
      asset: StickerAssets.mealDinner,
      offset: Offset(-88, 68),
      size: 58,
      tilt: -0.12,
      start: 0.29,
    ),
    _BurstItem(
      asset: StickerAssets.profile,
      offset: Offset(86, 68),
      size: 60,
      tilt: 0.16,
      start: 0.34,
    ),
    _BurstItem(
      asset: StickerAssets.bodyFat,
      offset: Offset(-36, 86),
      size: 52,
      tilt: -0.10,
      start: 0.39,
    ),
    _BurstItem(
      asset: StickerAssets.bloodPressure,
      offset: Offset(38, 86),
      size: 52,
      tilt: 0.10,
      start: 0.44,
    ),
    _BurstItem(
      asset: StickerAssets.mealLunch,
      offset: Offset(-54, -28),
      size: 64,
      tilt: -0.08,
      start: 0.49,
    ),
    _BurstItem(
      asset: StickerAssets.mealSnack,
      offset: Offset(54, -26),
      size: 64,
      tilt: 0.08,
      start: 0.54,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1120),
    )..addListener(_onBurstTick);
    if (widget.isActive) {
      _controller.forward();
    }
  }

  void _onBurstTick() {
    if (!mounted || !widget.isActive) return;
    while (_playedHapticCount < _hapticMilestones.length &&
        _controller.value >= _hapticMilestones[_playedHapticCount]) {
      final isHero = _playedHapticCount == _hapticMilestones.length - 1;
      _playedHapticCount++;
      if (isHero) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.selectionClick();
      }
    }
  }

  @override
  void didUpdateWidget(covariant OnboardingStickerBurstStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _heroPopped = false;
      _playedHapticCount = 0;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onBurstTick);
    _controller.dispose();
    super.dispose();
  }

  void _pulseHero() {
    HapticFeedback.lightImpact();
    setState(() => _heroPopped = !_heroPopped);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final centerAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.56, 1.0, curve: Curves.easeOutBack),
    );
    final badgeAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.72, 1.0, curve: Curves.easeOut),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 300,
          height: 256,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < _ringItems.length; i++)
                _AnimatedBurstSticker(
                  key: ValueKey('burst-sticker-$i'),
                  item: _ringItems[i],
                  controller: _controller,
                ),
              ScaleTransition(
                scale: centerAnim,
                child: GestureDetector(
                  onTap: _pulseHero,
                  child: AnimatedScale(
                    scale: _heroPopped ? 1.08 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: StickerHero(
                      assetPath: StickerAssets.bun,
                      size: 112,
                      sparkleColor: tokens.lavender.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FadeTransition(
          opacity: badgeAnim,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.card.withValues(alpha: tokens.isDark ? 0.85 : 0.88),
              borderRadius: BorderRadius.circular(999),
              boxShadow: tokens.pillShadow,
            ),
            child: Text(
              '✦ 一拍即贴 · AI 估算 · 饭搭子陪伴',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tokens.inkSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BurstItem {
  const _BurstItem({
    required this.asset,
    required this.offset,
    required this.size,
    required this.tilt,
    required this.start,
  });

  final String asset;
  final Offset offset;
  final double size;
  final double tilt;
  final double start;
}

class _AnimatedBurstSticker extends StatelessWidget {
  const _AnimatedBurstSticker({
    super.key,
    required this.item,
    required this.controller,
  });

  final _BurstItem item;
  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    final end = (item.start + 0.36).clamp(0.0, 1.0);
    final pop = CurvedAnimation(
      parent: controller,
      curve: Interval(item.start, end, curve: Curves.easeOutBack),
    );
    final fade = CurvedAnimation(
      parent: controller,
      curve: Interval(
        item.start,
        (item.start + 0.18).clamp(0.0, 1.0),
        curve: Curves.easeOut,
      ),
    );

    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final t = pop.value;
        return Transform.translate(
          offset: Offset(item.offset.dx * t, item.offset.dy * t),
          child: Opacity(
            opacity: fade.value.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.4 + 0.6 * t,
              child: Transform.rotate(angle: item.tilt, child: child),
            ),
          ),
        );
      },
      child: Image.asset(
        item.asset,
        width: item.size,
        height: item.size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
