part of 'app_state.dart';

class PendingSupplementCreate {
  PendingSupplementCreate(this.requestId, this.original);
  final String requestId;
  final SupplementCreatePayload original;
}

bool _supplementOutcomeUnknown(ApiException error) {
  final status = error.statusCode;
  return status == null || status == 408 || status >= 500;
}

extension SupplementLibraryActions on BodyTraceController {
  PendingSupplementCreate? get pendingSupplementCreate => _pendingCreate;

  SupplementDashboard _demoSupplementDashboard(
    String date,
    String today,
    List<SupplementItem> items,
  ) {
    final all = _demoIntakes.values, dates = windowDates(today, 30);
    final window = all
        .where(
          (e) =>
              e.date.compareTo(dates.first) >= 0 &&
              e.date.compareTo(today) <= 0,
        )
        .toList();
    final recent = <SupplementRecentDay>[];
    for (final day in dates.skip(15)) {
      final records = window.where((e) => e.date == day).toList();
      final slots = {
        for (final item in items)
          if (plannedOnDate(item, day))
            for (final s in item.schedule) (item.id, s.slot),
      };
      recent.add(
        SupplementRecentDay(
          date: day,
          planned: slots.length,
          completed: slots.intersection({
            for (final e in records) (e.supplementId ?? '', e.slot),
          }).length,
          taken: records.length,
        ),
      );
    }
    return SupplementDashboard(
      date: date,
      today: today,
      supplements: items,
      intakes: all.where((e) => e.date == date).toList(),
      windowIntakes: window,
      recentDays: recent,
    );
  }

  Future<void> _libraryWrite(
    Future<({String id, SupplementItem? item})> Function(int epoch) write, {
    Future<Map<String, SupplementIntake>> Function(
      int epoch,
      SupplementItem? saved,
    )?
    afterWrite,
  }) async {
    if (!_data.isAuthenticated ||
        _clearingRecords ||
        _activeSupplementWrite != null) {
      throw const ApiException(message: '请等待当前操作完成。');
    }
    final epoch = _sessionEpoch, op = Object();
    _activeSupplementWrite = op;
    _data = _data.copyWith(supplementWriteBusy: true);
    try {
      final result = await write(epoch);
      if (!_currentSession(epoch)) return;
      final migrated = afterWrite == null
          ? const <String, SupplementIntake>{}
          : await afterWrite(epoch, result.item);
      if (!_currentSession(epoch)) return;
      final dash = _data.supplements,
          date = _data.selectedDate,
          day = _dateEpoch;
      if (result.item?.isActive != true) {
        _pendingAsNeeded.removeWhere((key, _) => key.$2 == result.id);
        _supplementRequestIds.removeWhere(
          (key, _) =>
              key is (String, SupplementSlot, String, double) &&
              key.$3 == result.id,
        );
      }
      if (result.item == null) _uncertainSupplementFields.remove(result.id);
      if (dash != null) {
        final items = [
          for (final s in dash.supplements)
            if (s.id != result.id) s else if (result.item != null) result.item!,
          if (result.item != null &&
              !dash.supplements.any((s) => s.id == result.id))
            result.item!,
        ];
        if (_data.isDemo) {
          if (result.item == null) {
            for (final e
                in _demoIntakes.values
                    .where((e) => e.supplementId == result.id)
                    .toList()) {
              _demoIntakes[e.id] = SupplementIntake(
                id: e.id,
                date: e.date,
                slot: e.slot,
                takenTime: e.takenTime,
                name: e.name,
                quantity: e.quantity,
                unit: e.unit,
                spec: e.spec,
                note: e.note,
                isAdhoc: e.isAdhoc,
                version: e.version,
              );
            }
          }
          _data = _data.copyWith(
            supplements: _demoSupplementDashboard(date, dash.today, items),
          );
          return;
        }
        _data = _data.copyWith(
          supplements: SupplementDashboard(
            date: dash.date,
            today: dash.today,
            timeZone: dash.timeZone,
            supplements: items,
            intakes: [
              for (final e in dash.intakes) migrated[e.id] ?? e,
            ],
            windowIntakes: [
              for (final e in dash.windowIntakes) migrated[e.id] ?? e,
            ],
            recentDays: dash.recentDays,
          ),
        );
      }
      try {
        final fresh = await _repo.getSupplements(date);
        if (_currentDay(epoch, day)) {
          _data = _data.copyWith(supplements: fresh);
          unawaited(_persistSnapshot(supplementsOverride: fresh));
        }
      } on ApiException {
        if (_currentDay(epoch, day)) {
          _data = _data.copyWith(errorMessage: '补剂修改已保存，面板刷新失败，请下拉刷新。');
        }
      }
    } on ApiException catch (e) {
      if (_currentSession(epoch) &&
          (e.statusCode == 404 || e.statusCode == 409)) {
        await refreshAll();
      }
      rethrow;
    } finally {
      if (_currentSession(epoch) && identical(_activeSupplementWrite, op)) {
        _activeSupplementWrite = null;
        _data = _data.copyWith(supplementWriteBusy: false);
      }
    }
  }

