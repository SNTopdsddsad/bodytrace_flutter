import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 引导页第 1 页视觉舞台：五张错落斜拼的 BodyTrace 写实贴纸收藏卡。
///
/// 致敬经典贴纸卡片摊开质感，按上 3 下 2 节奏依次弹性弹出，点击任意卡片可轻抬置顶查看。
class OnboardingCardFanStage extends StatefulWidget {
  const OnboardingCardFanStage({super.key, required this.isActive});

  final bool isActive;

  @override
  State<OnboardingCardFanStage> createState() => _OnboardingCardFanStageState();
}

class _OnboardingCardFanStageState extends State<OnboardingCardFanStage>
    with SingleTickerProviderStateMixin {
  static const List<double> _hapticMilestones = [0.05, 0.14, 0.22, 0.30, 0.38];

  late final AnimationController _controller;
  int? _focusedIndex;
  int _playedHapticCount = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    )..addListener(_onAnimationTick);
    if (widget.isActive) {
      _controller.forward();
    }
  }

  void _onAnimationTick() {
    if (!mounted || !widget.isActive) return;
    while (_playedHapticCount < _hapticMilestones.length &&
        _controller.value >= _hapticMilestones[_playedHapticCount]) {
      _playedHapticCount++;
      HapticFeedback.lightImpact();
    }
  }

  @override
  void didUpdateWidget(covariant OnboardingCardFanStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _focusedIndex = null;
      _playedHapticCount = 0;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onAnimationTick);
    _controller.dispose();
    super.dispose();
  }

  List<_FanCardSpec> _buildSpecs(BodyTraceTokens tokens) {
    final isDark = tokens.isDark;
    // 统一从 BodyTraceTokens 调和低饱和马卡龙/炭纸色卡，杜绝硬编码散落色值。
    final honeyTint = Color.lerp(
      tokens.card,
      tokens.honey,
      isDark ? 0.28 : 0.42,
    )!;
    final stoneTint = Color.lerp(
      tokens.pillMuted,
      tokens.inkSecondary,
      isDark ? 0.22 : 0.30,
    )!;
    final peachTint = Color.lerp(
      tokens.card,
      tokens.peach,
      isDark ? 0.28 : 0.34,
    )!;
    final sageTint = Color.lerp(
      tokens.card,
      tokens.sage,
      isDark ? 0.26 : 0.30,
    )!;
    final lavenderTint = Color.lerp(
      tokens.card,
      tokens.lavender,
      isDark ? 0.28 : 0.32,
    )!;

    // 顺序决定默认叠放层级（后者在上）：下排先入栈、上排叠在上层，保证 5 张卡的中文标签均完整露出不被遮挡。
    return [
      _FanCardSpec(
        id: 4,
        asset: StickerAssets.scale,
        label: '身体',
        color: lavenderTint,
        offset: const Offset(52, 72),
        tilt: 0.06,
        intervalStart: 0.32,
      ),
      _FanCardSpec(
        id: 3,
        asset: StickerAssets.supplements,
        label: '补剂',
        color: sageTint,
        offset: const Offset(-44, 76),
        tilt: -0.09,
        intervalStart: 0.24,
      ),
      _FanCardSpec(
        id: 2,
        asset: StickerAssets.salmon,
        label: '晚餐',
        color: peachTint,
        offset: const Offset(80, -40),
        tilt: 0.11,
        intervalStart: 0.16,
      ),
      _FanCardSpec(
        id: 1,
        asset: StickerAssets.salad,
        label: '午餐',
        color: stoneTint,
        offset: const Offset(2, -48),
        tilt: 0.02,
        intervalStart: 0.08,
      ),
      _FanCardSpec(
        id: 0,
        asset: StickerAssets.bun,
        label: '早餐',
        color: honeyTint,
        offset: const Offset(-78, -36),
        tilt: -0.11,
        intervalStart: 0.0,
      ),
    ];
  }

  void _toggleFocus(int id) {
    HapticFeedback.selectionClick();
    setState(() {
      _focusedIndex = _focusedIndex == id ? null : id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final specs = _buildSpecs(tokens);
    // 将用户点选的卡片置顶显示，带来桌面翻卡的真实互动感。
    final ordered = [
      for (final item in specs)
        if (item.id != _focusedIndex) item,
      for (final item in specs)
        if (item.id == _focusedIndex) item,
    ];

    return SizedBox(
      width: 310,
      height: 292,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 8,
            right: 16,
            child: _SparkleDot(
              size: 13,
              color: tokens.sage.withValues(alpha: 0.45),
            ),
          ),
          Positioned(
            bottom: 20,
            left: 14,
            child: _SparkleDot(
              size: 10,
              color: tokens.honey.withValues(alpha: 0.60),
            ),
          ),
          Positioned(
            top: 130,
            right: 4,
            child: _SparkleDot(
              size: 8,
              color: tokens.peach.withValues(alpha: 0.45),
            ),
          ),
          for (final spec in ordered)
            _AnimatedFanCard(
              key: ValueKey('onboarding-fan-card-${spec.id}'),
              spec: spec,
              controller: _controller,
              focused: _focusedIndex == spec.id,
              onTap: () => _toggleFocus(spec.id),
            ),
        ],
      ),
    );
  }
}

