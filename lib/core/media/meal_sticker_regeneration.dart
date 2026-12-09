import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/meal_models.dart';
import '../native/sticker_cutout_service.dart';

typedef StickerSourceBytesFetcher = Future<Uint8List?> Function(Uri uri);

enum StickerRegenerationStatus {
  ok,
  skippedTransient,
  failedInvalidUri,
  failedDownload,
  failedUnsupported,
  failedCutout,
}

class StickerRegenerationAttempt {
  const StickerRegenerationAttempt({
    required this.status,
    this.pngBytes,
  });

  final StickerRegenerationStatus status;
  final Uint8List? pngBytes;

  bool get isPermanentFailure => switch (status) {
    StickerRegenerationStatus.failedInvalidUri ||
    StickerRegenerationStatus.failedDownload ||
    StickerRegenerationStatus.failedUnsupported ||
    StickerRegenerationStatus.failedCutout => true,
    StickerRegenerationStatus.ok ||
    StickerRegenerationStatus.skippedTransient => false,
  };
}

/// Validates whether [uri] is permitted for on-device sticker regeneration.
///
/// Release builds strictly require `https`. Debug builds (`[debugMode] == true`)
/// additionally allow `http` image URLs sharing the exact same `origin`
/// (`scheme + host + port`) as the active `[baseUrl]`.
bool isAllowedStickerSourceUri(
  Uri uri, {
  required String baseUrl,
  bool debugMode = kDebugMode,
}) {
  if (!uri.hasAuthority || uri.host.isEmpty) return false;
  if (uri.scheme == 'https') return true;
  if (debugMode && uri.scheme == 'http') {
    final base = Uri.tryParse(baseUrl);
    return base != null &&
        base.hasAuthority &&
        base.host.isNotEmpty &&
        uri.origin == base.origin;
  }
  return false;
}

/// Returns non-empty unique candidate URLs for downloading a meal photo source.
List<String> stickerCandidateUrls(
  MealPhoto photo, {
  bool preferThumbnail = false,
}) {
  final thumb = photo.thumbUrl.trim();
  final full = photo.url.trim();
  final ordered = preferThumbnail ? [thumb, full] : [full, thumb];
  final unique = <String>[];
  for (final raw in ordered) {
    if (raw.isNotEmpty && !unique.contains(raw)) {
      unique.add(raw);
    }
  }
  return unique;
}

const int _maxStickerSourceBytes = 8 * 1024 * 1024;

/// Downloads raw image bytes from a signed object-storage URL (or same-origin
/// debug HTTP URL) without attaching Bearer credentials or custom `Origin`.
Future<Uint8List?> defaultFetchStickerSourceBytes(Uri uri) async {
  final download = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  try {
    final response = await download.getUri<List<int>>(
      uri,
      options: Options(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null || data.isEmpty || data.length > _maxStickerSourceBytes) {
      return null;
    }
    return Uint8List.fromList(data);
  } on DioException {
    return null;
  } finally {
    download.close();
  }
}

/// Downloads (if [localJpeg] is absent) and runs on-device die-cut sticker
/// segmentation for [photo].
Future<StickerRegenerationAttempt> downloadAndCutoutSticker({
  required MealPhoto photo,
  required String baseUrl,
  required bool Function() isStillCurrent,
  Uint8List? localJpeg,
  bool preferThumbnail = false,
  bool debugMode = kDebugMode,
  StickerCutoutService cutout = const StickerCutoutService(),
  StickerSourceBytesFetcher? fetcher,
}) async {
  if (kIsWeb) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.failedUnsupported,
    );
  }
  final candidates = stickerCandidateUrls(
    photo,
    preferThumbnail: preferThumbnail,
  );
  if (localJpeg == null && candidates.isEmpty) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.skippedTransient,
    );
  }
  if (!await cutout.isSupported()) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.failedUnsupported,
    );
  }
  if (!isStillCurrent()) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.skippedTransient,
    );
  }

  final effectiveFetcher = fetcher ?? defaultFetchStickerSourceBytes;
  var sourceBytes = localJpeg;
  if (sourceBytes == null) {
    final allowedUris = <Uri>[];
    for (final raw in candidates) {
      final parsed = Uri.tryParse(raw);
      if (parsed != null &&
          isAllowedStickerSourceUri(
            parsed,
            baseUrl: baseUrl,
            debugMode: debugMode,
          )) {
        allowedUris.add(parsed);
      }
    }
    if (allowedUris.isEmpty) {
      return const StickerRegenerationAttempt(
        status: StickerRegenerationStatus.failedInvalidUri,
      );
    }
    for (final uri in allowedUris) {
      if (!isStillCurrent()) {
        return const StickerRegenerationAttempt(
          status: StickerRegenerationStatus.skippedTransient,
        );
      }
      Uint8List? fetched;
      try {
        fetched = await effectiveFetcher(uri);
      } catch (_) {
        fetched = null;
      }
      if (!isStillCurrent()) {
        return const StickerRegenerationAttempt(
          status: StickerRegenerationStatus.skippedTransient,
        );
      }
      if (fetched != null &&
          fetched.isNotEmpty &&
          fetched.length <= _maxStickerSourceBytes) {
        sourceBytes = fetched;
        break;
      }
    }
    if (sourceBytes == null) {
      return const StickerRegenerationAttempt(
        status: StickerRegenerationStatus.failedDownload,
      );
    }
  }

  if (!isStillCurrent()) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.skippedTransient,
    );
  }
  final result = await cutout.generateDieCutSticker(sourceBytes);
  if (!isStillCurrent()) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.skippedTransient,
    );
  }
  final png = result.pngBytes;
  if (png == null || png.isEmpty) {
    return const StickerRegenerationAttempt(
      status: StickerRegenerationStatus.failedCutout,
    );
  }
  return StickerRegenerationAttempt(
    status: StickerRegenerationStatus.ok,
    pngBytes: png,
  );
}
