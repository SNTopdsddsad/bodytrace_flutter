/// 餐照槽位与待传模型定义、写实白边贴纸 Provider 及单并发后台贴纸自愈重生队列。
///
/// 当跨设备登录或清理缓存导致本地缺失透明抠图贴纸 PNG 时，通过单并发队列
/// [enqueueStickerRegeneration] 下载缩略图/原图并在端侧完成白边贴纸抠图与回写。
part of 'app_state.dart';

/// 按照片 ID 异步读取本机白边贴纸 PNG 字节；当后台自愈写入完成时通过流事件自动刷新。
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

/// 绑定特定会话代数、日期代数与照片代数的餐次照片操作槽位标识。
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

/// 待上传单张餐照草稿：包含压缩后的 JPEG 原图字节、可选预生成白边贴纸 PNG 及幂等 `requestId`。
class MealPhotoDraft {
  MealPhotoDraft({required this.jpeg, this.stickerPng})
    : requestId = const Uuid().v4();

  final String requestId;
  final Uint8List jpeg;
  final Uint8List? stickerPng;
}

/// 尚未确认上传结果的本地暂存餐照条目，用于向用户展示核对/重试/放弃入口。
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

/// 单批餐照上传或重试的执行汇总结果。
class MealPhotoBatchResult {
  const MealPhotoBatchResult(this.saved, [this.message]);

  /// 本批确认入账的照片张数。
  final int saved;

  /// 面向用户展示的附加提示或失败原因。
  final String? message;
}

/// 餐照贴纸缓存读写与后台单并发自愈重生队列扩展动作。
extension MealStickerQueueActions on BodyTraceController {
  /// 构造包含服务端 Origin、会话模式与用户 ID 的贴纸存储隔离作用域键。
  String _scopedPhotoOwner(String baseUrl, AppSessionMode mode, String id) =>
      '${Uri.parse(baseUrl).origin}|${mode.name}|$id';

  /// 当前已认证会话对应的餐照贴纸缓存所有者标识；未登录时返回 `null`。
  String? get photoOwner {
    final id = _data.user?.id;
    if (id == null || !_data.isAuthenticated) return null;
    return _scopedPhotoOwner(_data.baseUrl, _data.mode, id);
  }

  /// 捕获绑定当前会话代数、日期代数与贴纸代数的餐次槽位句柄。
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

  /// 校验指定餐次槽位句柄 [slot] 是否仍属于当前活跃账号、当前日期与当前照片代数。
  bool isPhotoSlotCurrent(MealPhotoSlot slot) =>
      _currentDay(slot._session, slot._day) &&
      slot._generation == _photoGeneration &&
      !_clearingRecords &&
      slot.owner == photoOwner &&
      slot.date == _data.selectedDate;

  /// 判断槽位 [slot] 关联的上传/删除任务 [token] 是否仍处于有效运行态。
  bool _runningPhoto(MealPhotoSlot slot, CancelToken token) =>
      !token.isCancelled &&
      isPhotoSlotCurrent(slot) &&
      identical(_photoRuns[slot._key], token);

  /// 将贴纸与待传原图磁盘操作排入单向串行队列，避免并发文件读写竞争。
  Future<T> _queuePhotoCache<T>(Future<T> Function() operation) {
    final result = _photoCacheQueue.then((_) => operation());
    _photoCacheQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  /// 递增照片代数、取消全部在途上传/删除请求并清空后台贴纸自愈队列。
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

  /// 供测试断言读取当前会话内已被标记为永久抠图失败的照片 ID 集合。
  @visibleForTesting
  Set<String> get failedStickerRegenerationIds =>
      Set<String>.unmodifiable(_failedStickerRegenIds);

  /// 将缺失本地贴纸缓存的 [photo] 推入单并发后台自愈队列（离线快照无签名 URL 时跳过）。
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
      // 离线快照已剥离临时签名链接，待在线同步拿到真实链接后再触发自愈。
      return;
    }
    _stickerRegenQueue[photo.id] = photo;
    if (!_stickerRegenDraining) {
      unawaited(_drainStickerRegenQueue());
    }
  }

  /// 单并发顺序消费贴纸自愈队列，防止多张高清餐照同时解码与推理峰值撑爆内存。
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
          // 用户已切走日期：跳过本次消费，保留日后重新切回该日时再次入队的资格。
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

  /// 为指定 [photo] 重新生成并落盘白边贴纸 PNG；若同日期已有在途任务则直接复用同一 Future。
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

  /// 执行餐照字节获取与端侧主体白边抠图，成功后写入本机贴纸缓存，永久失败则记入黑名单。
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

  /// 结束当前账号的照片会话并异步清除该作用域下的本机贴纸缓存。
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

  /// 从本机缓存队列读取指定 [photoId] 的白边贴纸 PNG 字节。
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

  /// 校验目标照片仍在当前可见餐次后，将重新生成的白边贴纸 PNG 写入缓存并广播刷新。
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

  /// 落盘贴纸 PNG 并在照片代数未失效时向 [mealStickerProvider] 广播更新事件。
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
}
