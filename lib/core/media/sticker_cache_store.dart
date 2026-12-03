import 'dart:typed_data';

import 'sticker_cache_memory.dart';
import 'sticker_cache_memory.dart'
    if (dart.library.io) 'sticker_cache_io.dart'
    as platform;

/// Pending JPEGs and disposable sticker PNGs use separate per-account stores.
abstract interface class StickerCacheStore {
  factory StickerCacheStore() => platform.createStickerCacheStore();
  factory StickerCacheStore.memory() = MemoryStickerCacheStore;

  static const stickerLimit = 150;

  Future<void> writePending(String user, String requestId, Uint8List jpeg);
  Future<Uint8List?> readPending(String user, String requestId);
  Future<void> deletePending(String user, String requestId);
  Future<void> clearPending(String user);

  Future<void> writeSticker(String user, String photoId, Uint8List png);
  Future<Uint8List?> readSticker(String user, String photoId);
  Future<void> deleteSticker(String user, String photoId);
  Future<void> clearUser(String user);
}
