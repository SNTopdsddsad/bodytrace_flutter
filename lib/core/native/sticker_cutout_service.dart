import 'package:flutter/services.dart';

/// Result of Stage-2 on-device foreground subject cutout ("一拍即贴").
class StickerCutoutResult {
  const StickerCutoutResult({
    required this.supported,
    this.pngBytes,
    this.message,
  });

  final bool supported;
  final Uint8List? pngBytes;
  final String? message;
}

/// Platform-channel bridge reserved for native on-device subject cutout:
/// - iOS 17+: Vision `VNGenerateForegroundInstanceMaskRequest`
/// - Android: Google ML Kit Subject Segmentation
///
/// While native plugin handlers are not yet attached (Stage 1), callers receive
/// a graceful `supported: false` result and fall back to rounded Polaroid/sticker
/// cards without crashing.
class StickerCutoutService {
  const StickerCutoutService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.bodytrace/sticker_cutout';

  final MethodChannel _channel;

  Future<bool> isSupported() async {
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<StickerCutoutResult> generateDieCutSticker(
    Uint8List sourceImageBytes, {
    double borderWidthPx = 18,
  }) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        'generateSticker',
        <String, dynamic>{
          'bytes': sourceImageBytes,
          'borderWidthPx': borderWidthPx,
        },
      );
      if (bytes == null || bytes.isEmpty) {
        return const StickerCutoutResult(
          supported: true,
          message: '未能识别到清晰食物主体，已保留原图餐照。',
        );
      }
      return StickerCutoutResult(supported: true, pngBytes: bytes);
    } on MissingPluginException {
      return const StickerCutoutResult(
        supported: false,
        message: '端侧抠图原生桥接将在阶段 2 接入（iOS Vision / Android ML Kit）。',
      );
    } on PlatformException catch (error) {
      return StickerCutoutResult(
        supported: true,
        message: error.message ?? '端侧抠图失败，已保留原图餐照。',
      );
    }
  }
}
