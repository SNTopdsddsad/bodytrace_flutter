import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 引导页第 3 页视觉舞台：重力掉落并自然堆叠的 BodyTrace 贴纸盒。
///
/// 致敬「有趣的统计」物理掉落盒子效果：激活后 12 枚涵盖三餐、补剂、训练与身体监测的
/// 写实贴纸依次从上方落下、弹跳碰撞并稳稳堆叠在盒底；支持点击盒子补充掉落或轻晃重排。
class OnboardingGravityBoxStage extends StatefulWidget {
  const OnboardingGravityBoxStage({super.key, required this.isActive});

  final bool isActive;

  @override
  State<OnboardingGravityBoxStage> createState() =>
      _OnboardingGravityBoxStageState();
}

class _OnboardingGravityBoxStageState extends State<OnboardingGravityBoxStage>
    with SingleTickerProviderStateMixin {
  static const double _boxHeight = 228;
  static const double _defaultBoxWidth = 316;
  static const double _gravity = 1280;
  static const double _restitution = 0.28;
  static const double _maxSimSeconds = 3.2;
  static const int _initialTargetCount = 12;
  static const int _maxBodies = 16;

  static const List<String> _stickerPool = [
    StickerAssets.bun,
    StickerAssets.salad,
    StickerAssets.salmon,
    StickerAssets.supplements,
    StickerAssets.workout,
    StickerAssets.scale,
    StickerAssets.mealBreakfast,
    StickerAssets.bodyFat,
    StickerAssets.mealLunch,
    StickerAssets.bloodPressure,
    StickerAssets.mealDinner,
    StickerAssets.mealSnack,
  ];

  late final Ticker _ticker;
  final List<_StickerBody> _bodies = [];
  Duration _lastTick = Duration.zero;
  double _simElapsed = 0;
  double _activeRunElapsed = 0;
  int _spawnedCount = 0;
  int _calmFrames = 0;
  double _boxWidth = _defaultBoxWidth;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (widget.isActive) {
      _startSimulation();
    }
  }

  @override
  void didUpdateWidget(covariant OnboardingGravityBoxStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _startSimulation();
    } else if (!widget.isActive && oldWidget.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _startSimulation() {
    _ticker.stop();
    _bodies.clear();
    _lastTick = Duration.zero;
    _simElapsed = 0;
    _activeRunElapsed = 0;
    _spawnedCount = 0;
    _calmFrames = 0;
    _spawnSticker(initialOffset: 0);
    _ticker.start();
  }

  void _spawnSticker({required int initialOffset, double? preferredX}) {
    final index = _bodies.length;
    final asset = _stickerPool[index % _stickerPool.length];
    final radius = (index % 3 == 0) ? 26.0 : 24.0;
    // 沿盒宽按伪随机均衡撒落，保证堆叠轮廓饱满自然。
    final lane = ((index * 0.37 + 0.14) % 0.76) + 0.12;
    final x = (preferredX ?? _boxWidth * lane)
        .clamp(
          radius + 10,
          math.max(radius + 12, _boxWidth - radius - 10),
        )
        .toDouble();
    final vx = ((index.isEven ? 1 : -1) * (18.0 + (index % 4) * 11.0));
    _bodies.add(
      _StickerBody(
        id: index,
        asset: asset,
        radius: radius,
        x: x,
        y: -radius - 10 - initialOffset * 6.0,
        vx: vx,
        vy: 60,
        angle: (index.isEven ? -0.14 : 0.14) * ((index % 3) + 1) * 0.5,
        angularVel: (index.isEven ? -1.4 : 1.4),
      ),
    );
    _spawnedCount++;
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastTick == Duration.zero
        ? 0.016
        : (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    final dt = dtRaw.clamp(0.004, 0.022);

    _simElapsed += dt;
    _activeRunElapsed += dt;

    // 依次定时投放首批 12 枚贴纸。
    while (_spawnedCount < _initialTargetCount &&
        _simElapsed >= _spawnedCount * 0.14) {
      _spawnSticker(initialOffset: 0);
    }

    _stepPhysics(dt);

    // 全部贴纸投放完毕且能量收敛（或到达单轮超时上限）后停机，确保测试帧调度完全稳定。
    final allSpawned = _spawnedCount >= _initialTargetCount;
    final settled = _totalKineticEnergy() < 120.0;
    if (allSpawned && settled) {
      _calmFrames++;
    } else {
      _calmFrames = 0;
    }

    if (allSpawned &&
        (_calmFrames >= 10 || _activeRunElapsed >= _maxSimSeconds)) {
      for (final body in _bodies) {
        body.vx = 0;
        body.vy = 0;
        body.angularVel = 0;
      }
      _ticker.stop();
    }

    if (mounted) {
      setState(() {});
    }
  }

  void _stepPhysics(double dt) {
    const floorPadding = 10.0;
    const wallPadding = 10.0;
    final floorY = _boxHeight - floorPadding;

    for (final b in _bodies) {
      b.vy += _gravity * dt;
      b.x += b.vx * dt;
      b.y += b.vy * dt;
      b.angle = (b.angle + b.angularVel * dt).clamp(-0.55, 0.55);

      // 空气与滚动阻尼
      b.vx *= 0.992;
      b.angularVel *= 0.94;

      // 左右侧壁碰撞
      if (b.x - b.radius < wallPadding) {
        b.x = wallPadding + b.radius;
        b.vx = b.vx.abs() * _restitution;
      } else if (b.x + b.radius > _boxWidth - wallPadding) {
        b.x = _boxWidth - wallPadding - b.radius;
        b.vx = -b.vx.abs() * _restitution;
      }

      // 盒底碰撞
      if (b.y + b.radius > floorY) {
        b.y = floorY - b.radius;
        if (b.vy.abs() > 45) {
          b.vy = -b.vy * _restitution;
        } else {
          b.vy = 0;
        }
        b.vx *= 0.84;
        b.angularVel *= 0.72;
      }
    }

    // 多轮迭代刚体圆-圆推开，避免堆叠穿模。
    for (var pass = 0; pass < 3; pass++) {
      for (var i = 0; i < _bodies.length; i++) {
        for (var j = i + 1; j < _bodies.length; j++) {
          final a = _bodies[i];
          final b = _bodies[j];
          final dx = b.x - a.x;
          final dy = b.y - a.y;
          final minDist = (a.radius + b.radius) * 0.90;
          final distSq = dx * dx + dy * dy;
          if (distSq >= minDist * minDist) continue;

          final dist = math.sqrt(math.max(distSq, 0.0001));
          final nx = dist > 0.001 ? dx / dist : 0.0;
          final ny = dist > 0.001 ? dy / dist : -1.0;
          final overlap = minDist - dist;

          a.x -= nx * overlap * 0.5;
          a.y -= ny * overlap * 0.5;
          b.x += nx * overlap * 0.5;
          b.y += ny * overlap * 0.5;

          // 法向相对速度响应
          final rvx = b.vx - a.vx;
          final rvy = b.vy - a.vy;
          final relNormal = rvx * nx + rvy * ny;
          if (relNormal < 0) {
            final impulse = -(1 + _restitution) * relNormal * 0.5;
            a.vx -= impulse * nx;
            a.vy -= impulse * ny;
            b.vx += impulse * nx;
            b.vy += impulse * ny;
          }
        }
      }
    }

    // 约束盒底避免迭代推开穿透地板
    for (final b in _bodies) {
      if (b.y + b.radius > floorY) {
        b.y = floorY - b.radius;
      }
      if (b.x - b.radius < wallPadding) {
        b.x = wallPadding + b.radius;
      } else if (b.x + b.radius > _boxWidth - wallPadding) {
        b.x = _boxWidth - wallPadding - b.radius;
      }
    }
  }

  double _totalKineticEnergy() {
    var sum = 0.0;
    for (final b in _bodies) {
      sum += b.vx * b.vx + b.vy * b.vy;
    }
    return sum;
  }

  void _handleBoxTap(TapDownDetails details) {
    HapticFeedback.lightImpact();
    _activeRunElapsed = 0;
    _calmFrames = 0;
    _lastTick = Duration.zero;
    if (_bodies.length < _maxBodies) {
      _spawnSticker(initialOffset: 0, preferredX: details.localPosition.dx);
    } else {
      // 已达上限时给贴纸群施加一次轻盈上跃脉冲，模拟晃动盒子重新落定。
      for (var i = 0; i < _bodies.length; i++) {
        _bodies[i].vy -= 220 + (i % 4) * 45;
        _bodies[i].vx += (i.isEven ? -1 : 1) * 55;
      }
    }
    if (!_ticker.isActive) {
      _ticker.start();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return SizedBox(
      width: 316,
      child: AiryCard(
        radius: 26,
        padding: EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _boxWidth = constraints.maxWidth > 0
                ? constraints.maxWidth
                : _defaultBoxWidth;
            return GestureDetector(
              key: const Key('onboarding-gravity-box'),
              behavior: HitTestBehavior.opaque,
              onTapDown: _handleBoxTap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: SizedBox(
                  width: _boxWidth,
                  height: _boxHeight,
                  child: Stack(
                    children: [
                      Positioned(
                        top: 12,
                        right: 14,
                        child: Text(
                          '点一点再落一枚 ✦',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.inkMuted.withValues(alpha: 0.78),
                          ),
                        ),
                      ),
                      for (final b in _bodies)
                        Positioned(
                          key: ValueKey('gravity-sticker-${b.id}'),
                          left: b.x - b.radius,
                          top: b.y - b.radius,
                          width: b.radius * 2,
                          height: b.radius * 2,
                          child: Transform.rotate(
                            angle: b.angle,
                            child: Image.asset(
                              b.asset,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.medium,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StickerBody {
  _StickerBody({
    required this.id,
    required this.asset,
    required this.radius,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.angle,
    required this.angularVel,
  });

  final int id;
  final String asset;
  final double radius;
  double x;
  double y;
  double vx;
  double vy;
  double angle;
  double angularVel;
}
