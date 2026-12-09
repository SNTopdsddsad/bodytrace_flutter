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
  static const firstCallTimeout = Duration(seconds: 6);
  static const steadyCallTimeout = Duration(seconds: 3);

  static final Set<String> _warmedChannels = <String>{};

  final MethodChannel _channel;

  @visibleForTesting
  bool get isEngineWarmed => _warmedChannels.contains(_channel.name);

  @visibleForTesting
  static void resetWarmStateForTesting() {
    _warmedChannels.clear();
  }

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

  /// Pre-initializes the native cutout engine (e.g. Android ONNX Runtime
  /// session) in the background when entering the camera screen. Never throws
  /// and avoids creating Dart timers so headless widget tests leave zero
  /// pending timers when the channel is unmocked.
  Future<void> warmUp() async {
    if (kIsWeb || _warmedChannels.contains(_channel.name)) return;
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>('warmUp');
      final status = data?['status'] as String?;
      if (status == 'ok' || status == 'unsupported') {
        _warmedChannels.add(_channel.name);
      }
    } on MissingPluginException {
      // Unimplemented platform side; first real call still works.
    } on PlatformException {
      // Ignore pre-warm errors.
    } on TypeError {
      // Ignore unexpected mock responses.
    }
  }

  Future<StickerCutoutResult> generateDieCutSticker(
    Uint8List sourceImageBytes, {
    double borderWidthPx = 16,
    Duration? timeout,
  }) async {
    const unsupported = StickerCutoutResult(status: 'unsupported');
    if (kIsWeb) return unsupported;
    final effectiveTimeout =
        timeout ??
        (_warmedChannels.contains(_channel.name)
            ? steadyCallTimeout
            : firstCallTimeout);
    try {
      final data = await _channel
          .invokeMapMethod<String, dynamic>('generateSticker', {
            'bytes': sourceImageBytes,
            'maxEdgePx': 512,
            'borderWidthPx': borderWidthPx,
            'paddingPx': 16.0,
          })
          .timeout(effectiveTimeout);
      final png = data?['pngBytes'] as Uint8List?;
      final status = data?['status'] as String? ?? 'error';
      if (status == 'ok' || status == 'no_subject' || status == 'unsupported') {
        _warmedChannels.add(_channel.name);
      }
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
