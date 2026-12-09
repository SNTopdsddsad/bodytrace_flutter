part of 'app_state.dart';

/// Snapshot of a measurement entry currently sitting in the delayed-delete undo
/// window before `DELETE /api/v1/measurements/:id` is dispatched.
class PendingMeasurementDeletion {
  const PendingMeasurementDeletion({
    required this.entry,
    required this.token,
    this.previousLatest,
    this.previousPrevious,
  });

  final MeasurementEntry entry;
  final int token;
  final MeasurementEntry? previousLatest;
  final MeasurementEntry? previousPrevious;
}

/// Lightweight one-shot feedback emitted from async background measurement
/// commits or post-write refresh reconciliations.
class MeasurementNotice {
  const MeasurementNotice({
    required this.id,
    required this.message,
    this.isError = false,
  });

  final int id;
  final String message;
  final bool isError;
}

int _compareMeasurementDesc(MeasurementEntry a, MeasurementEntry b) {
  final dateCmp = b.date.compareTo(a.date);
  if (dateCmp != 0) return dateCmp;

  final aHasTime = a.time != null && a.time!.isNotEmpty;
  final bHasTime = b.time != null && b.time!.isNotEmpty;
  if (aHasTime != bHasTime) return aHasTime ? -1 : 1;
  if (aHasTime && bHasTime) {
    final timeCmp = b.time!.compareTo(a.time!);
    if (timeCmp != 0) return timeCmp;
  }

  final aCreated = a.createdAt ?? '';
  final bCreated = b.createdAt ?? '';
  if (aCreated != bCreated) return bCreated.compareTo(aCreated);

  return b.id.compareTo(a.id);
}

int? _measurementRangeDays(String range) => switch (range) {
  '7' => 7,
  '30' => 30,
  '90' => 90,
  _ => null,
};

bool _isDateWithinRange(String date, String range, String today) {
  final days = _measurementRangeDays(range);
  if (days == null) return true;
  final cutoff = BizDate.shift(today, -(days - 1));
  return date.compareTo(cutoff) >= 0;
}

(MeasurementEntry?, MeasurementEntry?) _resolveLatestPairForKind(
  MeasurementKind kind,
  Iterable<MeasurementEntry> candidates,
) {
  final byId = <String, MeasurementEntry>{};
  for (final e in candidates) {
    if (e.kind == kind) byId[e.id] = e;
  }
  if (byId.isEmpty) return (null, null);
  final sorted = byId.values.toList()..sort(_compareMeasurementDesc);
  final latest = sorted.first;
  MeasurementEntry? previous;
  for (var i = 1; i < sorted.length; i++) {
    final candidate = sorted[i];
    if (kind == MeasurementKind.bloodPressure &&
        candidate.period != latest.period) {
      continue;
    }
    previous = candidate;
    break;
  }
  return (latest, previous);
}

MeasurementDashboard _withKindSummary(
  MeasurementDashboard current,
  MeasurementKind kind, {
  required List<MeasurementEntry> entries,
  required MeasurementEntry? latest,
  required MeasurementEntry? previous,
}) {
  return MeasurementDashboard(
    range: current.range,
    entries: entries,
    latestWeight: kind == MeasurementKind.weight
        ? latest
        : current.latestWeight,
    latestBodyFat: kind == MeasurementKind.bodyFat
        ? latest
        : current.latestBodyFat,
    latestBloodPressure: kind == MeasurementKind.bloodPressure
        ? latest
        : current.latestBloodPressure,
    previousWeight: kind == MeasurementKind.weight
        ? previous
        : current.previousWeight,
    previousBodyFat: kind == MeasurementKind.bodyFat
        ? previous
        : current.previousBodyFat,
    previousBloodPressure: kind == MeasurementKind.bloodPressure
        ? previous
        : current.previousBloodPressure,
    targetWeightKg: current.targetWeightKg,
    legacyWeightKg: current.legacyWeightKg,
    today: current.today,
    timeZone: current.timeZone,
  );
}

