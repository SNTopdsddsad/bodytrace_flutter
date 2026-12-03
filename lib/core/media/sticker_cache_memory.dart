import 'dart:typed_data';

import 'sticker_cache_store.dart';

StickerCacheStore createStickerCacheStore() => MemoryStickerCacheStore();

class MemoryStickerCacheStore implements StickerCacheStore {
  final _pending = <String, Map<String, Uint8List>>{};
  final _stickers = <String, Map<String, Uint8List>>{};

  @override
  Future<void> writePending(
    String user,
    String requestId,
    Uint8List jpeg,
  ) async {
    (_pending[user] ??= {})[requestId] = Uint8List.fromList(jpeg);
  }

  @override
  Future<Uint8List?> readPending(String user, String requestId) async {
    final jpeg = _pending[user]?[requestId];
    // Flutter Web's image codecs require native typed arrays.
    return jpeg == null ? null : Uint8List.fromList(jpeg);
  }

  @override
  Future<void> deletePending(String user, String requestId) async {
    _pending[user]?.remove(requestId);
  }

  @override
  Future<void> clearPending(String user) async => _pending.remove(user);

  @override
  Future<void> writeSticker(String user, String photoId, Uint8List png) async {
    final stickers = _stickers[user] ??= {};
    stickers.remove(photoId);
    stickers[photoId] = Uint8List.fromList(png);
    if (stickers.length > StickerCacheStore.stickerLimit) {
      stickers.remove(stickers.keys.first);
    }
  }

  @override
  Future<Uint8List?> readSticker(String user, String photoId) async {
    final stickers = _stickers[user];
    final png = stickers?.remove(photoId);
    if (png != null) stickers![photoId] = png;
    return png == null ? null : Uint8List.fromList(png);
  }

  @override
  Future<void> deleteSticker(String user, String photoId) async {
    _stickers[user]?.remove(photoId);
  }

  @override
  Future<void> clearUser(String user) async {
    _pending.remove(user);
    _stickers.remove(user);
  }
}
