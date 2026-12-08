import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'local_snapshot_cache.dart';

LocalSnapshotCache createLocalSnapshotCache() => DiskLocalSnapshotCache();

/// Disk-backed account-isolated snapshot cache stored under the application's
/// private support directory at `offline_snapshots/<sha256(origin|userId)>/`.
class DiskLocalSnapshotCache implements LocalSnapshotCache {
  DiskLocalSnapshotCache({
    this.supportDirectory = getApplicationSupportDirectory,
  });

  final Future<Directory> Function() supportDirectory;

  static const String _rootFolder = 'offline_snapshots';
  static const String _snapshotFileName = 'snapshot.json';
  static const String _activeScopeFileName = 'active_scope.json';

  Future<Directory> _rootDir() async =>
      Directory('${(await supportDirectory()).path}/$_rootFolder');

  Future<Directory> _accountDir(String origin, String userId) async =>
      Directory('${(await _rootDir()).path}/${snapshotScopeHash(origin, userId)}');

  Future<File> _snapshotFile(String origin, String userId) async =>
      File('${(await _accountDir(origin, userId)).path}/$_snapshotFileName');

  Future<File> _activeScopeFile() async =>
      File('${(await _rootDir()).path}/$_activeScopeFileName');

  Future<void> _remove(FileSystemEntity entity) async {
    if (await entity.exists()) {
      await entity.delete(recursive: entity is Directory);
    }
  }

  Future<void> _writeAtomicJson(File target, Map<String, dynamic> data) async {
    await target.parent.create(recursive: true);
    final staging = File('${target.path}.part');
    try {
      await staging.writeAsString(jsonEncode(data), flush: true);
      await staging.rename(target.path);
    } finally {
      await _remove(staging);
    }
  }

  Future<({String origin, String userId})?> _readActiveScope() async {
    final file = await _activeScopeFile();
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final origin = decoded['origin'];
      final userId = decoded['userId'];
      if (origin is! String ||
          origin.trim().isEmpty ||
          userId is! String ||
          userId.trim().isEmpty) {
        return null;
      }
      return (origin: normalizeSnapshotOrigin(origin), userId: userId);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(
    String origin,
    String userId,
    AccountSnapshot snapshot,
  ) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    final file = await _snapshotFile(normalizedOrigin, userId);
    await _writeAtomicJson(file, snapshot.toJson());
    await _writeAtomicJson(await _activeScopeFile(), {
      'origin': normalizedOrigin,
      'userId': userId,
    });
  }

  @override
  Future<AccountSnapshot?> read(String origin, String userId) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    final file = await _snapshotFile(normalizedOrigin, userId);
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      final snapshot = AccountSnapshot.fromJson(decoded);
      if (snapshot == null ||
          snapshot.origin != normalizedOrigin ||
          snapshot.user.id != userId) {
        return null;
      }
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<AccountSnapshot?> readLatestForOrigin(String origin) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    final scope = await _readActiveScope();
    if (scope == null || scope.origin != normalizedOrigin) return null;
    return read(normalizedOrigin, scope.userId);
  }

  @override
  Future<void> clearAccount(String origin, String userId) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    await _remove(await _accountDir(normalizedOrigin, userId));
    final scope = await _readActiveScope();
    if (scope != null &&
        scope.origin == normalizedOrigin &&
        scope.userId == userId) {
      await _remove(await _activeScopeFile());
    }
  }

  @override
  Future<void> clearAll() async {
    await _remove(await _rootDir());
  }
}