class _FanCardSpec {
  const _FanCardSpec({
    required this.id,
    required this.asset,
    required this.label,
    required this.color,
    required this.offset,
    required this.tilt,
    required this.intervalStart,
  });

  final int id;
  final String asset;
  final String label;
  final Color color;
  final Offset offset;
  final double tilt;
  final double intervalStart;
}

class _AnimatedFanCard extends StatelessWidget {
  const _AnimatedFanCard({
    super.key,
    required this.spec,
    required this.controller,
    required this.focused,
    required this.onTap,
  });

  final _FanCardSpec spec;
  final AnimationController controller;
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final end = (spec.intervalStart + 0.56).clamp(0.0, 1.0);
    final curve = CurvedAnimation(
      parent: controller,
      curve: Interval(spec.intervalStart, end, curve: Curves.easeOutBack),
    );
    final fade = CurvedAnimation(
      parent: controller,
      curve: Interval(spec.intervalStart, (spec.intervalStart + 0.3).clamp(0.0, 1.0), curve: Curves.easeOut),
    );

    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final t = curve.value;
        final dx = spec.offset.dx * (0.45 + 0.55 * t);
        final dy = spec.offset.dy + (1 - t) * 28;
        final scale = 0.72 + 0.28 * t;
        final angle = spec.tilt * (0.5 + 0.5 * t);

        return Transform.translate(
          offset: Offset(dx, dy),
          child: Opacity(
            opacity: fade.value.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: scale,
              child: Transform.rotate(
                angle: angle,
                child: child,
              ),
            ),
          ),
        );
      },
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          scale: focused ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          child: AnimatedRotation(
            turns: focused ? -spec.tilt / (2 * 3.1415926) * 0.6 : 0.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: Container(
              width: 112,
              height: 136,
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
              decoration: BoxDecoration(
                color: spec.color,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: tokens.scrim.withValues(
                      alpha: tokens.isDark ? 0.34 : (focused ? 0.14 : 0.08),
                    ),
                    blurRadius: focused ? 22 : 16,
                    spreadRadius: -6,
                    offset: Offset(0, focused ? 12 : 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Center(
                      child: Image.asset(
                        spec.asset,
                        width: 78,
                        height: 78,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    spec.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SparkleDot extends StatelessWidget {
  const _SparkleDot({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _FourPointPainter(color),
    );
  }
}

class _FourPointPainter extends CustomPainter {
  const _FourPointPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = cx;
    final inner = r * 0.24;
    final path = Path()
      ..moveTo(cx, cy - r)
      ..quadraticBezierTo(cx + inner * 0.4, cy - inner * 0.4, cx + r, cy)
      ..quadraticBezierTo(cx + inner * 0.4, cy + inner * 0.4, cx, cy + r)
      ..quadraticBezierTo(cx - inner * 0.4, cy + inner * 0.4, cx - r, cy)
      ..quadraticBezierTo(cx - inner * 0.4, cy - inner * 0.4, cx, cy - r)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_FourPointPainter oldDelegate) => oldDelegate.color != color;
}
