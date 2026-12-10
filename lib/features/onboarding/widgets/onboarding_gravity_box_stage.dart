import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../core/native/motion_tilt_service.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 引导页第 3 页视觉舞台：随手机上下左右倾倒晃动的物理贴纸盒。
///
/// 致敬「有趣的统计」物理掉落盒子效果：激活后 12 枚涵盖三餐、补剂、训练与身体监测的
/// 写实贴纸依次从上方落下、弹跳碰撞并稳稳堆叠在盒底；订阅原生加速度/重力传感器，
/// 手机上下左右倾斜或摇晃时贴纸按真实二维重力方向倾倒翻滚，离开本页立即释放传感器。
class OnboardingGravityBoxStage extends StatefulWidget {
  const OnboardingGravityBoxStage({
    super.key,
    required this.isActive,
    this.motionStream,
  });

  final bool isActive;

  /// 可选体感力向量流（用于测试注入合成倾角/晃动事件；默认读取设备原生传感器）。
  final Stream<Offset>? motionStream;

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
  StreamSubscription<Offset>? _motionSub;
  Duration _lastTick = Duration.zero;
  double _simElapsed = 0;
  double _activeRunElapsed = 0;
  int _spawnedCount = 0;
  int _calmFrames = 0;
  double _boxWidth = _defaultBoxWidth;
  double _gx = 0.0;
  double _gy = 1.0;
  double _settledGx = 0.0;
  double _settledGy = 1.0;
  double _hapticClock = 0.0;
  double _lastCollisionHapticAt = -1.0;
  DateTime _lastHapticAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (widget.isActive) {
      _startSimulation();
      _subscribeMotion();
    }
  }

  @override
  void didUpdateWidget(covariant OnboardingGravityBoxStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _startSimulation();
      _subscribeMotion();
    } else if (!widget.isActive && oldWidget.isActive) {
      _settledGx = _gx;
      _settledGy = _gy;
      _ticker.stop();
      _unsubscribeMotion();
    } else if (widget.isActive && widget.motionStream != oldWidget.motionStream) {
      _subscribeMotion();
    }
  }

  @override
  void dispose() {
    _unsubscribeMotion();
    _ticker.dispose();
    super.dispose();
  }

  void _subscribeMotion() {
    _motionSub?.cancel();
    final stream = widget.motionStream ?? MotionTiltService.stream();
    _motionSub = stream.listen(
      _onMotionEvent,
      onError: (Object _) {},
      cancelOnError: false,
    );
  }

  void _unsubscribeMotion() {
    _motionSub?.cancel();
    _motionSub = null;
    _gx = 0.0;
    _gy = 1.0;
    _settledGx = 0.0;
    _settledGy = 1.0;
  }

  void _onMotionEvent(Offset raw) {
    if (!mounted || !widget.isActive) return;
    final fx = raw.dx.clamp(-3.2, 3.2);
    final rawFy = raw.dy.clamp(-3.2, 3.2);
    // 手机平放桌面时重力几乎垂直屏幕，保留柔和向下偏置确保贴纸仍可自然落底。
    final effectiveFy = (fx.abs() < 0.12 && rawFy.abs() < 0.18) ? 0.55 : rawFy;
    final prevGx = _gx;
    final prevGy = _gy;
    final delta = (fx - prevGx).abs() + (effectiveFy - prevGy).abs();

    // 低通平滑重力倾斜，同时保留急剧摇晃的瞬时冲量。
    _gx = prevGx * 0.55 + fx * 0.45;
    _gy = prevGy * 0.55 + effectiveFy * 0.45;

    if (delta > 0.35) {
      final impulseX = (fx - prevGx) * 145;
      final impulseY = (effectiveFy - prevGy) * 145;
      for (var i = 0; i < _bodies.length; i++) {
        final body = _bodies[i];
        body.vx += impulseX + (i.isEven ? 12 : -12);
        body.vy += impulseY;
        body.angularVel += (fx - prevGx) * 2.4;
      }
      final now = DateTime.now();
      if (now.difference(_lastHapticAt) >= const Duration(milliseconds: 160)) {
        _lastHapticAt = now;
        if (delta > 0.65) {
          HapticFeedback.mediumImpact();
        } else {
          HapticFeedback.lightImpact();
        }
      }
    }

    // 仅在相对当前向量或上次静止姿态有明显偏移时唤醒物理步进，避免静止斜持耗电。
    final shiftedFromSettled =
        (fx - _settledGx).abs() + (effectiveFy - _settledGy).abs() > 0.12;
    if (delta > 0.08 || shiftedFromSettled) {
      _activeRunElapsed = 0;
      _calmFrames = 0;
      if (!_ticker.isActive) {
        _lastTick = Duration.zero;
        _ticker.start();
      }
    }
  }

  void _startSimulation() {
    _ticker.stop();
    _bodies.clear();
    _lastTick = Duration.zero;
    _simElapsed = 0;
    _activeRunElapsed = 0;
    _spawnedCount = 0;
    _calmFrames = 0;
    _gx = 0.0;
    _gy = 1.0;
    _settledGx = 0.0;
    _settledGy = 1.0;
    _hapticClock = 0.0;
    _lastCollisionHapticAt = -1.0;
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
    _hapticClock += dt;

    // 依次定时投放首批 12 枚贴纸。
    while (_spawnedCount < _initialTargetCount &&
        _simElapsed >= _spawnedCount * 0.14) {
      _spawnSticker(initialOffset: 0);
    }

    final maxImpact = _stepPhysics(dt);
    _emitCollisionHaptic(maxImpact);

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
      _settledGx = _gx;
      _settledGy = _gy;
      _ticker.stop();
    }

    if (mounted) {
      setState(() {});
    }
  }

  void _emitCollisionHaptic(double maxImpact) {
    if (maxImpact < 95) return;
    if (_hapticClock - _lastCollisionHapticAt < 0.075) return;
    _lastCollisionHapticAt = _hapticClock;
    if (maxImpact >= 360) {
      HapticFeedback.mediumImpact();
    } else if (maxImpact >= 165) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  double _stepPhysics(double dt) {
    const padding = 10.0;
    final ceilingY = padding;
    final floorY = _boxHeight - padding;
    var maxImpact = 0.0;

    for (final b in _bodies) {
      // 应用二维体感重力与加速度
      b.vx += _gx * _gravity * dt;
      b.vy += _gy * _gravity * dt;
      b.x += b.vx * dt;
      b.y += b.vy * dt;
      b.angle += b.angularVel * dt;

      // 空气与滚动阻尼
      b.vx *= 0.992;
      b.vy *= 0.992;
      b.angularVel *= 0.95;

      // 贴纸完整进入盒顶后开启四壁全封闭约束，上下甩动或倒置时绝不飞出盒子。
      if (!b.enteredBox && b.y - b.radius >= ceilingY) {
        b.enteredBox = true;
      }

      // 左右侧壁碰撞
      if (b.x - b.radius < padding) {
        if (b.vx < 0) maxImpact = math.max(maxImpact, -b.vx);
        b.x = padding + b.radius;
        b.vx = b.vx.abs() * _restitution;
        b.vy *= 0.94;
        b.angularVel += b.vy * 0.008;
      } else if (b.x + b.radius > _boxWidth - padding) {
        if (b.vx > 0) maxImpact = math.max(maxImpact, b.vx);
        b.x = _boxWidth - padding - b.radius;
        b.vx = -b.vx.abs() * _restitution;
        b.vy *= 0.94;
        b.angularVel -= b.vy * 0.008;
      }

      // 盒顶天花板碰撞（仅对已入盒贴纸生效）
      if (b.enteredBox && b.y - b.radius < ceilingY) {
        if (b.vy < 0) maxImpact = math.max(maxImpact, -b.vy);
        b.y = ceilingY + b.radius;
        if (b.vy < -45) {
          b.vy = -b.vy * _restitution;
        } else {
          b.vy = math.max(0, b.vy);
        }
        b.vx *= 0.94;
        b.angularVel -= b.vx * 0.012;
      }

      // 盒底碰撞
      if (b.y + b.radius > floorY) {
        if (b.vy > 0) maxImpact = math.max(maxImpact, b.vy);
        b.y = floorY - b.radius;
        if (b.vy > 45) {
          b.vy = -b.vy * _restitution;
        } else {
          b.vy = math.min(0, b.vy);
        }
        b.vx *= 0.94;
        b.angularVel += b.vx * 0.012;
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
            maxImpact = math.max(maxImpact, -relNormal);
            final impulse = -(1 + _restitution) * relNormal * 0.5;
            a.vx -= impulse * nx;
            a.vy -= impulse * ny;
            b.vx += impulse * nx;
            b.vy += impulse * ny;
            // 切向摩擦带出灵动自旋
            final tangent = -rvx * ny + rvy * nx;
            a.angularVel -= tangent * 0.006;
            b.angularVel += tangent * 0.006;
          }
        }
      }
    }

    // 约束四壁避免迭代推开穿透边界
    for (final b in _bodies) {
      if (b.y + b.radius > floorY) {
        b.y = floorY - b.radius;
      }
      if (b.enteredBox && b.y - b.radius < ceilingY) {
        b.y = ceilingY + b.radius;
      }
      if (b.x - b.radius < padding) {
        b.x = padding + b.radius;
      } else if (b.x + b.radius > _boxWidth - padding) {
        b.x = _boxWidth - padding - b.radius;
      }
    }
    return maxImpact;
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
                          '晃晃手机或点一点 ✦',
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
  bool enteredBox = false;
}
