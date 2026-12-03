import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/meal_models.dart';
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
    '${(await supportDirectory()).path}/pending_uploads/${_component(user)}',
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
  Future<List<PendingPhotoKey>> listPending(String user) async {
    final dir = await _pending(user);
    if (!await dir.exists()) return [];
    final entries = <({PendingPhotoKey key, DateTime written})>[];
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is! File) continue;
      if (entry.path.endsWith('.part')) {
        await _remove(entry);
        continue;
      }
      if (!entry.path.endsWith('.jpg')) continue;
      final name = entry.uri.pathSegments.last;
      final parts = name.substring(0, name.length - 4).split('_');
      if (parts.length != 3 || !Uuid.isValidUUID(fromString: parts[2])) {
        continue;
      }
      final meal = MealType.values
          .where((m) => m.apiValue == parts[1])
          .firstOrNull;
      if (meal == null) continue;
      entries.add((
        key: (date: parts[0], mealType: meal, requestId: parts[2]),
        written: await entry.lastModified(),
      ));
    }
    entries.sort((a, b) => a.written.compareTo(b.written));
    return [for (final entry in entries) entry.key];
  }

  File _pendingFile(
    Directory dir,
    PendingPhotoKey key,
    String extension,
  ) => File(
    '${dir.path}/${_component(key.date)}_${key.mealType.apiValue}_${_component(key.requestId)}.$extension',
  );

  Future<void> _writeAtomic(File file, Uint8List bytes) async {
    final staging = File('${file.path}.part');
    try {
      await _write(staging, bytes);
      await staging.rename(file.path);
    } finally {
      await _remove(staging);
    }
  }

  @override
  Future<void> writePending(
    String user,
    PendingPhotoKey key,
    Uint8List jpeg, {
    Uint8List? sticker,
  }) async {
    final dir = await _pending(user);
    await _writeAtomic(_pendingFile(dir, key, 'jpg'), jpeg);
    if (sticker != null) {
      try {
        await _writeAtomic(_pendingFile(dir, key, 'png'), sticker);
      } on FileSystemException {
        // The JPEG is recoverable on its own; the viewer can regenerate its sticker.
      }
    }
  }

  Future<Uint8List?> _read(File file) async {
    return await file.exists() ? await file.readAsBytes() : null;
  }

  @override
  Future<Uint8List?> readPending(String user, PendingPhotoKey key) async =>
      _read(_pendingFile(await _pending(user), key, 'jpg'));

  @override
  Future<Uint8List?> readPendingSticker(
    String user,
    PendingPhotoKey key,
  ) async => _read(_pendingFile(await _pending(user), key, 'png'));

  @override
  Future<void> deletePending(String user, PendingPhotoKey key) async {
    final dir = await _pending(user);
    await _remove(_pendingFile(dir, key, 'png'));
    await _remove(_pendingFile(dir, key, 'jpg'));
  }

  @override
  Future<void> clearPending(String user) async {
    await _remove(await _pending(user));
    // Earlier versions kept bare requestId.jpg files without the original meal slot.
    await _remove(
      Directory(
        '${(await temporaryDirectory()).path}/pending_uploads/${_component(user)}',
      ),
    );
  }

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