/// Merges an inserted, updated, or restored entry into the current dashboard
/// without overwriting concurrent changes to other kinds, entries, or targets.
MeasurementDashboard _mergeMeasurementUpsert(
  MeasurementDashboard current,
  MeasurementEntry entry, {
  required String fallbackToday,
  MeasurementEntry? extraCandidateA,
  MeasurementEntry? extraCandidateB,
}) {
  final today = current.today.isNotEmpty ? current.today : fallbackToday;
  final nextEntries = current.entries.where((e) => e.id != entry.id).toList();
  if (_isDateWithinRange(entry.date, current.range, today)) {
    nextEntries.add(entry);
    nextEntries.sort(_compareMeasurementDesc);
  }

  final curLatest = current.latestFor(entry.kind);
  final curPrevious = current.previousFor(entry.kind);
  final candidates = <MeasurementEntry>[
    ...nextEntries.where((e) => e.kind == entry.kind),
    if (curLatest != null && curLatest.id != entry.id) curLatest,
    if (curPrevious != null && curPrevious.id != entry.id) curPrevious,
    if (extraCandidateA != null && extraCandidateA.id != entry.id)
      extraCandidateA,
    if (extraCandidateB != null && extraCandidateB.id != entry.id)
      extraCandidateB,
    entry,
  ];
  final (latest, previous) = _resolveLatestPairForKind(entry.kind, candidates);
  return _withKindSummary(
    current,
    entry.kind,
    entries: nextEntries,
    latest: latest,
    previous: previous,
  );
}

/// Optimistically removes a single entry while keeping out-of-range fallback
/// `latest` / `previous` candidates intact so short windows never flash `--`.
MeasurementDashboard _mergeMeasurementRemove(
  MeasurementDashboard current,
  MeasurementEntry entry,
) {
  final remaining = current.entries.where((e) => e.id != entry.id).toList();
  final curLatest = current.latestFor(entry.kind);
  final curPrevious = current.previousFor(entry.kind);
  final candidates = <MeasurementEntry>[
    ...remaining.where((e) => e.kind == entry.kind),
    if (curLatest != null && curLatest.id != entry.id) curLatest,
    if (curPrevious != null && curPrevious.id != entry.id) curPrevious,
  ];
  final (latest, previous) = _resolveLatestPairForKind(entry.kind, candidates);
  return _withKindSummary(
    current,
    entry.kind,
    entries: remaining,
    latest: latest,
    previous: previous,
  );
}

MeasurementDashboard _buildMeasurementDashboard({
  required String range,
  required String today,
  required List<MeasurementEntry> allEntries,
  double? targetWeightKg,
  double? legacyWeightKg,
  String timeZone = 'Asia/Shanghai',
}) {
  final sorted = [...allEntries]..sort(_compareMeasurementDesc);
  final (latestW, prevW) = _resolveLatestPairForKind(
    MeasurementKind.weight,
    sorted,
  );
  final (latestF, prevF) = _resolveLatestPairForKind(
    MeasurementKind.bodyFat,
    sorted,
  );
  final (latestBp, prevBp) = _resolveLatestPairForKind(
    MeasurementKind.bloodPressure,
    sorted,
  );

  final days = _measurementRangeDays(range);
  final cutoff = days == null ? null : BizDate.shift(today, -(days - 1));
  final visible = cutoff == null
      ? sorted
      : sorted.where((e) => e.date.compareTo(cutoff) >= 0).toList();

  return MeasurementDashboard(
    range: range,
    entries: visible,
    latestWeight: latestW,
    latestBodyFat: latestF,
    latestBloodPressure: latestBp,
    previousWeight: prevW,
    previousBodyFat: prevF,
    previousBloodPressure: prevBp,
    targetWeightKg: targetWeightKg,
    legacyWeightKg: legacyWeightKg,
    today: today,
    timeZone: timeZone,
  );
}

