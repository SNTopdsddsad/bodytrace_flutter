import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Bundled photo-realistic die-cut sticker asset paths (`512x512` transparent PNG).
class StickerAssets {
  const StickerAssets._();

  static const String bun = 'assets/stickers/bun.png';
  static const String salad = 'assets/stickers/salad.png';
  static const String salmon = 'assets/stickers/salmon.png';
  static const String mealBreakfast = 'assets/stickers/meal_breakfast.png';
  static const String mealLunch = 'assets/stickers/meal_lunch.png';
  static const String mealDinner = 'assets/stickers/meal_dinner.png';
  static const String mealSnack = 'assets/stickers/meal_snack.png';
  static const String supplements = 'assets/stickers/supplements.png';
  static const String scale = 'assets/stickers/scale.png';
  static const String bodyFat = 'assets/stickers/body_fat.png';
  static const String bloodPressure = 'assets/stickers/blood_pressure.png';
  static const String workout = 'assets/stickers/workout.png';
  static const String profile = 'assets/stickers/profile.png';

  static String forMealType(String mealType) {
    return switch (mealType) {
      'breakfast' => mealBreakfast,
      'lunch' => mealLunch,
      'dinner' => mealDinner,
      _ => mealSnack,
    };
  }
}

/// Renders a die-cut transparent PNG sticker with optional Hero transition and
/// signature pastel four-point `✦` sparkles.
class StickerHero extends StatelessWidget {
  const StickerHero({
    super.key,
    required this.assetPath,
    this.size = 148,
    this.heroTag,
    this.showSparkles = true,
    this.sparkleColor = const Color(0x66B8AA93),
    this.tiltRadians = 0,
  });

  final String assetPath;
  final double size;
  final Object? heroTag;
  final bool showSparkles;
  final Color sparkleColor;
  final double tiltRadians;

  @override
  Widget build(BuildContext context) {
    Widget image = Transform.rotate(
      angle: tiltRadians,
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );

    if (heroTag != null) {
      image = Hero(tag: heroTag!, child: image);
    }

    if (!showSparkles) {
      return SizedBox(width: size, height: size, child: Center(child: image));
    }

    final isCompact = size < 90;
    final extraW = isCompact ? 20.0 : 44.0;
    final extraH = isCompact ? 8.0 : 16.0;

    return SizedBox(
      width: size + extraW,
      height: size + extraH,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: isCompact ? 2 : 8,
            right: isCompact ? 2 : 8,
            child: _FourPointSparkle(
              size: isCompact ? 10 : 13,
              color: sparkleColor,
            ),
          ),
          Positioned(
            bottom: isCompact ? 4 : 14,
            left: isCompact ? 3 : 10,
            child: _FourPointSparkle(
              size: isCompact ? 8 : 10,
              color: sparkleColor.withValues(alpha: 0.55),
            ),
          ),
          Positioned(
            top: size * 0.42,
            left: isCompact ? 0 : 2,
            child: _FourPointSparkle(
              size: isCompact ? 5.5 : 7,
              color: sparkleColor.withValues(alpha: 0.42),
            ),
          ),
          image,
        ],
      ),
    );
  }
}

class _FourPointSparkle extends StatelessWidget {
  const _FourPointSparkle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _SparklePainter(color),
    );
  }
}

class _SparklePainter extends CustomPainter {
  const _SparklePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy);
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
  bool shouldRepaint(_SparklePainter oldDelegate) => oldDelegate.color != color;
}
