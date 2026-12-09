part of 'app_state.dart';

final mealStickerProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, id) {
      ref.watch(
        bodyTraceControllerProvider.select(
          (state) => (state.baseUrl, state.user?.id, state.photoGeneration),
        ),
      );
      final controller = ref.watch(bodyTraceControllerProvider.notifier);
      final writes = controller._stickerWrites.stream.listen((photoId) {
        if (photoId == id) ref.invalidateSelf();
      });
      ref.onDispose(writes.cancel);
      return controller.readMealSticker(id);
    });

class MealPhotoSlot {
  const MealPhotoSlot._(
    this.date,
    this.mealType,
    this.owner,
    this._session,
    this._day,
    this._generation,
  );
  final String date;
  final MealType mealType;
  final String owner;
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
  PendingPhotoKey get _fileKey =>
      (requestId: requestId, date: slot.date, mealType: slot.mealType);
}

class MealPhotoBatchResult {
  const MealPhotoBatchResult(this.saved, [this.message]);
  final int saved;
  final String? message;
}

extension MealPhotoActions on BodyTraceController {
  String _scopedPhotoOwner(String baseUrl, AppSessionMode mode, String id) =>
      '${Uri.parse(baseUrl).origin}|${mode.name}|$id';

  String? get photoOwner {
    final id = _data.user?.id;
    if (id == null || !_data.isAuthenticated) return null;
    return _scopedPhotoOwner(_data.baseUrl, _data.mode, id);
  }

  MealPhotoSlot capturePhotoSlot(MealType mealType) {
    final owner = photoOwner;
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
      slot.owner == photoOwner &&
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
    _stickerRegenQueue.clear();
    _failedStickerRegenIds.clear();
    _inFlightStickerRegen.clear();
  }

  @visibleForTesting
  Set<String> get failedStickerRegenerationIds =>
      Set<String>.unmodifiable(_failedStickerRegenIds);

  /// Enqueues background single-concurrency sticker regeneration for [photo]
  /// when local sticker cache is missing (e.g. after device switch or relogin).
  void enqueueStickerRegeneration(MealPhoto photo) {
    if (!mounted ||
        kIsWeb ||
        photoOwner == null ||
        _clearingRecords ||
        _data.photoClearing ||
        photo.id.isEmpty ||
        photo.date != _data.selectedDate) {
      return;
    }
    if (_failedStickerRegenIds.contains(photo.id) ||
        (_inFlightStickerRegen[photo.id]?.dateEpoch == _dateEpoch) ||
        _stickerRegenQueue.containsKey(photo.id)) {
      return;
    }
    final localBytes = _data.demoPhotoBytes[photo.id];
    if (localBytes == null &&
        photo.thumbUrl.trim().isEmpty &&
        photo.url.trim().isEmpty) {
      // Offline snapshot strips signed URLs; wait until live URLs arrive.
      return;
    }
    _stickerRegenQueue[photo.id] = photo;
    if (!_stickerRegenDraining) {
      unawaited(_drainStickerRegenQueue());
    }
  }

  Future<void> _drainStickerRegenQueue() async {
    if (_stickerRegenDraining) return;
    _stickerRegenDraining = true;
    try {
      while (mounted && _stickerRegenQueue.isNotEmpty) {
        final nextId = _stickerRegenQueue.keys.first;
        final photo = _stickerRegenQueue.remove(nextId);
        if (photo == null) continue;
        if (photoOwner == null ||
            _clearingRecords ||
            _data.photoClearing ||
            _failedStickerRegenIds.contains(photo.id)) {
          continue;
        }
        if (photo.date != _data.selectedDate) {
          // User switched away from this date; leave eligible for later visits.
          continue;
        }
        final cached = await readMealSticker(photo.id);
        if (cached != null) continue;
        await regenerateMealSticker(photo, preferThumbnail: true);
      }
    } finally {
      _stickerRegenDraining = false;
    }
  }

  /// Regenerates and caches a missing die-cut sticker PNG for [photo].
  /// Shares in-flight work if background healing is already processing [photo].
  Future<Uint8List?> regenerateMealSticker(
    MealPhoto photo, {
    Uint8List? localJpeg,
    bool preferThumbnail = false,
  }) {
    if (kIsWeb || photoOwner == null || photo.id.isEmpty) {
      return Future<Uint8List?>.value();
    }
    final existing = _inFlightStickerRegen[photo.id];
    if (existing != null && existing.dateEpoch == _dateEpoch) {
      return existing.task;
    }
    final slot = capturePhotoSlot(photo.mealType);
    if (slot.date != photo.date) return Future<Uint8List?>.value();

    final epoch = _dateEpoch;
    late final Future<Uint8List?> task;
    task = _runStickerRegeneration(
      photo,
      slot,
      localJpeg: localJpeg ?? _data.demoPhotoBytes[photo.id],
      preferThumbnail: preferThumbnail,
    ).whenComplete(() {
      if (identical(_inFlightStickerRegen[photo.id]?.task, task)) {
        _inFlightStickerRegen.remove(photo.id);
      }
    });
    _inFlightStickerRegen[photo.id] = (dateEpoch: epoch, task: task);
    return task;
  }