extension MeasurementActions on BodyTraceController {
  bool get hasPendingMeasurementDeletion =>
      _pendingMeasurementDelete != null ||
      _pendingMeasurementDeleteFlush != null;

  void _cancelPendingMeasurementDeleteLocal() {
    _pendingMeasurementDeleteTimer?.cancel();
    _pendingMeasurementDeleteTimer = null;
    _pendingMeasurementDelete = null;
    _pendingMeasurementCreate = null;
  }

  void _emitMeasurementNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    _data = _data.copyWith(
      measurementNotice: MeasurementNotice(
        id: ++_measurementNoticeId,
        message: message,
        isError: isError,
      ),
    );
  }

  Future<void> setMeasurementRange(String range) async {
    const allowed = {'7', '30', '90', 'all'};
    if (!allowed.contains(range) || !_data.isAuthenticated || _clearingRecords) {
      return;
    }
    if (range == _data.measurementRange &&
        _data.measurements?.range == range &&
        !_data.measurementRangeBusy) {
      return;
    }

    final session = _sessionEpoch;
    final previousRange = _data.measurements?.range ?? _data.measurementRange;
    await flushPendingMeasurementDeletion();
    if (!_currentSession(session) || _clearingRecords) return;

    if (_data.isDemo) {
      final current = _data.measurements;
      _data = _data.copyWith(
        measurementRange: range,
        measurementRangeBusy: false,
        measurements: current == null
            ? null
            : _buildMeasurementDashboard(
                range: range,
                today: current.today.isNotEmpty ? current.today : _data.today,
                allEntries: _demoMeasurements,
                targetWeightKg: _data.profile.targetWeightKg,
                legacyWeightKg: current.legacyWeightKg,
                timeZone: current.timeZone,
              ),
      );
      return;
    }

    final load = ++_measurementRangeLoad;
    _data = _data.copyWith(measurementRange: range, measurementRangeBusy: true);
    try {
      final fresh = await _repo.getMeasurements(range: range);
      if (!_currentSession(session) || load != _measurementRangeLoad) return;
      _data = _data.copyWith(
        measurements: fresh,
        measurementRange: range,
        measurementRangeBusy: false,
        today: fresh.today.isNotEmpty ? fresh.today : _data.today,
      );
      unawaited(_persistSnapshot());
    } catch (_) {
      if (_currentSession(session) && load == _measurementRangeLoad) {
        _data = _data.copyWith(
          measurementRange: previousRange,
          measurementRangeBusy: false,
        );
      }
      rethrow;
    }
  }

  Future<MeasurementEntry> recordMeasurement(
    MeasurementWritePayload payload, {
    String? requestId,
  }) async {
    if (!_data.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (_clearingRecords || _data.measurementWriteBusy) {
      throw const ApiException(message: '正在保存，请稍候再试。');
    }
    if (BizDate.isFuture(payload.date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能记录未来日期的身体指标。');
    }

    final session = _sessionEpoch;
    final fingerprint = payload.idempotencyFingerprint;
    final explicitId = requestId?.trim();
    final effectiveRequestId = (explicitId != null && explicitId.isNotEmpty)
        ? explicitId
        : (_pendingMeasurementCreate != null &&
              _pendingMeasurementCreate!.fingerprint == fingerprint)
        ? _pendingMeasurementCreate!.requestId
        : _uuid.v4();

    _data = _data.copyWith(measurementWriteBusy: true);
    try {
      await flushPendingMeasurementDeletion();
      if (!_currentSession(session) || _clearingRecords) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }

      if (_data.isDemo) {
        _pendingMeasurementCreate = null;
        final current = _data.measurements;
        final newEntry = MeasurementEntry(
          id: _uuid.v4(),
          kind: payload.kind,
          date: payload.date,
          time: payload.time,
          value: payload.value,
          systolic: payload.systolic,
          diastolic: payload.diastolic,
          period: payload.period,
          note: payload.note,
          version: 1,
          createdAt: DateTime.now().toUtc().toIso8601String(),
        );
        _demoMeasurements.insert(0, newEntry);
        final rebuilt = _buildMeasurementDashboard(
          range: _data.measurementRange,
          today: current != null && current.today.isNotEmpty
              ? current.today
              : _data.today,
          allEntries: _demoMeasurements,
          targetWeightKg: _data.profile.targetWeightKg,
          legacyWeightKg: current?.legacyWeightKg,
          timeZone: current?.timeZone ?? 'Asia/Shanghai',
        );
        final nextProfile = payload.kind == MeasurementKind.weight
            ? _data.profile.copyWith(
                weightKg: rebuilt.latestWeight?.numericValue,
              )
            : _data.profile;
        _data = _data.copyWith(measurements: rebuilt, profile: nextProfile);
        return newEntry;
      }

      _pendingMeasurementCreate = (
        fingerprint: fingerprint,
        requestId: effectiveRequestId,
      );
      final MeasurementEntry saved;
      try {
        saved = await _repo.createMeasurement(
          payload: payload,
          requestId: effectiveRequestId,
        );
      } on ApiException catch (error) {
        final status = error.statusCode;
        if (status != null && status != 408 && status < 500) {
          if (_pendingMeasurementCreate?.requestId == effectiveRequestId) {
            _pendingMeasurementCreate = null;
          }
        }
        rethrow;
      }

      if (_pendingMeasurementCreate?.requestId == effectiveRequestId) {
        _pendingMeasurementCreate = null;
      }
      if (!_currentSession(session)) return saved;

      // Apply committed entry immediately so post-write refresh failure never
      // tricks the user into duplicating the measurement.
      _applyCommittedMeasurementUpsert(saved);
      await _reconcileAfterMeasurementMutation(
        session: session,
        affectsWeightProfile: payload.kind == MeasurementKind.weight,
        failureNotice: '记录已保存，面板刷新失败，请下拉刷新。',
      );
      return saved;
    } finally {
      if (_currentSession(session)) {
        _data = _data.copyWith(measurementWriteBusy: false);
      }
    }
  }

  Future<MeasurementEntry> updateMeasurement({
    required MeasurementEntry existing,
    required MeasurementWritePayload payload,
  }) async {
    if (!_data.isAuthenticated) {
      throw const ApiException(message: '请先登录。');
    }
    if (payload.kind != existing.kind) {
      throw const ApiException(message: '修改记录时不能切换指标类型。');
    }
    if (_clearingRecords || _data.measurementWriteBusy) {
      throw const ApiException(message: '正在保存，请稍候再试。');
    }
    if (BizDate.isFuture(payload.date, referenceToday: _data.today)) {
      throw const ApiException(message: '不能将记录改到未来日期。');
    }

    final session = _sessionEpoch;
    _data = _data.copyWith(measurementWriteBusy: true);
    try {
      await flushPendingMeasurementDeletion();
      if (!_currentSession(session) || _clearingRecords) {
        throw const ApiException(message: '会话已变更，请重新操作。');
      }

      if (_data.isDemo) {
        final idx = _demoMeasurements.indexWhere((e) => e.id == existing.id);
        if (idx < 0) {
          throw const ApiException(statusCode: 404, message: '该记录已不存在。');
        }
        final updated = existing.copyWith(
          date: payload.date,
          time: payload.time,
          value: payload.value,
          systolic: payload.systolic,
          diastolic: payload.diastolic,
          period: payload.period,
          note: payload.note,
          version: existing.version + 1,
        );
        _demoMeasurements[idx] = updated;
        final current = _data.measurements;
        final rebuilt = _buildMeasurementDashboard(
          range: _data.measurementRange,
          today: current != null && current.today.isNotEmpty
              ? current.today
              : _data.today,
          allEntries: _demoMeasurements,
          targetWeightKg: _data.profile.targetWeightKg,
          legacyWeightKg: current?.legacyWeightKg,
          timeZone: current?.timeZone ?? 'Asia/Shanghai',
        );
        final nextProfile = payload.kind == MeasurementKind.weight
            ? _data.profile.copyWith(
                weightKg: rebuilt.latestWeight?.numericValue,
              )
            : _data.profile;
        _data = _data.copyWith(measurements: rebuilt, profile: nextProfile);
        return updated;
      }

      final MeasurementEntry updated;
      try {
        updated = await _repo.updateMeasurement(
          id: existing.id,
          version: existing.version,
          payload: payload,
        );
      } on ApiException catch (error) {
        if (error.isConflict && _currentSession(session)) {
          try {
            final fresh = await _repo.getMeasurements(
              range: _data.measurementRange,
            );
            if (_currentSession(session)) {
              _data = _data.copyWith(measurements: fresh);
            }
          } catch (_) {
            // Keep conflict guidance even if refresh fails.
          }
          throw const ApiException(
            statusCode: 409,
            message: '这条记录刚被更新，已为你刷新最新数据，请重试。',
          );
        }
        rethrow;
      }

      if (!_currentSession(session)) return updated;
      _applyCommittedMeasurementUpsert(updated);
      await _reconcileAfterMeasurementMutation(
        session: session,
        affectsWeightProfile: payload.kind == MeasurementKind.weight,
        failureNotice: '记录已更新，面板刷新失败，请下拉刷新。',
      );
      return updated;
    } finally {
      if (_currentSession(session)) {
        _data = _data.copyWith(measurementWriteBusy: false);
      }
    }
  }

  void _applyCommittedMeasurementUpsert(MeasurementEntry entry) {
    final current = _data.measurements;
    if (current == null) return;
    final merged = _mergeMeasurementUpsert(
      current,
      entry,
      fallbackToday: _data.today,
    );
    final nextProfile = entry.kind == MeasurementKind.weight
        ? _data.profile.copyWith(weightKg: merged.latestWeight?.numericValue)
        : _data.profile;
    _data = _data.copyWith(measurements: merged, profile: nextProfile);
  }

  Future<void> _reconcileAfterMeasurementMutation({
    required int session,
    required bool affectsWeightProfile,
    required String failureNotice,
  }) async {
    try {
      final fresh = await _repo.getMeasurements(range: _data.measurementRange);
      if (!_currentSession(session)) return;
      final nextProfile = affectsWeightProfile
          ? await _repo.getProfile()
          : _data.profile;
      if (!_currentSession(session)) return;
      _data = _data.copyWith(
        measurements: fresh,
        profile: nextProfile,
        today: fresh.today.isNotEmpty ? fresh.today : _data.today,
      );
      unawaited(_persistSnapshot());
    } catch (_) {
      if (_currentSession(session)) {
        _emitMeasurementNotice(failureNotice);
      }
    }
  }

  /// Optimistically removes a measurement entry and opens an undo window before
  /// dispatching `DELETE /api/v1/measurements/:id`.
  bool stageDeleteMeasurement(MeasurementEntry entry) {
    if (!_data.isAuthenticated ||
        _clearingRecords ||
        _data.measurementWriteBusy) {
      return false;
    }
    final current = _data.measurements;
    if (current == null || !current.entries.any((e) => e.id == entry.id)) {
      return false;
    }

    if (_pendingMeasurementDelete != null) {
      unawaited(flushPendingMeasurementDeletion());
    }

    final snapshot = _data.measurements!;
    final previousLatest = snapshot.latestFor(entry.kind);
    final previousPrevious = snapshot.previousFor(entry.kind);

    final MeasurementDashboard nextDashboard;
    if (_data.isDemo) {
      _demoMeasurements.removeWhere((e) => e.id == entry.id);
      nextDashboard = _buildMeasurementDashboard(
        range: _data.measurementRange,
        today: snapshot.today.isNotEmpty ? snapshot.today : _data.today,
        allEntries: _demoMeasurements,
        targetWeightKg: _data.profile.targetWeightKg,
        legacyWeightKg: snapshot.legacyWeightKg,
        timeZone: snapshot.timeZone,
      );
    } else {
      nextDashboard = _mergeMeasurementRemove(snapshot, entry);
    }

    final nextProfile = entry.kind == MeasurementKind.weight
        ? _data.profile.copyWith(
            weightKg: nextDashboard.latestWeight?.numericValue,
          )
        : _data.profile;

    final pending = PendingMeasurementDeletion(
      entry: entry,
      token: ++_pendingMeasurementDeleteToken,
      previousLatest: previousLatest,
      previousPrevious: previousPrevious,
    );
    _pendingMeasurementDelete = pending;
    _data = _data.copyWith(
      measurements: nextDashboard,
      profile: nextProfile,
      pendingMeasurementDeletion: pending,
    );
    _pendingMeasurementDeleteTimer?.cancel();
    _pendingMeasurementDeleteTimer = Timer(mealDeleteUndoWindow, () {
      unawaited(flushPendingMeasurementDeletion());
    });
    return true;
  }

  /// Cancels the pending delayed deletion and restores the entry losslessly
  /// without clobbering concurrent profile or measurement updates.
  void undoPendingMeasurementDeletion() {
    final pending = _pendingMeasurementDelete;
    if (pending == null) return;
    _cancelPendingMeasurementDeleteLocal();
    _restoreMeasurementLocally(pending);
    _data = _data.copyWith(pendingMeasurementDeletion: null);
  }

  void _restoreMeasurementLocally(PendingMeasurementDeletion pending) {
    if (_data.isDemo) {
      if (!_demoMeasurements.any((e) => e.id == pending.entry.id)) {
        _demoMeasurements.add(pending.entry);
        _demoMeasurements.sort(_compareMeasurementDesc);
      }
      final current = _data.measurements;
      if (current == null) return;
      final rebuilt = _buildMeasurementDashboard(
        range: _data.measurementRange,
        today: current.today.isNotEmpty ? current.today : _data.today,
        allEntries: _demoMeasurements,
        targetWeightKg: _data.profile.targetWeightKg,
        legacyWeightKg: current.legacyWeightKg,
        timeZone: current.timeZone,
      );
      final nextProfile = pending.entry.kind == MeasurementKind.weight
          ? _data.profile.copyWith(weightKg: rebuilt.latestWeight?.numericValue)
          : _data.profile;
      _data = _data.copyWith(measurements: rebuilt, profile: nextProfile);
      return;
    }

    final current = _data.measurements;
    if (current == null) return;
    final merged = _mergeMeasurementUpsert(
      current,
      pending.entry,
      fallbackToday: _data.today,
      extraCandidateA: pending.previousLatest,
      extraCandidateB: pending.previousPrevious,
    );
    final nextProfile = pending.entry.kind == MeasurementKind.weight
        ? _data.profile.copyWith(weightKg: merged.latestWeight?.numericValue)
        : _data.profile;
    _data = _data.copyWith(measurements: merged, profile: nextProfile);
  }

  /// Immediately dispatches any staged measurement deletion and awaits in-flight commits.
  Future<void> flushPendingMeasurementDeletion() {
    final pending = _pendingMeasurementDelete;
    if (pending != null) {
      _cancelPendingMeasurementDeleteLocal();
      if (mounted) {
        _data = _data.copyWith(pendingMeasurementDeletion: null);
      }
      if (!_data.isDemo) {
        final session = _sessionEpoch;
        final previous = _pendingMeasurementDeleteFlush ?? Future<void>.value();
        final next = previous
            .catchError((Object _) {})
            .then((_) => _commitPendingMeasurementDeletion(pending, session));
        _pendingMeasurementDeleteFlush = next;
        unawaited(
          next.whenComplete(() {
            if (identical(_pendingMeasurementDeleteFlush, next)) {
              _pendingMeasurementDeleteFlush = null;
            }
          }),
        );
        return next;
      }
    }
    return _pendingMeasurementDeleteFlush ?? Future<void>.value();
  }

  Future<void> _commitPendingMeasurementDeletion(
    PendingMeasurementDeletion pending,
    int session,
  ) async {
    if (!_currentSession(session)) return;
    try {
      await _repo.deleteMeasurement(
        id: pending.entry.id,
        version: pending.entry.version,
      );
    } on ApiException catch (error) {
      if (!error.isNotFound) {
        _rollbackFailedMeasurementDeletion(pending, session, error.message);
        return;
      }
    } catch (_) {
      _rollbackFailedMeasurementDeletion(pending, session, null);
      return;
    }

    if (!_currentSession(session)) return;
    if (_pendingMeasurementDelete == null) {
      try {
        final fresh = await _repo.getMeasurements(
          range: _data.measurementRange,
        );
        if (!_currentSession(session) || _pendingMeasurementDelete != null) {
          return;
        }
        final nextProfile = pending.entry.kind == MeasurementKind.weight
            ? await _repo.getProfile()
            : _data.profile;
        if (!_currentSession(session) || _pendingMeasurementDelete != null) {
          return;
        }
        _data = _data.copyWith(measurements: fresh, profile: nextProfile);
        unawaited(_persistSnapshot());
      } catch (_) {
        // Optimistic deletion succeeded on server; refresh will reconcile next.
      }
    }
  }

  void _rollbackFailedMeasurementDeletion(
    PendingMeasurementDeletion pending,
    int session,
    String? detail,
  ) {
    if (!_currentSession(session)) return;
    // Merge only the failed entry back into current state so another pending
    // or committed deletion is never resurrected.
    _restoreMeasurementLocally(pending);
    _emitMeasurementNotice(
      detail != null && detail.isNotEmpty
          ? '删除失败：$detail'
          : '删除${pending.entry.kind.label}记录失败，已为你恢复。',
      isError: true,
    );
  }

  Future<void> deleteMeasurement(MeasurementEntry entry) async {
    if (!_data.isAuthenticated) return;
    if (_clearingRecords || _data.measurementWriteBusy) {
      throw const ApiException(message: '正在同步，请稍候再试。');
    }
    final session = _sessionEpoch;
    _data = _data.copyWith(measurementWriteBusy: true);
    try {
      await flushPendingMeasurementDeletion();
      if (!_currentSession(session) || _clearingRecords) return;

      if (_data.isDemo) {
        final current = _data.measurements;
        if (current == null) return;
        _demoMeasurements.removeWhere((e) => e.id == entry.id);
        final rebuilt = _buildMeasurementDashboard(
          range: _data.measurementRange,
          today: current.today.isNotEmpty ? current.today : _data.today,
          allEntries: _demoMeasurements,
          targetWeightKg: _data.profile.targetWeightKg,
          legacyWeightKg: current.legacyWeightKg,
          timeZone: current.timeZone,
        );
        final nextProfile = entry.kind == MeasurementKind.weight
            ? _data.profile.copyWith(
                weightKg: rebuilt.latestWeight?.numericValue,
              )
            : _data.profile;
        _data = _data.copyWith(measurements: rebuilt, profile: nextProfile);
        return;
      }

      await _repo.deleteMeasurement(id: entry.id, version: entry.version);
      if (!_currentSession(session)) return;
      final current = _data.measurements;
      if (current != null) {
        final removed = _mergeMeasurementRemove(current, entry);
        final nextProfile = entry.kind == MeasurementKind.weight
            ? _data.profile.copyWith(
                weightKg: removed.latestWeight?.numericValue,
              )
            : _data.profile;
        _data = _data.copyWith(measurements: removed, profile: nextProfile);
      }
      await _reconcileAfterMeasurementMutation(
        session: session,
        affectsWeightProfile: entry.kind == MeasurementKind.weight,
        failureNotice: '记录已删除，面板刷新失败，请下拉刷新。',
      );
    } finally {
      if (_currentSession(session)) {
        _data = _data.copyWith(measurementWriteBusy: false);
      }
    }
  }
}
