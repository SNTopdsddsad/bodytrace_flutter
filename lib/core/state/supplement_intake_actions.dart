/// 补剂每日打卡动作：单项勾选/取消、按时段批量一键完成与临时（Ad-hoc）补剂记录。
///
/// 针对相同打卡载荷共享幂等 `requestId`（[_supplementRequestIds]），确保单项与批量按钮
/// 在弱网丢包重试时复用同一请求编号，杜绝重复打卡入账。
part of 'app_state.dart';

/// 补剂每日打卡与摄入状态内部实现扩展。
extension SupplementIntakeActions on BodyTraceController {
  /// 重置所有补剂写入互斥锁、未确认字段集合与幂等请求编号缓存。
  void _resetSupplementWrites() {
    _activeSupplementWrite = null;
    _pendingCreate = null;
    _uncertainSupplementFields.clear();
    _clearIntakeRequests();
    if (_data.supplementWriteBusy) {
      _data = _data.copyWith(supplementWriteBusy: false);
    }
  }

  /// 清空单项/批量与按需打卡的未决 `requestId` 映射。
  void _clearIntakeRequests() {
    _supplementRequestIds.clear();
    _pendingAsNeeded.clear();
  }

  /// 串行执行当日补剂打卡写入：分配/复用幂等 `requestId`、更新本地摄入列表并拉取最新面板对账。
  Future<void> _writeSupplementDay(
    String date,
    List<Record> keys,
    Future<List<SupplementIntake>> Function(List<String> ids) send, {
    SupplementIntake? removed,
  }) async {
    if (_clearingRecords ||
        _activeSupplementWrite != null ||
        !_data.isAuthenticated ||
        date != _data.selectedDate ||
        _data.supplements?.date != date ||
        BizDate.isFuture(date, referenceToday: _data.today)) {
      return;
    }
    final session = _sessionEpoch;
    final day = _dateEpoch;
    final operation = Object();
    _activeSupplementWrite = operation;
    _data = _data.copyWith(supplementWriteBusy: true);
    try {
      // 同一 (日期, 时段, 补剂ID, 剂量) 载荷在确认成功前始终复用同一 UUID requestId。
      final ids = [
        for (final key in keys)
          _supplementRequestIds.putIfAbsent(key, _repo.newRequestId),
      ];
      final added = await send(ids);
      if (!_currentSession(session) || _activeSupplementWrite != operation) {
        return;
      }
      for (final key in keys) {
        _supplementRequestIds.remove(key);
      }
      if (removed != null) {
        _supplementRequestIds.remove(
          (date, removed.slot, removed.supplementId, removed.quantity),
        );
      }

      if (_data.isDemo) {
        if (removed != null) _demoIntakes.remove(removed.id);
        for (final entry in added) {
          _demoIntakes[entry.id] = entry;
        }
        _data = _data.copyWith(
          supplements: _demoSupplementDashboard(
            _data.selectedDate,
            _data.today,
            _data.supplements!.supplements,
          ),
        );
        return;
      }
      if (!_currentDay(session, day)) return;
      final current = _data.supplements!;
      final addedIds = added.map((entry) => entry.id).toSet();
      final nextIntakes = [
        for (final entry in current.intakes)
          if (entry.id != removed?.id && !addedIds.contains(entry.id)) entry,
        ...added,
      ];
      _data = _data.copyWith(
        supplements: _withSupplementIntakes(current, nextIntakes),
      );
      if (!_data.isDemo) {
        try {
          final fresh = await _repo.getSupplements(date);
          if (_currentDay(session, day) &&
              _activeSupplementWrite == operation) {
            _data = _data.copyWith(supplements: fresh);
            unawaited(_persistSnapshot(supplementsOverride: fresh));
          }
        } catch (_) {
          if (_currentDay(session, day) &&
              _activeSupplementWrite == operation) {
            throw const ApiException(message: '打卡记录已更新，面板刷新失败，请下拉刷新。');
          }
        }
      }
    } catch (_) {
      if (_currentDay(session, day) && _activeSupplementWrite == operation) {
        rethrow;
      }
    } finally {
      if (mounted && _activeSupplementWrite == operation) {
        _activeSupplementWrite = null;
        _data = _data.copyWith(supplementWriteBusy: false);
      }
    }
  }

  /// 切换单项计划补剂的打卡或撤销状态（撤销时携带服务端 `version` 防止并发冲突）。
  Future<void> _toggleSupplementCheckInImpl({
    String? date,
    required SupplementItem supplement,
    required SupplementSlot slot,
    required double quantity,
    SupplementIntake? existingIntake,
  }) async {
    final targetDate = date ?? _data.selectedDate;
    final intakes = _data.supplements?.intakes ?? const <SupplementIntake>[];
    if (existingIntake == null
        ? intakes.any(
            (entry) => entry.supplementId == supplement.id && entry.slot == slot,
          )
        : !intakes.any((entry) => entry.id == existingIntake.id)) {
      return;
    }
    final keys = [
      if (existingIntake == null) (targetDate, slot, supplement.id, quantity),
    ];
    await _writeSupplementDay(
      targetDate,
      keys,
      (ids) async {
        if (existingIntake != null) {
          if (!_data.isDemo) {
            await _repo.deleteSupplementIntake(
              id: existingIntake.id,
              version: existingIntake.version,
            );
          }
          return [];
        }
        if (_data.isDemo) {
          return [
            _demoCheckIn(ids.single, targetDate, slot, supplement, quantity),
          ];
        }
        return [
          await _repo.recordSupplementIntake(
            requestId: ids.single,
            supplementId: supplement.id,
            date: targetDate,
            slot: slot,
            quantity: quantity,
          ),
        ];
      },
      removed: existingIntake,
    );
  }

