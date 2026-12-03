import 'dart:typed_data';

import 'sticker_cache_store.dart';

StickerCacheStore createStickerCacheStore() => MemoryStickerCacheStore();

class MemoryStickerCacheStore implements StickerCacheStore {
  final _pending =
      <String, Map<PendingPhotoKey, ({Uint8List jpeg, Uint8List? sticker})>>{};
  final _stickers = <String, Map<String, Uint8List>>{};

  @override
  Future<List<PendingPhotoKey>> listPending(String user) async =>
      _pending[user]?.keys.toList() ?? [];

  @override
  Future<void> writePending(
    String user,
    PendingPhotoKey key,
    Uint8List jpeg, {
    Uint8List? sticker,
  }) async {
    (_pending[user] ??= {})[key] = (
      jpeg: Uint8List.fromList(jpeg),
      sticker: sticker == null ? null : Uint8List.fromList(sticker),
    );
  }

  @override
  Future<Uint8List?> readPending(String user, PendingPhotoKey key) async {
    final jpeg = _pending[user]?[key]?.jpeg;
    // Flutter Web's image codecs require native typed arrays.
    return jpeg == null ? null : Uint8List.fromList(jpeg);
  }

  @override
  Future<Uint8List?> readPendingSticker(
    String user,
    PendingPhotoKey key,
  ) async {
    final sticker = _pending[user]?[key]?.sticker;
    return sticker == null ? null : Uint8List.fromList(sticker);
  }

  @override
  Future<void> deletePending(String user, PendingPhotoKey key) async {
    _pending[user]?.remove(key);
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
