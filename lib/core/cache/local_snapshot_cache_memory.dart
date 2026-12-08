import 'dart:convert';

import 'local_snapshot_cache.dart';

LocalSnapshotCache createLocalSnapshotCache() => MemoryLocalSnapshotCache();

/// In-memory [LocalSnapshotCache] that still runs full JSON round-tripping so
/// tests verify serialization, URL stripping, and 7-day pruning identically to
/// disk storage.
class MemoryLocalSnapshotCache implements LocalSnapshotCache {
  final Map<String, String> _snapshots = <String, String>{};
  ({String origin, String userId})? _activeScope;

  @override
  Future<void> write(
    String origin,
    String userId,
    AccountSnapshot snapshot,
  ) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    final key = snapshotScopeHash(normalizedOrigin, userId);
    _snapshots[key] = jsonEncode(snapshot.toJson());
    _activeScope = (origin: normalizedOrigin, userId: userId);
  }

  @override
  Future<AccountSnapshot?> read(String origin, String userId) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    final raw = _snapshots[snapshotScopeHash(normalizedOrigin, userId)];
    if (raw == null) return null;
    try {
      final snapshot = AccountSnapshot.fromJson(jsonDecode(raw));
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
    final scope = _activeScope;
    if (scope == null || scope.origin != normalizedOrigin) return null;
    return read(normalizedOrigin, scope.userId);
  }

  @override
  Future<void> clearAccount(String origin, String userId) async {
    final normalizedOrigin = normalizeSnapshotOrigin(origin);
    _snapshots.remove(snapshotScopeHash(normalizedOrigin, userId));
    if (_activeScope?.origin == normalizedOrigin &&
        _activeScope?.userId == userId) {
      _activeScope = null;
    }
  }

  @override
  Future<void> clearAll() async {
    _snapshots.clear();
    _activeScope = null;
  }

  bool get isEmpty => _snapshots.isEmpty && _activeScope == null;
}
