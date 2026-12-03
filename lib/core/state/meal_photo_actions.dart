part of 'app_state.dart';

class MealPhotoSlot {
  const MealPhotoSlot._(
    this.date,
    this.mealType,
    this._owner,
    this._session,
    this._day,
    this._generation,
  );
  final String date;
  final MealType mealType;
  final String _owner;
  final int _session;
  final int _day;
  final int _generation;
  (String, MealType) get _key => (date, mealType);
}

class MealPhotoDraft {
  MealPhotoDraft({required this.jpeg, this.stickerPng})
    : requestId = const Uuid().v4();
  final String requestId;
  final Uint8List jpeg;
  final Uint8List? stickerPng;
}

class PendingMealPhoto {
  const PendingMealPhoto._(
    this.slot,
    this.requestId,
    this._sticker,
    this.message,
  );
  final MealPhotoSlot slot;
  final String requestId;
  final Uint8List? _sticker;
  final String message;
}

class MealPhotoBatchResult {
  const MealPhotoBatchResult(this.saved, [this.message]);
  final int saved;
  final String? message;
}

extension MealPhotoActions on BodyTraceController {
  String? get _photoOwner {
    final id = _data.user?.id;
    if (id == null || !_data.isAuthenticated) return null;
    return '${Uri.parse(_data.baseUrl).origin}|${_data.mode.name}|$id';
  }

  MealPhotoSlot capturePhotoSlot(MealType mealType) {
    final owner = _photoOwner;
    if (owner == null) throw const ApiException(message: '请先登录。');
    return MealPhotoSlot._(
      _data.selectedDate,
      mealType,
      owner,
      _sessionEpoch,
      _dateEpoch,
      _photoGeneration,
    );
  }

  bool isPhotoSlotCurrent(MealPhotoSlot slot) =>
      _currentDay(slot._session, slot._day) &&
      slot._generation == _photoGeneration &&
      !_clearingRecords &&
      slot._owner == _photoOwner &&
      slot.date == _data.selectedDate;

  bool _runningPhoto(MealPhotoSlot slot, CancelToken token) =>
      !token.isCancelled &&
      isPhotoSlotCurrent(slot) &&
      identical(_photoRuns[slot._key], token);

