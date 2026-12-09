/// 餐照批量上传、崩溃后待核对原图恢复（Pending Recovery）、幂等 `requestId` 查重与餐照删除动作。
///
/// 上传前先将全部 JPEG 原图与预抠贴纸落入本机 `pending` 区域，确保进程中断或弱网超时后
/// 可通过 `requestId` 先查后传安全恢复，绝不静默丢图或产生孤儿文件。
part of 'app_state.dart';

/// 餐照待传恢复、批量上传、重试对账与幂等删除扩展动作。
extension MealPhotoActions on BodyTraceController {
  /// 登录或冷启动恢复时扫描本机未决待传原图索引（不自动后台补传，交由用户手动核对重试）。
  Future<List<PendingMealPhoto>> _recoverPendingMealPhotos(
    String baseUrl,
    String userId,
  ) async {
    final owner = _scopedPhotoOwner(baseUrl, AppSessionMode.live, userId);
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

  /// 取消指定餐次槽位正在进行的餐照上传或删除等待。
  void cancelMealPhotoUploads(MealPhotoSlot slot) {
    if (_currentDay(slot._session, slot._day) &&
        slot._generation == _photoGeneration) {
      _photoRuns[slot._key]?.cancel();
    }
  }

  /// 为指定餐次槽位申请独占照片任务锁并更新 `activePhotoSlots`。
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

  /// 释放指定餐次槽位的照片任务锁并从 `activePhotoSlots` 移除。
  void _endPhotoRun(MealPhotoSlot slot, CancelToken token) {
    token.cancel();
    if (mounted && identical(_photoRuns[slot._key], token)) {
      _photoRuns.remove(slot._key);
      _data = _data.copyWith(activePhotoSlots: _photoRuns.keys.toSet());
    }
  }

  /// 更新或清除单条待核对餐照 [item] 的状态提示文案（传 `null` 表示移出待核对列表）。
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

  /// 放弃并彻底删除指定餐次槽位下所有未确认的本机待传原图。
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

  /// 上传新选择的餐照草稿批次。
  Future<MealPhotoBatchResult> uploadMealPhotos(
    MealPhotoSlot slot,
    List<MealPhotoDraft> drafts,
  ) => _uploadPhotoBatch(slot, drafts);

  /// 使用最新视图槽位代数重试该餐次下所有待核对餐照。
  Future<MealPhotoBatchResult> retryMealPhotos(MealPhotoSlot slot) =>
      _uploadPhotoBatch(slot, null);

  /// 批量上传或重试核心流程：先全量落盘待传原图，再逐张执行先查后传、绑定贴纸与刷新摘要。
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
        // 发起首次网络请求前先将本批所有合法 JPEG 落盘，防止后台进程被系统回收导致后续原图丢失。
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
      // 若页面中途关闭取消了尚未发出的剩余草稿，清理未进入 pending 列表的磁盘临时文件。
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

  /// 删除已确定不再需要重试的本机待传原图文件。
  Future<void> _releasePendingFile(PendingMealPhoto item) => _queuePhotoCache(
    () => _stickerCache.deletePending(item.slot.owner, item._fileKey),
  ).catchError((Object _) {});

  /// 上传确认成功后将预生成的贴纸 PNG 绑定至正式服务端 `photoId` 并删除待传原图。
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

  /// 解析单张待传照片：先按 `requestId` 查询服务端是否已入账，未入账再执行上传并在超时后二次查重。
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
    // 一旦即将发出 POST，本地取消等待已无法撤回远端落库，因此先标记为待核对。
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

  /// 在本地当日摘要中增删单张餐照并按 `position` 重新排序。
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

  /// 餐照增删完成后刷新当日摘要以同步最新餐次 `version` 与完整签名 URL。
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

  /// 幂等删除远端餐照：遭遇 408/5xx 时自动重试第二次 `DELETE`（404 视为已成功删除）。
  Future<void> _deletePhotoOnServer(
    String photoId,
    MealPhotoSlot slot,
    CancelToken token,
  ) async {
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

  /// 删除指定餐照并清理后台贴纸自愈队列与本机贴纸缓存。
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
