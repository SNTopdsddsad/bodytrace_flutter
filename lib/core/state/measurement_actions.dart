/// 身体指标（体重、体脂率、血压）时间窗口切换、新增记录、版本冲突修改与面板归并计算。
///
/// 严格保证 `kind` 字段互斥、写入携带幂等 UUID `requestId`、修改携带 `version`，
/// 且血压趋势前后对比仅匹配同一测量时段（如晨间对晨间）。
part of 'app_state.dart';

/// 按业务日期、测量时间、创建时间与记录 ID 降序排列身体指标条目。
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

/// 将指标查询范围标识（`'7'` / `'30'` / `'90'` / `'all'`）转换为天数上限。
int? _measurementRangeDays(String range) => switch (range) {
  '7' => 7,
  '30' => 30,
  '90' => 90,
  _ => null,
};

/// 判断业务日期 [date] 是否落在以 [today] 为终点的 [range] 时间窗口内。
bool _isDateWithinRange(String date, String range, String today) {
  final days = _measurementRangeDays(range);
  if (days == null) return true;
  final cutoff = BizDate.shift(today, -(days - 1));
  return date.compareTo(cutoff) >= 0;
}

/// 从候选集合中提取指定指标类型 [kind] 的最新值与上一条可对比值（血压强制匹配同测量时段）。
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

/// 仅替换指定指标类型 [kind] 的 `latest` / `previous` 与条目列表，保持其余指标摘要不变。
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

/// 将新增、修改或撤销恢复的单条指标无损合入当前面板，不覆盖其他指标类型的并发更新。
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

/// 从面板中乐观移除单条记录，同时保留窗口外已缓存的 `latest` / `previous` 候选防止闪烁 `--`。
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

/// 基于全量记录列表 [allEntries] 与查询范围 [range] 重新构建身体指标仪表盘（供演示模式使用）。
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

/// 身体指标时间窗口切换、新增与修改扩展动作。
extension MeasurementActions on BodyTraceController {
  /// 切换身体指标趋势图时间窗口（`'7'` / `'30'` / `'90'` / `'all'`），失败时回滚先前周期。
  Future<void> setMeasurementRange(String range) async {
    const allowed = {'7', '30', '90', 'all'};
    if (!allowed.contains(range) ||
        !_data.isAuthenticated ||
        _clearingRecords) {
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

  /// 新增单条身体指标记录：相同载荷指纹在弱网重试期间自动复用幂等 `requestId`。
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
    // 若上次同指纹请求因超时/5xx 结果未知，重试时复用原 requestId 保障服务端幂等去重。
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
        // 明确客户端 4xx 校验拒绝（非 408 超时）时清除挂起 requestId。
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

      // 写入确认后立即合入本地面板，防止后续对账 GET 偶发失败误导用户重复点击保存。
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

  /// 修改已有身体指标记录（禁止跨指标类型切换，携带 `version` 检测 409 并发冲突）。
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
            // 刷新失败仍正常抛出冲突提示引导用户重试。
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

  /// 将服务端已确认落库的身体指标条目立即合入当前仪表盘与档案派生体重。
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

  /// 在指标增删改提交后重新拉取服务端仪表盘（体重变更时同步拉取个人档案）并更新离线快照。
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
}