  Future<T> _queuePhotoCache<T>(Future<T> Function() operation) {
    final result = _photoCacheQueue.then((_) => operation());
    _photoCacheQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  void _invalidatePhotoWork() {
    _photoGeneration++;
    for (final token in _photoRuns.values) {
      token.cancel();
    }
    _photoRuns.clear();
  }

  void _endPhotoSession() {
    final owner = _photoOwner;
    _invalidatePhotoWork();
    if (owner != null) {
      unawaited(
        _queuePhotoCache(
          () => _stickerCache.clearUser(owner),
        ).catchError((Object _) {}),
      );
    }
  }

  // A restarted app has no in-memory request IDs for the previous process's JPEGs.
  void _removeAbandonedPhotoFiles() {
    final owner = _photoOwner;
    if (owner != null && _photoRuns.isEmpty) {
      unawaited(
        _queuePhotoCache(
          () => _stickerCache.clearPending(owner),
        ).catchError((Object _) {}),
      );
    }
  }

  void cancelMealPhotoUploads(MealPhotoSlot slot) {
    if (_currentDay(slot._session, slot._day) &&
        slot._generation == _photoGeneration) {
      _photoRuns[slot._key]?.cancel();
    }
  }

  CancelToken? _beginPhotoRun(MealPhotoSlot slot) {
    if (!isPhotoSlotCurrent(slot) || _photoRuns.containsKey(slot._key)) {
      return null;
    }
    final token = CancelToken();
    _photoRuns[slot._key] = token;
    _data = _data.copyWith(activePhotoSlots: _photoRuns.keys.toSet());
    return token;
  }

  void _endPhotoRun(MealPhotoSlot slot, CancelToken token) {
    token.cancel();
    if (mounted && identical(_photoRuns[slot._key], token)) {
      _photoRuns.remove(slot._key);
      _data = _data.copyWith(activePhotoSlots: _photoRuns.keys.toSet());
    }
  }

  Future<Uint8List?> readMealSticker(String photoId) async {
    final owner = _photoOwner;
    final generation = _photoGeneration;
    if (owner == null) return null;
    try {
      final bytes = await _queuePhotoCache(
        () => _stickerCache.readSticker(owner, photoId),
      );
      return mounted && generation == _photoGeneration ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> saveRegeneratedSticker(
    MealPhoto photo,
    MealPhotoSlot slot,
    Uint8List png,
  ) async {
    bool stillVisible() =>
        isPhotoSlotCurrent(slot) &&
        slot.date == photo.date &&
        slot.mealType == photo.mealType &&
        _data.summary?.date == slot.date &&
        _data.summary!.byMeal.any(
          (group) =>
              group.mealType == slot.mealType &&
              group.photos.any((entry) => entry.id == photo.id),
        );
    if (!stillVisible() || png.isEmpty) return false;
    return _queuePhotoCache(() async {
      if (!stillVisible()) return false;
      await _stickerCache.writeSticker(slot._owner, photo.id, png);
      return stillVisible();
    });
  }

  void _setPending(PendingMealPhoto item, String? message) {
    _data = _data.copyWith(
      pendingPhotos: [
        for (final previous in _data.pendingPhotos)
          if (previous.requestId != item.requestId) previous,
        if (message != null)
          PendingMealPhoto._(item.slot, item.requestId, item._sticker, message),
      ],
    );
  }

  Future<void> discardPendingMealPhotos(MealPhotoSlot slot) async {
    if (!isPhotoSlotCurrent(slot) || _photoRuns.containsKey(slot._key)) return;
    final items = _data.pendingPhotosFor(slot.date, slot.mealType);
    _data = _data.copyWith(
      pendingPhotos: _data.pendingPhotos
          .where((p) => p.slot._key != slot._key)
          .toList(),
    );
    await Future.wait([
      for (final item in items)
        _queuePhotoCache(
          () => _stickerCache.deletePending(slot._owner, item.requestId),
        ),
    ]);
  }

  Future<MealPhotoBatchResult> uploadMealPhotos(
    MealPhotoSlot slot,
    List<MealPhotoDraft> drafts,
  ) => _uploadPhotoBatch(slot, drafts);
  Future<MealPhotoBatchResult> retryMealPhotos(MealPhotoSlot slot) =>
      _uploadPhotoBatch(slot, null);

  Future<MealPhotoBatchResult> _uploadPhotoBatch(
    MealPhotoSlot slot,
    List<MealPhotoDraft>? drafts,
  ) async {
    if (BizDate.isFuture(slot.date, referenceToday: _data.today)) {
      return const MealPhotoBatchResult(0, '不能上传未来日期的照片。');
    }
    final token = _beginPhotoRun(slot);
    if (token == null) return const MealPhotoBatchResult(0, '照片任务或日期已变更。');
    var saved = 0;
    String? message;
    var refresh = false;
    try {
      final retry = _data.pendingPhotosFor(slot.date, slot.mealType);
      final capacity = _data.remainingPhotoCapacity(slot.date, slot.mealType);
      if (drafts != null && retry.isNotEmpty) {
        return const MealPhotoBatchResult(0, '请先核对或放弃上次上传。');
      }
      if (drafts != null && drafts.length > capacity) {
        message = '这一餐还可以添加 $capacity 张照片。';
      }
      final count = drafts == null
          ? retry.length
          : drafts.length.clamp(0, capacity);
      for (var i = 0; i < count && _runningPhoto(slot, token); i++) {
        final draft = drafts?[i];
        // A manual retry after returning to this date owns a fresh view epoch.
        final item = draft == null
            ? PendingMealPhoto._(
                slot,
                retry[i].requestId,
                retry[i]._sticker,
                retry[i].message,
              )
            : PendingMealPhoto._(
                slot,
                draft.requestId,
                draft.stickerPng,
                '请核对餐照。',
              );
        if (draft != null) {
          if (draft.jpeg.isEmpty || draft.jpeg.length > 8 * 1024 * 1024) {
            message = '餐照必须为 1 B 至 8 MiB。';
            continue;
          }
          try {
            await _queuePhotoCache(
              () => _stickerCache.writePending(
                slot._owner,
                item.requestId,
                draft.jpeg,
              ),
            );
          } catch (_) {
            message = '无法保存待传餐照，请重新选择。';
            continue;
          }
          if (!_runningPhoto(slot, token)) {
            await _releasePendingFile(item);
            break;
          }
        }
        try {
          final photo = await _resolveMealPhoto(item, token);
          if (!_runningPhoto(slot, token)) break;
          _setPending(item, null);
          _applyPhotoChange(slot, photo.id, photo);
          saved++;
          refresh = true;
          try {
            await _bindPhotoSticker(item, photo.id);
          } catch (_) {
            message = '餐照已上传，本地贴纸缓存未就绪。';
          }
        } catch (error) {
          if (!_runningPhoto(slot, token)) break;
          message = _err(error);
          final status = error is ApiException ? error.statusCode : null;
          if (status != null &&
              status >= 400 &&
              status < 500 &&
              status != 408) {
            _setPending(item, null);
            await _releasePendingFile(item);
            refresh = true;
            if (status == 401 || (status == 400 && message.contains('最多'))) {
              break;
            }
          } else {
            _setPending(item, message);
          }
        } finally {
          // A cancelled first lookup never sent a photo. Discard only its JPEG.
          if (draft != null && !_runningPhoto(slot, token) &&
              _currentSession(slot._session) && _photoGeneration == slot._generation &&
              !_data.pendingPhotos.any((p) => p.requestId == item.requestId)) {
            await _releasePendingFile(item);
          }
        }
      }
      if (refresh && _runningPhoto(slot, token) && !_data.isDemo) {
        await _refreshPhotoSummary(slot, token);
      }
      return MealPhotoBatchResult(saved, message);
    } finally {
      _endPhotoRun(slot, token);
    }
  }

  Future<void> _releasePendingFile(PendingMealPhoto item) => _queuePhotoCache(
    () => _stickerCache.deletePending(item.slot._owner, item.requestId),
  ).catchError((Object _) {});

  Future<void> _bindPhotoSticker(PendingMealPhoto item, String photoId) {
    final slot = item.slot;
    return _queuePhotoCache(() async {
      if (!_currentSession(slot._session) ||
          slot._generation != _photoGeneration) {
        return;
      }
      try {
        if (item._sticker != null) {
          await _stickerCache.writeSticker(slot._owner, photoId, item._sticker);
        }
      } finally {
        await _stickerCache.deletePending(slot._owner, item.requestId);
      }
    });
  }

  Future<MealPhoto> _resolveMealPhoto(
    PendingMealPhoto item,
    CancelToken token,
  ) async {
    final slot = item.slot;
    if (!_runningPhoto(slot, token)) {
      throw const ApiException(message: '已停止等待餐照。');
    }
    Future<MealPhoto?> lookup() async {
      final photo = await _repo.checkMealPhotoByRequestId(
        item.requestId,
        cancelToken: token,
      );
      if (photo != null &&
          (photo.date != slot.date || photo.mealType != slot.mealType)) {
        throw const ApiException(
          statusCode: 409,
          message: '上传编号已属于其他餐次，请重新选图。',
        );
      }
      return photo;
    }

    if (!_data.isDemo) {
      final existing = await lookup();
      if (existing != null) return existing;
    }
    if (!_runningPhoto(slot, token)) {
      throw const ApiException(message: '已停止等待餐照。');
    }
    final bytes = await _queuePhotoCache(
      () => _stickerCache.readPending(slot._owner, item.requestId),
    ).catchError((Object _) => null);
    if (!_runningPhoto(slot, token)) {
      throw const ApiException(message: '已停止等待餐照。');
    }
    if (_data.remainingPhotoCapacity(slot.date, slot.mealType) == 0) {
      throw const ApiException(message: '当前没有可用名额，请刷新餐次后再核对。');
    }
    if (bytes == null) throw const ApiException(message: '待传文件不可用，请先核对或放弃此项。');
    if (_data.isDemo) {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (!_runningPhoto(slot, token)) {
            throw const ApiException(message: '已停止等待餐照。');
          }
          final id = _uuid.v4();
          final photos =
              _data.summary!.byMeal
                  .where((g) => g.mealType == slot.mealType)
                  .firstOrNull
                  ?.photos ??
              [];
          final position = photos.fold<int>(
            0,
            (next, p) => p.position >= next ? p.position + 1 : next,
          );
          _data = _data.copyWith(
            demoPhotoBytes: {..._data.demoPhotoBytes, id: bytes},
          );
          return MealPhoto(
            id: id,
            date: slot.date,
            mealType: slot.mealType,
            url: '',
            thumbUrl: '',
            width: descriptor.width,
            height: descriptor.height,
            position: position,
          );
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    }
    // From this point, cancelling local waiting cannot recall a server write.
    _setPending(item, '餐照上传结果待核对。');
    if (!_runningPhoto(slot, token)) {
      throw const ApiException(message: '已停止等待餐照。');
    }
    try {
      final photo = await _repo.uploadMealPhoto(
        date: slot.date,
        mealType: slot.mealType,
        requestId: item.requestId,
        bytes: bytes,
        filename: 'meal.jpg',
        cancelToken: token,
      );
      if (photo.date != slot.date || photo.mealType != slot.mealType) {
        throw const ApiException(message: '餐照返回餐次不符，需要核对。');
      }
      return photo;
    } catch (error) {
      if (!_runningPhoto(slot, token)) rethrow;
      if (error is ApiException &&
          (error.statusCode != null &&
                  error.statusCode! < 500 &&
                  error.statusCode != 408 ||
              error.statusCode == 503 && error.message == '照片功能尚未配置')) {
        rethrow;
      }
      final confirmed = await lookup();
      if (confirmed != null) return confirmed;
      throw const ApiException(message: '餐照上传结果待核对，可稍后重试。');
    }
  }

  void _applyPhotoChange(MealPhotoSlot slot, String id, MealPhoto? saved) {
    _mealWriteRevision++;
    final current = _data.summary;
    if (current == null || current.date != slot.date) return;
    final summary = DailySummary(
      date: current.date,
      totals: current.totals,
      goals: current.goals,
      goalSource: current.goalSource,
      byMeal: [
        if (saved != null &&
            current.byMeal.every((group) => group.mealType != slot.mealType))
          MealGroup(
            mealType: slot.mealType,
            label: slot.mealType.label,
            entries: const [],
            photos: [saved],
          ),
        for (final group in current.byMeal)
          if (group.mealType != slot.mealType)
            group
          else
            MealGroup(
              mealType: group.mealType,
              label: group.label,
              entries: group.entries,
              photos: ([...group.photos.where((p) => p.id != id), ?saved]
                ..sort((a, b) => a.position.compareTo(b.position))),
            ),
      ],
    );
    _data = _data.copyWith(summary: summary);
    if (_data.isDemo) _demoDays[slot.date] = summary;
  }

  Future<void> _refreshPhotoSummary(
    MealPhotoSlot slot,
    CancelToken token,
  ) async {
    final revision = _mealWriteRevision;
    final day = _dateEpoch;
    try {
      final summary = await _repo.getSummary(slot.date);
      if (summary.date != slot.date) {
        throw const ApiException(message: '餐照列表日期无效。');
      }
      if (_runningPhoto(slot, token) &&
          _dateEpoch == day &&
          revision == _mealWriteRevision) {
        _data = _data.copyWith(summary: summary);
      }
    } catch (_) {
      if (_runningPhoto(slot, token) && _dateEpoch == day) {
        _data = _data.copyWith(errorMessage: '餐照列表刷新失败，请下拉刷新。');
      }
    }
  }

  Future<void> deleteMealPhoto(MealPhoto photo) async {
    final slot = capturePhotoSlot(photo.mealType);
    if (slot.date != photo.date) {
      throw const ApiException(message: '请选择餐照的原日期。');
    }
    final token = _beginPhotoRun(slot);
    if (token == null) throw const ApiException(message: '照片任务进行中，请稍后再试。');
    try {
      if (!_data.isDemo) {
        try {
          await _repo.deleteMealPhoto(photo.id, cancelToken: token);
        } on ApiException catch (error) {
          if (!_runningPhoto(slot, token)) return;
          if (!error.isNotFound) {
            if (error.statusCode == null ||
                error.statusCode == 408 ||
                error.statusCode! >= 500) {
              await _refreshPhotoSummary(slot, token);
              throw const ApiException(message: '餐照删除结果待核对，请刷新后确认。');
            }
            rethrow;
          }
        }
      }
      if (!_runningPhoto(slot, token)) return;
      _applyPhotoChange(slot, photo.id, null);
      if (_data.isDemo) {
        _data = _data.copyWith(
          demoPhotoBytes: {..._data.demoPhotoBytes}..remove(photo.id),
        );
      }
      try {
        await _queuePhotoCache(
          () => _stickerCache.deleteSticker(slot._owner, photo.id),
        );
      } catch (_) {
        if (isPhotoSlotCurrent(slot)) {
          _data = _data.copyWith(errorMessage: '餐照已删除，本地贴纸缓存清理失败。');
        }
      }
      if (_runningPhoto(slot, token) && !_data.isDemo) {
        await _refreshPhotoSummary(slot, token);
      }
    } finally {
      _endPhotoRun(slot, token);
    }
  }
}