  /// 构造演示模式下的补剂打卡记录快照。
  SupplementIntake _demoCheckIn(
    String id,
    String date,
    SupplementSlot slot,
    SupplementItem supplement,
    double quantity,
  ) {
    return SupplementIntake(
      id: id,
      supplementId: supplement.id,
      date: date,
      slot: slot,
      takenTime: '12:30',
      name: supplement.name,
      quantity: quantity,
      unit: supplement.unit,
      spec: supplement.spec,
      version: 1,
    );
  }

  /// 一键批量完成指定时段内所有尚未打卡的候选补剂（按后端批处理上限自动分块发送）。
  Future<void> _completeSlotSupplementsImpl(
    SupplementSlot slot,
    List<(SupplementItem supplement, double quantity)> candidates, {
    String? date,
  }) async {
    final targetDate = date ?? _data.selectedDate;
    final completed = {
      for (final intake
          in _data.supplements?.intakes ?? const <SupplementIntake>[])
        if (intake.slot == slot) intake.supplementId,
    };
    final pendingItems = candidates
        .where((item) => !completed.contains(item.$1.id))
        .toList();
    if (pendingItems.isEmpty) return;
    final keys = [
      for (final (supp, qty) in pendingItems) (targetDate, slot, supp.id, qty),
    ];
    await _writeSupplementDay(targetDate, keys, (ids) async {
      if (_data.isDemo) {
        return [
          for (var i = 0; i < ids.length; i++)
            _demoCheckIn(
              ids[i],
              targetDate,
              slot,
              pendingItems[i].$1,
              pendingItems[i].$2,
            ),
        ];
      }

      final operation = _activeSupplementWrite;
      final items = [
        for (var i = 0; i < ids.length; i++)
          <String, dynamic>{
            'requestId': ids[i],
            'intake': {
              'supplementId': pendingItems[i].$1.id,
              'date': targetDate,
              'slot': slot.apiValue,
              'quantity': pendingItems[i].$2,
              'takenTime': null,
              'note': null,
            },
          },
      ];
      final added = <SupplementIntake>[];
      for (final chunk in BodyTraceRepository.chunkItems(
        items,
        BodyTraceRepository.supplementBatchChunkSize,
      )) {
        if (_activeSupplementWrite != operation) break;
        added.addAll(await _repo.recordSupplementBatch(chunk));
      }
      return added;
    });
  }

  /// 记录单次临时（不在常规补剂库计划内）的补剂摄入。
  Future<void> _recordAdhocSupplementImpl({
    String? date,
    required String name,
    required double quantity,
    required String unit,
    String? spec,
  }) {
    final targetDate = date ?? _data.selectedDate;
    final key = (
      targetDate,
      name.trim(),
      quantity,
      unit.trim(),
      spec?.trim() ?? '',
    );
    return _writeSupplementDay(targetDate, [key], (ids) async {
      if (_data.isDemo) {
        return [
          SupplementIntake(
            id: ids.single,
            date: targetDate,
            slot: SupplementSlot.anytime,
            takenTime: '15:10',
            name: name.trim(),
            quantity: quantity,
            unit: unit.trim(),
            spec: spec?.trim().isEmpty == true ? null : spec?.trim(),
            isAdhoc: true,
            version: 1,
          ),
        ];
      }
      return [
        await _repo.recordAdhocSupplementIntake(
          requestId: ids.single,
          date: targetDate,
          slot: SupplementSlot.anytime,
          name: name,
          quantity: quantity,
          unit: unit,
          spec: spec,
        ),
      ];
    });
  }

  /// 基于更新后的当日摄入记录重算今日计划完成度与近 30 天窗口摄入列表。
  SupplementDashboard _withSupplementIntakes(
    SupplementDashboard current,
    List<SupplementIntake> nextIntakes,
  ) {
    final weekday = BizDate.weekdayMonday0(current.date);
    var planned = 0;
    var completed = 0;
    for (final s in current.supplements) {
      if (s.startDate != null && current.date.compareTo(s.startDate!) < 0) {
        continue;
      }
      if (!s.isScheduledOnWeekday(weekday)) continue;
      for (final item in s.schedule) {
        planned++;
        final done = nextIntakes.any(
          (i) => i.supplementId == s.id && i.slot == item.slot,
        );
        if (done) completed++;
      }
    }
    final nextRecent = [
      for (final day in current.recentDays)
        if (day.date == current.date)
          SupplementRecentDay(
            date: day.date,
            planned: planned,
            completed: completed,
            taken: nextIntakes.length,
          )
        else
          day,
    ];
    return SupplementDashboard(
      date: current.date,
      today: current.today,
      supplements: current.supplements,
      timeZone: current.timeZone,
      intakes: nextIntakes,
      windowIntakes: [
        ...current.windowIntakes.where((i) => i.date != current.date),
        if (current.date.compareTo(BizDate.shift(current.today, -29)) >= 0)
          ...nextIntakes,
      ],
      recentDays: nextRecent,
    );
  }
}
