import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Produces the complete, oriented JPEG once, before assigning upload bytes.
class MealPhotoPreparer {
  const MealPhotoPreparer({this.encodeJpeg = _encodeJpeg});

  static const maxEdge = 1600;
  static const maxBytes = 8 * 1024 * 1024;

  final Future<Uint8List> Function(Uint8List, int, int, int) encodeJpeg;

  Future<Uint8List> prepare(Uint8List source) async {
    if (source.isEmpty) throw const FormatException('照片为空，请重新选图。');
    final buffer = await ui.ImmutableBuffer.fromUint8List(source);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final longest = math.max(descriptor.width, descriptor.height);
      final target = math.min(longest, maxEdge);
      final landscape = descriptor.width >= descriptor.height;
      codec = await descriptor.instantiateCodec(
        targetWidth: landscape ? target : null,
        targetHeight: landscape ? null : target,
      );
      image = (await codec.getNextFrame()).image;
      return await _encodeFrame(image);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('无法读取这张照片，请改选 JPEG 或 PNG。');
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  Future<Uint8List> _encodeFrame(ui.Image image) async {
    // The decoded pixels already include EXIF rotation/reflection. Passing a
    // bounded raster avoids a second full-resolution decode in the JPEG plugin.
    final pixels = await image.toByteData(format: ui.ImageByteFormat.png);
    if (pixels == null) throw const FormatException('无法解码照片。');
    final png = pixels.buffer.asUint8List(
      pixels.offsetInBytes,
      pixels.lengthInBytes,
    );
    for (final quality in const [85, 72]) {
      final jpeg = await encodeJpeg(png, image.width, image.height, quality);
      if (jpeg.isEmpty) throw const FormatException('照片编码失败，请重新选图。');
      if (jpeg.length <= maxBytes) return jpeg;
    }
    throw const FormatException('压缩后的照片仍超过 8 MiB，请重新选图。');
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