  Future<void> createSupplement(
    SupplementCreatePayload desired,
  ) => _libraryWrite((epoch) async {
    desired.toJson();
    final attempt = _pendingCreate ??= PendingSupplementCreate(
      _repo.newRequestId(),
      desired,
    );
    SupplementItem saved;
    try {
      saved = _data.isDemo
          ? SupplementItem.fromJson({
              ...attempt.original.toJson(),
              'id': attempt.requestId,
              'startDate': _data.today,
            })
          : await _repo.createSupplement(attempt.original, attempt.requestId);
    } on ApiException catch (e) {
      if (_currentSession(epoch) && !_supplementOutcomeUnknown(e)) {
        _pendingCreate = null;
      }
      rethrow;
    }
    if (!_currentSession(epoch)) throw const ApiException(message: '账号已切换。');
    saved = await _saveSupplementEdits(
      epoch,
      saved,
      desired,
      desired.changesFrom(attempt.original).keys,
    );
    if (_currentSession(epoch)) _pendingCreate = null;
    return (id: saved.id, item: saved);
  });

  Future<SupplementItem> _patchSupplement(
    SupplementItem item,
    Map<String, dynamic> changes,
  ) async {
    if (!_data.isDemo) return _repo.updateSupplement(item.id, changes);
    final current = _data.supplements!.supplements.firstWhere(
      (s) => s.id == item.id,
    );
    return SupplementItem.fromJson({
      ...SupplementCreatePayload.fromItem(current).toJson(),
      ...changes,
      'id': current.id,
      'startDate': current.startDate,
    });
  }

  Future<void> updateSupplement(
    SupplementItem item,
    SupplementCreatePayload edited, {
    List<({SupplementIntake intake, SupplementSlot targetSlot})>
        migrateIntakes =
        const [],
  }) async {
    final fields = edited
        .changesFrom(SupplementCreatePayload.fromItem(item))
        .keys;
    if (fields.isEmpty &&
        !_uncertainSupplementFields.containsKey(item.id) &&
        migrateIntakes.isEmpty) {
      return;
    }
    String? migrationWarning;
    await _libraryWrite(
      (epoch) async {
        var current = item;
        if (_uncertainSupplementFields.containsKey(item.id)) {
          final dash = await _repo.getSupplements(_data.selectedDate);
          if (!_currentSession(epoch)) {
            throw const ApiException(message: '账号已切换。');
          }
          current = dash.supplements.firstWhere(
            (s) => s.id == item.id,
            orElse: () => throw const ApiException(
              statusCode: 404,
              message: '这项补剂已删除。',
            ),
          );
        }
        return (
          id: item.id,
          item: await _saveSupplementEdits(epoch, current, edited, fields),
        );
      },
      afterWrite: migrateIntakes.isEmpty
          ? null
          : (epoch, _) async {
              final updated = <String, SupplementIntake>{};
              for (final m in migrateIntakes) {
                if (!_currentSession(epoch)) return updated;
                final entry = m.intake;
                if (entry.slot == m.targetSlot) continue;
                if (_data.isDemo) {
                  final existing = _demoIntakes[entry.id];
                  if (existing != null) {
                    final next = SupplementIntake(
                      id: existing.id,
                      supplementId: existing.supplementId,
                      date: existing.date,
                      slot: m.targetSlot,
                      takenTime: existing.takenTime,
                      name: existing.name,
                      quantity: existing.quantity,
                      unit: existing.unit,
                      spec: existing.spec,
                      note: existing.note,
                      isAdhoc: existing.isAdhoc,
                      version: existing.version + 1,
                    );
                    _demoIntakes[entry.id] = next;
                    updated[entry.id] = next;
                  }
                  continue;
                }
                try {
                  final next = await _repo.updateSupplementIntake(
                    id: entry.id,
                    version: entry.version,
                    date: entry.date,
                    slot: m.targetSlot,
                    quantity: entry.quantity,
                    takenTime: entry.takenTime,
                    note: entry.note,
                  );
                  updated[entry.id] = next;
                } on ApiException {
                  migrationWarning = '补剂计划已保存，但部分今日打卡时段未能自动迁移，请下拉刷新核对。';
                }
              }
              return updated;
            },
    );
    if (migrationWarning != null) {
      _data = _data.copyWith(errorMessage: migrationWarning);
    }
  }

