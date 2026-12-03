import 'dart:typed_data';

import '../models/meal_models.dart';
import 'sticker_cache_memory.dart';
import 'sticker_cache_memory.dart'
    if (dart.library.io) 'sticker_cache_io.dart'
    as platform;

typedef PendingPhotoKey = ({String requestId, String date, MealType mealType});

/// Pending JPEGs and disposable sticker PNGs use separate per-account stores.
abstract interface class StickerCacheStore {
  factory StickerCacheStore() => platform.createStickerCacheStore();
  factory StickerCacheStore.memory() = MemoryStickerCacheStore;

  static const stickerLimit = 150;

  Future<List<PendingPhotoKey>> listPending(String user);
  Future<void> writePending(
    String user,
    PendingPhotoKey key,
    Uint8List jpeg, {
    Uint8List? sticker,
  });
  Future<Uint8List?> readPending(String user, PendingPhotoKey key);
  Future<Uint8List?> readPendingSticker(String user, PendingPhotoKey key);
  Future<void> deletePending(String user, PendingPhotoKey key);
  Future<void> clearPending(String user);

  Future<void> writeSticker(String user, String photoId, Uint8List png);
  Future<Uint8List?> readSticker(String user, String photoId);
  Future<void> deleteSticker(String user, String photoId);
  Future<void> clearUser(String user);
}