  Future<Uint8List?> _runStickerRegeneration(
    MealPhoto photo,
    MealPhotoSlot slot, {
    Uint8List? localJpeg,
    required bool preferThumbnail,
  }) async {
    final attempt = await downloadAndCutoutSticker(
      photo: photo,
      baseUrl: _data.baseUrl,
      isStillCurrent: () => isPhotoSlotCurrent(slot),
      localJpeg: localJpeg,
      preferThumbnail: preferThumbnail,
      debugMode: _debugHttpStickerRegenOverride ?? kDebugMode,
      cutout: _stickerCutout,
      fetcher: _stickerSourceFetcher,
    );
    if (!isPhotoSlotCurrent(slot)) return null;
    if (attempt.status == StickerRegenerationStatus.ok &&
        attempt.pngBytes != null) {
      _failedStickerRegenIds.remove(photo.id);
      final saved = await saveRegeneratedSticker(
        photo,
        slot,
        attempt.pngBytes!,
      );
      return saved ? attempt.pngBytes : null;
    }
    if (attempt.isPermanentFailure) {
      _failedStickerRegenIds.add(photo.id);
    }
    return null;
  }

  void _endPhotoSession() {
    final owner = photoOwner;
    _invalidatePhotoWork();
    if (owner != null) {
      unawaited(
        _queuePhotoCache(
          () => _stickerCache.clearUser(owner),
        ).catchError((Object _) {}),
      );
    }
  }

  Future<List<PendingMealPhoto>> _recoverPendingMealPhotos(
    String baseUrl,
    String userId,
  ) async {
    final owner = _scopedPhotoOwner(baseUrl, AppSessionMode.live, userId);
    // Restore the index before opening this account's journal. Only a manual
    // retry may GET the original ID or send the recovered JPEG.
    final files = await _queuePhotoCache(
      () => _stickerCache.listPending(owner),
    ).catchError((Object _) => <PendingPhotoKey>[]);
    return [
      for (final file in files)
        PendingMealPhoto._(
          MealPhotoSlot._(
            file.date,
            file.mealType,
            owner,
            _sessionEpoch,
            _dateEpoch,
            _photoGeneration,
          ),
          file.requestId,
          null,
          '上次上传尚未确认，请核对餐照。',
        ),
    ];
  }

  void cancelMealPhotoUploads(MealPhotoSlot slot) {
    if (_currentDay(slot._session, slot._day) &&
        slot._generation == _photoGeneration) {
      _photoRuns[slot._key]?.cancel();
    }
  }