  Future<SupplementItem> _saveSupplementEdits(
    int epoch,
    SupplementItem current,
    SupplementCreatePayload desired,
    Iterable<String> editedFields,
  ) async {
    // A lost PATCH may already have changed fields the user has since reverted.
    final fields = {
      ...editedFields,
      ...?_uncertainSupplementFields[current.id],
    };
    final changes = desired.changesFrom(
      SupplementCreatePayload.fromItem(current),
    )..removeWhere((key, _) => !fields.contains(key));
    try {
      final saved = changes.isEmpty
          ? current
          : await _patchSupplement(current, changes);
      if (_currentSession(epoch)) _uncertainSupplementFields.remove(current.id);
      return saved;
    } on ApiException catch (error) {
      if (_currentSession(epoch) && _supplementOutcomeUnknown(error)) {
        (_uncertainSupplementFields[current.id] ??= {}).addAll(changes.keys);
      }
      rethrow;
    }
  }

  Future<void> setSupplementPaused(SupplementItem item, bool paused) =>
      _libraryWrite(
        (_) async => (
          id: item.id,
          item: await _patchSupplement(item, {
            'status': paused ? 'paused' : 'active',
          }),
        ),
      );
  Future<void> deleteSupplement(SupplementItem item) =>
      _libraryWrite((_) async {
        if (!_data.isDemo) await _repo.deleteSupplement(item.id);
        return (id: item.id, item: null);
      });

  bool hasPendingAsNeeded(String id, String date) =>
      _pendingAsNeeded.containsKey((date, id));

  Future<void> recordAsNeeded(
    SupplementItem item,
    String date, {
    bool retry = false,
  }) {
    if (!item.isActive || item.mode != SupplementMode.asNeeded) {
      throw const ApiException(message: '请选择启用的按需补剂。');
    }
    final key = (date, item.id), epoch = _sessionEpoch;
    return _writeSupplementDay(date, [], (_) async {
      final pending = _pendingAsNeeded[key];
      if (retry && pending == null) return [];
      if (!retry && pending != null) {
        throw const ApiException(message: '请先重试上次服用记录。');
      }
      final attempt =
          pending ??
          (requestId: _repo.newRequestId(), quantity: item.defaultQuantity);
      try {
        const slot = SupplementSlot.anytime;
        final entry = _data.isDemo
            ? _demoCheckIn(
                attempt.requestId,
                date,
                slot,
                item,
                attempt.quantity,
              )
            : await _repo.recordSupplementIntake(
                requestId: attempt.requestId,
                supplementId: item.id,
                date: date,
                slot: slot,
                quantity: attempt.quantity,
              );
        if (_currentSession(epoch)) _pendingAsNeeded.remove(key);
        return [entry];
      } on ApiException catch (error) {
        if (_currentSession(epoch)) {
          if (_supplementOutcomeUnknown(error)) {
            _pendingAsNeeded[key] = attempt;
          } else {
            _pendingAsNeeded.remove(key);
          }
        }
        rethrow;
      }
    });
  }

  Future<void> undoSupplementIntake(SupplementIntake entry) =>
      _writeSupplementDay(entry.date, [], (_) async {
        if (!_data.isDemo) {
          await _repo.deleteSupplementIntake(
            id: entry.id,
            version: entry.version,
          );
        }
        return [];
      }, removed: entry);
}
