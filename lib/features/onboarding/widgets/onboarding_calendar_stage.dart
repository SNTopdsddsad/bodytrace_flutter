import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 引导页第 2 页视觉舞台：交互式贴纸月历 + 「单图模式」开关 + 轻弹提示气泡。
///
/// 致敬真实贴纸月历卡片交互：用户可在引导页内直接切换单图/拼贴展示模式，
/// 直观感受一个月的饮食、补剂与运动记录如何凝成贴纸日程。
class OnboardingCalendarStage extends StatefulWidget {
  const OnboardingCalendarStage({super.key, required this.isActive});

  final bool isActive;

  @override
  State<OnboardingCalendarStage> createState() =>
      _OnboardingCalendarStageState();
}

class _OnboardingCalendarStageState extends State<OnboardingCalendarStage>
    with TickerProviderStateMixin {
  static const List<double> _hapticMilestones = [0.12, 0.34, 0.56, 0.78];

  late final AnimationController _gridController;
  late final AnimationController _hintController;
  int _playedHapticCount = 0;

  bool _singleImageMode = false;
  bool _hasInteracted = false;

  static const _weekdays = ['日', '一', '二', '三', '四', '五', '六'];

  // 35 格（5 行 × 7 列）：前 2 格留空，中间 31 天，末尾 2 格留空。
  static final List<_CalCellSpec?> _cells = [
    null,
    null,
    const _CalCellSpec(day: 1, stickers: [StickerAssets.bun]),
    const _CalCellSpec(
      day: 2,
      stickers: [StickerAssets.salad, StickerAssets.supplements],
    ),
    const _CalCellSpec(day: 3, stickers: [StickerAssets.salmon]),
    const _CalCellSpec(day: 4, stickers: [StickerAssets.mealBreakfast]),
    const _CalCellSpec(
      day: 5,
      stickers: [StickerAssets.workout, StickerAssets.salad],
    ),
    const _CalCellSpec(day: 6, stickers: []),
    const _CalCellSpec(day: 7, stickers: [StickerAssets.mealLunch]),
    const _CalCellSpec(
      day: 8,
      stickers: [StickerAssets.bun, StickerAssets.scale],
    ),
    const _CalCellSpec(day: 9, stickers: [StickerAssets.supplements]),
    const _CalCellSpec(day: 10, stickers: [StickerAssets.salad], isHighlight: true),
    const _CalCellSpec(day: 11, stickers: [StickerAssets.salmon]),
    const _CalCellSpec(
      day: 12,
      stickers: [StickerAssets.mealSnack, StickerAssets.bun],
    ),
    const _CalCellSpec(day: 13, stickers: [StickerAssets.workout]),
    const _CalCellSpec(day: 14, stickers: []),
    const _CalCellSpec(day: 15, stickers: [StickerAssets.mealDinner]),
    const _CalCellSpec(day: 16, stickers: [StickerAssets.bun]),
    const _CalCellSpec(day: 17, stickers: [StickerAssets.salad]),
    const _CalCellSpec(
      day: 18,
      stickers: [StickerAssets.supplements, StickerAssets.salmon],
    ),
    const _CalCellSpec(day: 19, stickers: [StickerAssets.scale]),
    const _CalCellSpec(day: 20, stickers: [StickerAssets.bun]),
    const _CalCellSpec(day: 21, stickers: [StickerAssets.mealBreakfast]),
    const _CalCellSpec(day: 22, stickers: [StickerAssets.salad]),
    const _CalCellSpec(day: 23, stickers: []),
    const _CalCellSpec(day: 24, stickers: [StickerAssets.salmon]),
    const _CalCellSpec(day: 25, stickers: [StickerAssets.workout]),
    const _CalCellSpec(
      day: 26,
      stickers: [StickerAssets.bun, StickerAssets.salad],
    ),
    const _CalCellSpec(day: 27, stickers: [StickerAssets.supplements]),
    const _CalCellSpec(day: 28, stickers: []),
    const _CalCellSpec(day: 29, stickers: [StickerAssets.mealSnack]),
    const _CalCellSpec(day: 30, stickers: [StickerAssets.bun]),
    const _CalCellSpec(day: 31, stickers: [StickerAssets.salad]),
    null,
    null,
  ];

  @override
  void initState() {
    super.initState();
    _gridController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 960),
    )..addListener(_onGridTick);
    // 有界提示气泡弹跳（仅轻弹两次后静止，避免无限动画阻塞测试）。
    _hintController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );
    if (widget.isActive) {
      _playEnter();
    }
  }

  void _onGridTick() {
    if (!mounted || !widget.isActive) return;
    while (_playedHapticCount < _hapticMilestones.length &&
        _gridController.value >= _hapticMilestones[_playedHapticCount]) {
      _playedHapticCount++;
      HapticFeedback.selectionClick();
    }
  }

  void _playEnter() {
    _playedHapticCount = 0;
    _gridController.forward(from: 0);
    if (!_hasInteracted) {
      _hintController.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant OnboardingCalendarStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _playEnter();
    }
  }

  @override
  void dispose() {
    _gridController.removeListener(_onGridTick);
    _gridController.dispose();
    _hintController.dispose();
    super.dispose();
  }

  void _toggleMode(bool next) {
    HapticFeedback.lightImpact();
    setState(() {
      _singleImageMode = next;
      _hasInteracted = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return SizedBox(
      width: 316,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AiryCard(
            radius: 24,
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    for (final day in _weekdays)
                      Expanded(
                        child: Center(
                          child: Text(
                            day,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _cells.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 5,
                    crossAxisSpacing: 5,
                    childAspectRatio: 0.94,
                  ),
                  itemBuilder: (context, index) {
                    final spec = _cells[index];
                    if (spec == null) return const SizedBox.shrink();
                    final wave = ((index / _cells.length) * 0.56).clamp(
                      0.0,
                      0.56,
                    );
                    final pop = CurvedAnimation(
                      parent: _gridController,
                      curve: Interval(
                        wave,
                        (wave + 0.42).clamp(0.0, 1.0),
                        curve: Curves.easeOutBack,
                      ),
                    );
                    return _CalendarTile(
                      spec: spec,
                      singleImageMode: _singleImageMode,
                      animation: pop,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Stack(
            clipBehavior: Clip.none,
            children: [
              AiryCard(
                radius: 20,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '单图模式',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '点击切换月历贴纸展示方式',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      key: const Key('onboarding-calendar-mode-switch'),
                      value: _singleImageMode,
                      activeTrackColor: tokens.charcoal,
                      activeThumbColor: tokens.inkOnDark,
                      onChanged: _toggleMode,
                    ),
                  ],
                ),
              ),
              Positioned(
                top: -26,
                right: 10,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _hasInteracted ? 0 : 1,
                    duration: const Duration(milliseconds: 220),
                    child: AnimatedScale(
                      scale: _hasInteracted ? 0.86 : 1,
                      duration: const Duration(milliseconds: 220),
                      child: AnimatedBuilder(
                        animation: _hintController,
                        builder: (context, child) {
                          final v = _hintController.value;
                          // 在入场区间内轻弹两次后稳稳停住。
                          final bounce = v < 0.25
                              ? 0.0
                              : (1 - ((v - 0.25) / 0.75)) *
                                  (v * 12.56 % 3.14 - 1.57).abs() *
                                  2.2;
                          return Transform.translate(
                            offset: Offset(0, -bounce),
                            child: child,
                          );
                        },
                        child: _TryHereBubble(
                          bgColor: tokens.charcoal,
                          textColor: tokens.inkOnDark,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CalCellSpec {
  const _CalCellSpec({
    required this.day,
    required this.stickers,
    this.isHighlight = false,
  });

  final int day;
  final List<String> stickers;
  final bool isHighlight;
}

class _CalendarTile extends StatelessWidget {
  const _CalendarTile({
    required this.spec,
    required this.singleImageMode,
    required this.animation,
  });

  final _CalCellSpec spec;
  final bool singleImageMode;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bg = spec.isHighlight
        ? Color.lerp(tokens.pill, tokens.honey, tokens.isDark ? 0.26 : 0.34)!
        : (spec.stickers.isEmpty
            ? tokens.pill.withValues(alpha: 0.78)
            : tokens.pill.withValues(alpha: 0.56));

    if (spec.stickers.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: Text(
            '${spec.day}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: tokens.inkSecondary,
            ),
          ),
        ),
      );
    }

    final count = spec.stickers.length;
    final showBadge = singleImageMode && count > 1;
    final showPair = !singleImageMode && count > 1;

    return ScaleTransition(
      scale: animation,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.all(2.5),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: showPair
                  ? Row(
                      key: ValueKey('pair-${spec.day}'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Image.asset(
                            spec.stickers[0],
                            fit: BoxFit.contain,
                          ),
                        ),
                        Expanded(
                          child: Image.asset(
                            spec.stickers[1],
                            fit: BoxFit.contain,
                          ),
                        ),
                      ],
                    )
                  : Center(
                      key: ValueKey('single-${spec.day}-$singleImageMode'),
                      child: Image.asset(
                        spec.stickers.first,
                        fit: BoxFit.contain,
                      ),
                    ),
            ),
          ),
          if (showBadge)
            Positioned(
              top: -3,
              right: -3,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: tokens.charcoal,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkOnDark,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TryHereBubble extends StatelessWidget {
  const _TryHereBubble({required this.bgColor, required this.textColor});

  final Color bgColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '点这里试试',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ),
        CustomPaint(
          size: const Size(10, 5),
          painter: _BubblePointerPainter(bgColor),
        ),
      ],
    );
  }
}

class _BubblePointerPainter extends CustomPainter {
  const _BubblePointerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BubblePointerPainter oldDelegate) =>
      oldDelegate.color != color;
}
