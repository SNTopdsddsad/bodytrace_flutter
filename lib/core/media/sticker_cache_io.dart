import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'sticker_cache_store.dart';

StickerCacheStore createStickerCacheStore() => DiskStickerCacheStore();

class DiskStickerCacheStore implements StickerCacheStore {
  DiskStickerCacheStore({
    this.temporaryDirectory = getTemporaryDirectory,
    this.supportDirectory = getApplicationSupportDirectory,
  });

  final Future<Directory> Function() temporaryDirectory;
  final Future<Directory> Function() supportDirectory;

  // Preserve legible UUID filenames, including when the account scope is a URL.
  static String _component(String value) =>
      RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(value)
      ? value
      : '~${base64Url.encode(utf8.encode(value))}';

  Future<Directory> _pending(String user) async => Directory(
    '${(await temporaryDirectory()).path}/pending_uploads/${_component(user)}',
  );

  Future<Directory> _stickers(String user) async => Directory(
    '${(await supportDirectory()).path}/stickers/${_component(user)}',
  );

  File _file(Directory dir, String id, String extension) =>
      File('${dir.path}/${_component(id)}.$extension');

  Future<void> _write(File file, Uint8List bytes) async {
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  Future<void> _remove(FileSystemEntity entry) async {
    if (await entry.exists()) await entry.delete(recursive: entry is Directory);
  }

  @override
  Future<void> writePending(
    String user,
    String requestId,
    Uint8List jpeg,
  ) async => _write(_file(await _pending(user), requestId, 'jpg'), jpeg);

  @override
  Future<Uint8List?> readPending(String user, String requestId) async {
    final file = _file(await _pending(user), requestId, 'jpg');
    return await file.exists() ? await file.readAsBytes() : null;
  }

  @override
  Future<void> deletePending(String user, String requestId) async =>
      _remove(_file(await _pending(user), requestId, 'jpg'));

  @override
  Future<void> clearPending(String user) async => _remove(await _pending(user));

  @override
  Future<void> writeSticker(String user, String photoId, Uint8List png) async {
    final directory = await _stickers(user);
    await _write(_file(directory, photoId, 'png'), png);
    final entries = await directory
        .list(followLinks: false)
        .where((e) => e is File)
        .cast<File>()
        .toList();
    if (entries.length <= StickerCacheStore.stickerLimit) return;
    final dated = await Future.wait(
      entries.map((f) async => (file: f, used: await f.lastModified())),
    );
    dated.sort((a, b) => a.used.compareTo(b.used));
    for (final entry in dated.take(
      dated.length - StickerCacheStore.stickerLimit,
    )) {
      await _remove(entry.file);
    }
  }

  @override
  Future<Uint8List?> readSticker(String user, String photoId) async {
    final file = _file(await _stickers(user), photoId, 'png');
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    await file.setLastModified(DateTime.now());
    return bytes;
  }

  @override
  Future<void> deleteSticker(String user, String photoId) async =>
      _remove(_file(await _stickers(user), photoId, 'png'));

  @override
  Future<void> clearUser(String user) async {
    await clearPending(user);
    await _remove(await _stickers(user));
  }
}
