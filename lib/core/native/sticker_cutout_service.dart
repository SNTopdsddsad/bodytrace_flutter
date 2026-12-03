import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class StickerCutoutResult {
  const StickerCutoutResult({
    required this.status,
    this.engine = 'none',
    this.pngBytes,
    this.durationMs = 0,
    this.foregroundRatio,
    this.message,
  });

  final String status;
  final String engine;
  final Uint8List? pngBytes;
  final int durationMs;
  final double? foregroundRatio;
  final String? message;

  bool get supported => status != 'unsupported';
}

class StickerCutoutService {
  const StickerCutoutService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.bodytrace/sticker_cutout';
  final MethodChannel _channel;

  Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>(
        'isSupported',
      );
      return info?['supported'] == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<StickerCutoutResult> generateDieCutSticker(
    Uint8List sourceImageBytes, {
    double borderWidthPx = 16,
  }) async {
    const unsupported = StickerCutoutResult(status: 'unsupported');
    if (kIsWeb) return unsupported;
    try {
      final data = await _channel
          .invokeMapMethod<String, dynamic>('generateSticker', {
            'bytes': sourceImageBytes,
            'maxEdgePx': 512,
            'borderWidthPx': borderWidthPx,
            'paddingPx': 16.0,
          })
          .timeout(const Duration(seconds: 3));
      final png = data?['pngBytes'] as Uint8List?;
      final status = data?['status'] as String? ?? 'error';
      return StickerCutoutResult(
        status: status == 'ok' && (png == null || png.isEmpty)
            ? 'error'
            : status,
        pngBytes: status == 'ok' && png != null && png.isNotEmpty ? png : null,
        engine: data?['engine'] as String? ?? 'none',
        durationMs: data?['durationMs'] as int? ?? 0,
        foregroundRatio: (data?['foregroundRatio'] as num?)?.toDouble(),
        message: data?['message'] as String?,
      );
    } on MissingPluginException {
      return unsupported;
    } on TimeoutException {
      return const StickerCutoutResult(status: 'error', message: '抠图超时，已保留原图。');
    } on PlatformException catch (error) {
      return StickerCutoutResult(status: 'error', message: error.message);
    } on TypeError {
      return const StickerCutoutResult(
        status: 'error',
        message: '无法读取贴纸，已保留原图。',
      );
    }
  }
}
