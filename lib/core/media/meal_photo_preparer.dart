import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Produces the complete, oriented JPEG once, before assigning upload bytes.
class MealPhotoPreparer {
  const MealPhotoPreparer({this.encodeJpeg = _encodeJpeg});

  static const maxEdge = 1600;
  static const maxBytes = 8 * 1024 * 1024;
  static const visionMaxEdge = 1024;
  static const visionQuality = 75;
  static const visionMaxBytes = 2 * 1024 * 1024;

  final Future<Uint8List> Function(Uint8List, int, int, int) encodeJpeg;

  Future<Uint8List> prepare(Uint8List source) => _prepare(
    source,
    maxEdge: maxEdge,
    qualities: const [85, 72],
    maxBytes: maxBytes,
    limitLabel: '8 MiB',
  );

  /// Secondary compression for Vision AI requests (<= 1024px longest edge, JPEG 75).
  Future<Uint8List> prepareForVision(Uint8List source) => _prepare(
    source,
    maxEdge: visionMaxEdge,
    qualities: const [visionQuality, 60],
    maxBytes: visionMaxBytes,
    limitLabel: '2 MiB',
  );

  Future<Uint8List> _prepare(
    Uint8List source, {
    required int maxEdge,
    required List<int> qualities,
    required int maxBytes,
    required String limitLabel,
  }) async {
    if (source.isEmpty) throw const FormatException('照片为空，请重新选图。');
    final buffer = await ui.ImmutableBuffer.fromUint8List(source);
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          if (width <= maxEdge && height <= maxEdge) {
            return const ui.TargetImageSize();
          }
          return width >= height
              ? ui.TargetImageSize(width: maxEdge)
              : ui.TargetImageSize(height: maxEdge);
        },
      );
      image = (await codec.getNextFrame()).image;
      return await _encodeFrame(
        image,
        qualities: qualities,
        maxBytes: maxBytes,
        limitLabel: limitLabel,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('无法读取这张照片，请改选 JPEG 或 PNG。');
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<Uint8List> _encodeFrame(
    ui.Image image, {
    required List<int> qualities,
    required int maxBytes,
    required String limitLabel,
  }) async {
    // The decoded pixels already include EXIF rotation/reflection. Passing a
    // bounded raster avoids a second full-resolution decode in the JPEG plugin.
    final pixels = await image.toByteData(format: ui.ImageByteFormat.png);
    if (pixels == null) throw const FormatException('无法解码照片。');
    final png = pixels.buffer.asUint8List(
      pixels.offsetInBytes,
      pixels.lengthInBytes,
    );
    for (final quality in qualities) {
      final jpeg = await encodeJpeg(png, image.width, image.height, quality);
      if (jpeg.isEmpty) throw const FormatException('照片编码失败，请重新选图。');
      if (jpeg.length <= maxBytes) return jpeg;
    }
    throw FormatException('压缩后的照片仍超过 $limitLabel，请重新选图。');
  }

  static Future<Uint8List> _encodeJpeg(
    Uint8List pixels,
    int width,
    int height,
    int quality,
  ) => FlutterImageCompress.compressWithList(
    pixels,
    minWidth: width,
    minHeight: height,
    quality: quality,
    autoCorrectionAngle: false,
  );
}