  CancelToken? _beginPhotoRun(MealPhotoSlot slot) {
    if (!isPhotoSlotCurrent(slot) ||
        _data.mealClearBusy ||
        _photoRuns.containsKey(slot._key)) {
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
    final owner = photoOwner;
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
      await _writeMealSticker(slot, photo.id, png);
      return stillVisible();
    });
  }

  Future<void> _writeMealSticker(
    MealPhotoSlot slot,
    String photoId,
    Uint8List png,
  ) async {
    await _stickerCache.writeSticker(slot.owner, photoId, png);
    if (_currentSession(slot._session) &&
        slot._generation == _photoGeneration) {
      _stickerWrites.add(photoId);
    }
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
          () => _stickerCache.deletePending(slot.owner, item._fileKey),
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
    final items = <PendingMealPhoto>[];
    var next = 0;
    try {
      final retry = _data.pendingPhotosFor(slot.date, slot.mealType);
      final capacity = _data.remainingPhotoCapacity(slot.date, slot.mealType);
      if (drafts != null && retry.isNotEmpty) {
        return const MealPhotoBatchResult(0, '请先核对或放弃上次上传。');
      }
      if (drafts != null && drafts.length > capacity) {
        message = '这一餐还可以添加 $capacity 张照片。';
      }
      if (drafts == null) {
        // A manual retry after returning to this date owns a fresh view epoch.
        for (final item in retry) {
          items.add(
            PendingMealPhoto._(
              slot,
              item.requestId,
              item._sticker,
              item.message,
            ),
          );
        }
      } else {
        // Save every accepted JPEG before the first network call. Android may stop
        // the process while an earlier photo in this batch is still uploading.
        for (final draft in drafts.take(capacity)) {
          if (!_runningPhoto(slot, token)) break;
          if (draft.jpeg.isEmpty || draft.jpeg.length > 8 * 1024 * 1024) {
            message = '餐照必须为 1 B 至 8 MiB。';
            continue;
          }
          final item = PendingMealPhoto._(
            slot,
            draft.requestId,
            draft.stickerPng,
            '请核对餐照。',
          );
          try {
            await _queuePhotoCache(
              () => _stickerCache.writePending(
                slot.owner,
                item._fileKey,
                draft.jpeg,
                sticker: draft.stickerPng,
              ),
            );
            items.add(item);
          } catch (_) {
            message = '无法保存待传餐照，请重新选择。';
          }
        }
      }
      for (; next < items.length && _runningPhoto(slot, token); next++) {
        final item = items[next];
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
        }
      }
      if (refresh && _runningPhoto(slot, token) && !_data.isDemo) {
        await _refreshPhotoSummary(slot, token);
      }
      return MealPhotoBatchResult(saved, message);
    } finally {
      // Closing the page cancels the unsent part of a batch. A POST already
      // dispatched keeps its original JPEG until reconciled by the user.
      if (drafts != null &&
          next < items.length &&
          _currentSession(slot._session) &&
          _photoGeneration == slot._generation) {
        final pendingIds = _data.pendingPhotos.map((p) => p.requestId).toSet();
        for (final item in items.skip(next)) {
          if (!pendingIds.contains(item.requestId)) {
            await _releasePendingFile(item);
          }
        }
      }
      _endPhotoRun(slot, token);
    }
  }

  Future<void> _releasePendingFile(PendingMealPhoto item) => _queuePhotoCache(
    () => _stickerCache.deletePending(item.slot.owner, item._fileKey),
  ).catchError((Object _) {});

  Future<void> _bindPhotoSticker(PendingMealPhoto item, String photoId) {
    final slot = item.slot;
    return _queuePhotoCache(() async {
      if (!_currentSession(slot._session) ||
          slot._generation != _photoGeneration) {
        return;
      }
      try {
        final png =
            item._sticker ??
            await _stickerCache.readPendingSticker(slot.owner, item._fileKey);
        if (png != null) await _writeMealSticker(slot, photoId, png);
      } finally {
        await _stickerCache.deletePending(slot.owner, item._fileKey);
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
      () => _stickerCache.readPending(slot.owner, item._fileKey),
    ).catchError((Object _) => null);
    if (!_runningPhoto(slot, token)) {
      throw const ApiException(message: '已停止等待餐照。');
    }
    if (_data.remainingPhotoCapacity(slot.date, slot.mealType) == 0) {
      throw const ApiException(message: '当前没有可用名额，请刷新餐次后再核对。');
    }
    if (bytes == null) throw const ApiException(message: '待传文件不可用，请先核对或放弃此项。');
    if (_data.isDemo) {
      late int width;
      late int height;
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (w, h) {
          width = w;
          height = h;
          return const ui.TargetImageSize(width: 1);
        },
      );
      codec.dispose();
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
        width: width,
        height: height,
        position: position,
      );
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
            version: _data.isDemo ? _demoMealVersion(const [], [saved]) : null,
          ),
        for (final group in current.byMeal)
          if (group.mealType != slot.mealType)
            group
          else
            () {
              final nextPhotos = [
                ...group.photos.where((p) => p.id != id),
                ?saved,
              ]..sort((a, b) => a.position.compareTo(b.position));
              return MealGroup(
                mealType: group.mealType,
                label: group.label,
                entries: group.entries,
                photos: nextPhotos,
                version: _data.isDemo
                    ? _demoMealVersion(group.entries, nextPhotos)
                    : null,
              );
            }(),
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
        unawaited(_persistSnapshot(summaryOverride: summary));
      }
    } catch (_) {
      if (_runningPhoto(slot, token) && _dateEpoch == day) {
        _data = _data.copyWith(errorMessage: '餐照列表刷新失败，请下拉刷新。');
      }
    }
  }

  Future<void> _deletePhotoOnServer(
    String photoId,
    MealPhotoSlot slot,
    CancelToken token,
  ) async {
    // DELETE is idempotent. A second DELETE can confirm a lost response even
    // when the summary omits a photo because its signed URL is unavailable.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _repo.deleteMealPhoto(photoId, cancelToken: token);
        return;
      } on ApiException catch (error) {
        if (!_runningPhoto(slot, token) || error.isNotFound) return;
        final status = error.statusCode;
        if (status != null && status < 500 && status != 408) rethrow;
      }
    }
    throw const ApiException(message: '餐照删除结果待核对，请重试删除。');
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
        await _deletePhotoOnServer(photo.id, slot, token);
      }
      if (!_runningPhoto(slot, token)) return;
      _stickerRegenQueue.remove(photo.id);
      _failedStickerRegenIds.remove(photo.id);
      _applyPhotoChange(slot, photo.id, null);
      if (_data.isDemo) {
        _data = _data.copyWith(
          demoPhotoBytes: {..._data.demoPhotoBytes}..remove(photo.id),
        );
      }
      try {
        await _queuePhotoCache(
          () => _stickerCache.deleteSticker(slot.owner, photo.id),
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
