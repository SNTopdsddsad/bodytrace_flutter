import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/theme/bodytrace_tokens.dart';

/// The original remains available even when there is no local cutout.
class MealPhotoImage extends StatelessWidget {
  const MealPhotoImage({
    super.key,
    required this.original,
    this.sticker,
    this.stickerMode = true,
    this.thumbnail = false,
  });

  final ImageProvider? original;
  final Uint8List? sticker;
  final bool stickerMode;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final png = stickerMode ? sticker : null;
    Widget originalImage() {
      final provider = original;
      if (provider == null) {
        return Center(
          child: Icon(
            Icons.photo_outlined,
            color: t.inkMuted,
            semanticLabel: '离线暂无法加载原图',
          ),
        );
      }
      return Image(
        image: provider,
        fit: thumbnail ? BoxFit.cover : BoxFit.contain,
        semanticLabel: '原图餐照',
        errorBuilder: (_, _, _) => Icon(
          Icons.broken_image_outlined,
          color: t.inkMuted,
          semanticLabel: '餐照加载失败',
        ),
      );
    }
    if (!stickerMode) return originalImage();
    if (png == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(16),
          boxShadow: t.cardShadow,
        ),
        child: Padding(
          padding: EdgeInsets.all(thumbnail ? 4 : 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: originalImage(),
          ),
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        if (t.isDark)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      t.inkPrimary.withValues(alpha: thumbnail ? 0.06 : 0.08),
                      t.inkPrimary.withValues(alpha: 0.02),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.52, 1.0],
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: Image.memory(
            png,
            fit: BoxFit.contain,
            semanticLabel: '餐照贴纸',
            errorBuilder: (_, _, _) => originalImage(),
          ),
        ),
        if (!thumbnail) ...[
          Align(
            alignment: const Alignment(-0.86, -0.52),
            child: Text('✦', style: TextStyle(fontSize: 21, color: t.honey)),
          ),
          Align(
            alignment: const Alignment(0.87, 0.59),
            child: Text('✦', style: TextStyle(fontSize: 14, color: t.honey)),
          ),
        ],
      ],
    );
  }
}
