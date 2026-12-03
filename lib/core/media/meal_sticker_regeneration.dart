import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/meal_models.dart';
import '../native/sticker_cutout_service.dart';
import '../state/app_state.dart';

extension MealStickerRegeneration on BodyTraceController {
  /// Called when the viewer opens sticker mode for a photo missing its PNG.
  Future<Uint8List?> regenerateMealSticker(
    MealPhoto photo, {
    Uint8List? localJpeg,
  }) async {
    if (kIsWeb) return null;
    final slot = capturePhotoSlot(photo.mealType);
    if (slot.date != photo.date) return null;
    const cutout = StickerCutoutService();
    if (!await cutout.isSupported() || !isPhotoSlotCurrent(slot)) return null;
    Dio? download;
    try {
      var jpeg = localJpeg;
      if (jpeg == null) {
        final uri = Uri.tryParse(photo.url);
        if (uri == null || uri.scheme != 'https') return null;
        // Object storage authorizes the download with its signed URL.
        download = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
        final response = await download.getUri<List<int>>(
          uri,
          options: Options(responseType: ResponseType.bytes),
        );
        if (response.data == null) return null;
        jpeg = Uint8List.fromList(response.data!);
      }
      if (!isPhotoSlotCurrent(slot)) return null;
      final png = (await cutout.generateDieCutSticker(jpeg)).pngBytes;
      if (png == null) return null;
      return await saveRegeneratedSticker(photo, slot, png) ? png : null;
    } on DioException {
      return null;
    } finally {
      download?.close();
    }
  }
}
