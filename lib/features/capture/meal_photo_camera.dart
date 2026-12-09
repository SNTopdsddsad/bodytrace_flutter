import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media/meal_gallery.dart';
import '../../core/media/meal_photo_preparer.dart';
import '../../core/models/meal_models.dart';
import '../../core/native/sticker_cutout_service.dart';
import '../../core/state/app_state.dart';
import 'camera_widgets/camera_controls_and_overlays.dart';
import 'camera_widgets/camera_draft_loader.dart';
import 'camera_widgets/camera_viewfinder_card.dart';

export 'camera_widgets/camera_controls_and_overlays.dart';
export 'camera_widgets/camera_draft_loader.dart';
export 'camera_widgets/camera_viewfinder_card.dart';

/// 核心页面 02：一拍即贴餐照相机组件。
///
/// 负责相机硬件生命周期管理（前后台挂起恢复、防竞态代数控制、镜头切换）、
/// 选图草稿状态流转以及餐照批量上传协调；取景框、底部控制区与抠图加载器拆分至 `camera_widgets/`。
class MealPhotoCamera extends ConsumerStatefulWidget {
  const MealPhotoCamera({
    super.key,
    required this.mealType,
    required this.onMealChanged,
    required this.onFinished,
    this.onCompleted,
    this.pickGallery,
    this.recoveredGallery,
    this.preparer = const MealPhotoPreparer(),
    this.cutoutService = const StickerCutoutService(),
  });

  final MealType mealType;
  final ValueChanged<MealType> onMealChanged;
  final void Function(MealPhotoSlot, MealPhotoBatchResult) onFinished;
  final void Function(
    MealPhotoSlot slot,
    MealPhotoBatchResult result,
    MealPhotoDraft? referenceDraft,
    bool estimateWithAi,
  )?
  onCompleted;
  final Future<List<XFile>> Function()? pickGallery;
  final RecoveredMealGallery? recoveredGallery;
  final MealPhotoPreparer preparer;
  final StickerCutoutService cutoutService;

  @override
  ConsumerState<MealPhotoCamera> createState() => _MealPhotoCameraState();
}

class _MealPhotoCameraState extends ConsumerState<MealPhotoCamera>
    with WidgetsBindingObserver {
  late final BodyTraceController _controller;
  late final bool _demo;
  CameraController? _camera;
  List<CameraDescription> _cameras = const [];
  CameraLensDirection _preferredLens = CameraLensDirection.back;
  FlashMode _flashMode = FlashMode.off;
  Offset? _focusPointVisual;
  int _focusSeq = 0, _cameraGeneration = 0, _selection = 0, _previewIndex = 0;
  Timer? _focusTimer;
  bool _cameraReady = false, _cameraDenied = false;
  Future<void> _cameraRelease = Future.value();
  MealPhotoSlot? _slot;
  List<MealPhotoDraft> _drafts = [];
  bool _preparing = false,
      _picking = false,
      _submitting = false,
      _submittingAi = false,
      _original = false;
  String? _error, _quotaNote;

  bool get _usesCamera =>
      !_demo &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get _needsLiveCamera =>
      _usesCamera &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      _drafts.isEmpty &&
      !_preparing &&
      !_submitting;

  bool get _hasMultipleLensDirections =>
      _cameras.map((c) => c.lensDirection).toSet().length > 1;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(bodyTraceControllerProvider.notifier);
    _demo = ref.read(bodyTraceControllerProvider).isDemo;
    WidgetsBinding.instance.addObserver(this);
    if (!_demo && !kIsWeb) unawaited(widget.cutoutService.warmUp());
    // 若存在系统杀后台后恢复的相册选图文件，在首帧直接进入草稿预处理流
    final recovered = widget.recoveredGallery;
    if (recovered != null && recovered.count > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final state = ref.read(bodyTraceControllerProvider);
        if (state.selectedDate != recovered.date ||
            widget.mealType != recovered.mealType) {
          return;
        }
        _select(
          gallery: true,
          remaining: state.remainingPhotoCapacity(
            recovered.date,
            recovered.mealType,
          ),
          recovered: recovered.takeFiles(),
        );
      });
    } else {
      _startCamera();
    }
  }

  /// 启动并初始化相机预览；使用 `_cameraGeneration` 串联异步释放与重入保护。
  Future<void> _startCamera() async {
    if (_camera != null || _cameraDenied || !_needsLiveCamera) return;
    final generation = ++_cameraGeneration;
    await _cameraRelease;
    bool active() =>
        mounted && generation == _cameraGeneration && _needsLiveCamera;
    if (!active()) return;
    try {
      final opened = await openInitializedCamera(
        preferredLens: _preferredLens,
        shouldContinue: active,
        onControllerCreated: (cam) => _camera = cam,
      );
      if (opened == null || !active()) {
        if (generation == _cameraGeneration && _camera != null) _stopCamera();
        return;
      }
      _cameras = opened.$1;
      setState(() {
        _flashMode = FlashMode.off;
        _cameraReady = true;
        _cameraDenied = false;
        _focusPointVisual = null;
      });
    } on CameraException catch (error) {
      if (mounted && generation == _cameraGeneration) {
        final code = error.code.toLowerCase();
        _stopCamera();
        setState(
          () => _cameraDenied =
              code.contains('denied') || code.contains('restricted'),
        );
      }
    } catch (_) {
      if (mounted && generation == _cameraGeneration) {
        _stopCamera();
        setState(() {});
      }
    }
  }

  void _turnOffTorchQuietly() {
    final camera = _camera;
    if (_flashMode != FlashMode.off && camera != null && _cameraReady) {
      _flashMode = FlashMode.off;
      unawaited(camera.setFlashMode(FlashMode.off).catchError((Object _) {}));
    }
  }

  /// 安全释放当前相机控制器并推进代数，阻断在途初始化回调。
  void _stopCamera() {
    _cameraGeneration++;
    _cameraReady = false;
    _flashMode = FlashMode.off;
    _focusTimer?.cancel();
    _focusTimer = null;
    _focusPointVisual = null;
    final camera = _camera;
    _camera = null;
    if (camera != null) {
      _cameraRelease = camera.dispose().catchError((Object _) {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_usesCamera) return;
    if (state == AppLifecycleState.resumed) {
      _startCamera();
    } else {
      // 系统权限弹窗会让应用短暂变为 inactive，保留本次初始化以接收授权结果
      if (state == AppLifecycleState.inactive &&
          _camera != null &&
          !_cameraReady) {
        return;
      }
      if (state == AppLifecycleState.paused) _cameraDenied = false;
      setState(_stopCamera);
    }
  }

  /// 重置选图草稿、取消在途上传并恢复初始状态。
  void _reset() {
    _selection++;
    _focusTimer?.cancel();
    _focusTimer = null;
    _focusPointVisual = null;
    _turnOffTorchQuietly();
    final slot = _slot;
    if (_submitting && slot != null) _controller.cancelMealPhotoUploads(slot);
    _slot = null;
    _drafts = [];
    _picking = _preparing = _submitting = _submittingAi = _original = false;
    _previewIndex = 0;
    _error = _quotaNote = null;
  }

  void _retake() {
    setState(_reset);
    _startCamera();
  }

  void _removeCurrentDraft() {
    if (_submitting || _drafts.length <= 1) return;
    HapticFeedback.selectionClick();
    setState(() {
      final next = [..._drafts]..removeAt(_previewIndex);
      _drafts = next;
      _previewIndex = _previewIndex.clamp(0, next.length - 1);
      _quotaNote = _error = null;
    });
  }

  Future<void> _cycleFlashMode() async {
    final camera = _camera;
    if (camera == null || !_cameraReady) return;
    final next = await cycleRearCameraFlashMode(camera, _flashMode);
    if (next != null && mounted && identical(_camera, camera)) {
      setState(() => _flashMode = next);
    }
  }

  Future<void> _switchCameraLens() async {
    if (!_hasMultipleLensDirections || _preparing || _submitting) return;
    HapticFeedback.selectionClick();
    final current = _camera?.description.lensDirection ?? _preferredLens;
    setState(() {
      _preferredLens = current == CameraLensDirection.back
          ? CameraLensDirection.front
          : CameraLensDirection.back;
      _stopCamera();
    });
    await _startCamera();
  }

  Future<void> _handleViewfinderTap(
    Offset localPosition,
    Size boxSize,
    Size previewLogicalSize,
  ) async {
    final camera = _camera;
    if (camera == null || !_cameraReady || _preparing || _submitting) return;
    final seq = ++_focusSeq;
    setState(
      () => _focusPointVisual = Offset(
        localPosition.dx.clamp(34.0, math.max(34.0, boxSize.width - 34.0)),
        localPosition.dy.clamp(34.0, math.max(34.0, boxSize.height - 34.0)),
      ),
    );
    HapticFeedback.selectionClick();
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted && _focusSeq == seq) setState(() => _focusPointVisual = null);
    });
    await applyCameraTapFocusAndExposure(
      camera: camera,
      isStillActive: () => mounted && identical(_camera, camera),
      localPosition: localPosition,
      boxSize: boxSize,
      previewLogicalSize: previewLogicalSize,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reset();
    _stopCamera();
    super.dispose();
  }

  bool _isCurrent(int selection, MealPhotoSlot slot) =>
      mounted &&
      selection == _selection &&
      _controller.isPhotoSlotCurrent(slot);

  /// 拍摄或从相册选取餐照，按配额上限执行 JPEG 规整与白边贴纸抠图。
  Future<void> _select({
    required bool gallery,
    required int remaining,
    List<XFile>? recovered,
  }) async {
    if (_preparing || _submitting || remaining <= 0) {
      if (recovered != null) await releasePhotoSources(recovered);
      return;
    }
    final slot = _controller.capturePhotoSlot(widget.mealType);
    final selection = ++_selection;
    setState(() {
      _slot = slot;
      _error = _quotaNote = null;
      _preparing = true;
      _picking = gallery && recovered == null;
    });
    try {
      final prepared = await loadAndPrepareMealPhotoDrafts(
        isDemo: _demo,
        gallery: gallery,
        remaining: remaining,
        slot: slot,
        preparer: widget.preparer,
        cutoutService: widget.cutoutService,
        isCurrent: () => _isCurrent(selection, slot),
        onPickingFinished: () {
          if (_isCurrent(selection, slot)) setState(() => _picking = false);
        },
        selectDemoSource: () => selectDemoMealPhotoSource(context),
        pickFromGallery: () =>
            widget.pickGallery?.call() ??
            ref.read(mealGalleryProvider).pick(slot),
        takeCameraPicture: () => _camera!.takePicture(),
        recovered: recovered,
      );
      if (_isCurrent(selection, slot) && !prepared.cancelled) {
        if (prepared.drafts.isNotEmpty) _turnOffTorchQuietly();
        setState(() {
          _drafts = prepared.drafts;
          _previewIndex = 0;
          _quotaNote = prepared.quotaNote;
          _error = prepared.error;
        });
      }
    } finally {
      if (_isCurrent(selection, slot)) {
        setState(() => _preparing = _picking = false);
        _drafts.isNotEmpty ? _stopCamera() : _startCamera();
      }
    }
  }

  /// 批量上传已准备好的餐照草稿，并根据 `estimateWithAi` 决定后续是否跳转看图估卡。
  Future<void> _upload({required bool estimateWithAi}) async {
    final slot = _slot, selection = _selection;
    if (slot == null ||
        !_isCurrent(selection, slot) ||
        _drafts.isEmpty ||
        _submitting) {
      return;
    }
    final referenceDraft = _drafts[_previewIndex.clamp(0, _drafts.length - 1)];
    setState(() {
      _submitting = true;
      _submittingAi = estimateWithAi;
    });
    final (result, uploadErr) = await submitMealPhotoDraftBatch(
      controller: _controller,
      slot: slot,
      drafts: _drafts,
    );
    if (!_isCurrent(selection, slot)) return;
    if (result == null) {
      setState(() {
        _error = uploadErr;
        _submitting = _submittingAi = false;
      });
      return;
    }
    setState(() {
      _submitting = _submittingAi = false;
      _drafts = [];
    });
    if (widget.onCompleted != null) {
      widget.onCompleted!(slot, result, referenceDraft, estimateWithAi);
    } else {
      widget.onFinished(slot, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.mealType;
    // 仅订阅当前餐次照片配额与忙碌态标量，不创建临时列表
    final (date, _, remaining, pendingCount, loaded, canAdd, hasLoadError) = ref
        .watch(
          bodyTraceControllerProvider.select(
            (s) => selectMealCameraQuotaSlice(s, type),
          ),
        );
    final canPick = canAdd && !_preparing && !_submitting;
    final hasDraft = _drafts.isNotEmpty;
    final safeIdx = hasDraft ? _previewIndex.clamp(0, _drafts.length - 1) : 0;

    return PopScope<bool>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _reset();
      },
      child: LayoutBuilder(
        builder: (context, constraints) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          children: [
            MealCameraSlotHeader(
              date: date,
              mealType: type,
              loaded: loaded,
              remaining: remaining,
              onSelectMeal: (meal) {
                if (type == meal) return;
                _retake();
                widget.onMealChanged(meal);
              },
            ),
            const SizedBox(height: 10),
            MealCameraViewfinderCard(
              frameHeight: (constraints.maxHeight - 210).clamp(172.0, 570.0),
              isDemo: _demo,
              camera: _camera,
              cameraReady: _cameraReady,
              cameraDenied: _cameraDenied,
              hasMultipleLensDirections: _hasMultipleLensDirections,
              flashMode: _flashMode,
              focusPointVisual: _focusPointVisual,
              focusSeq: _focusSeq,
              preparing: _preparing,
              picking: _picking,
              submitting: _submitting,
              canPick: canPick,
              draft: hasDraft ? _drafts[safeIdx] : null,
              draftCount: _drafts.length,
              previewIndex: safeIdx,
              originalMode: _original,
              onTapViewfinder: _handleViewfinderTap,
              onCycleFlashMode: _cycleFlashMode,
              onSwitchLens: _switchCameraLens,
              onPickFromFallback: () =>
                  _select(gallery: true, remaining: remaining),
              onRetake: _retake,
              onToggleOriginalMode: () =>
                  setState(() => _original = !_original),
              onPreviousDraft: !_submitting && safeIdx > 0
                  ? () => setState(() => _previewIndex = safeIdx - 1)
                  : null,
              onNextDraft: !_submitting && safeIdx + 1 < _drafts.length
                  ? () => setState(() => _previewIndex = safeIdx + 1)
                  : null,
              onRemoveCurrentDraft: _submitting ? null : _removeCurrentDraft,
            ),
            const SizedBox(height: 12),
            MealCameraBottomControls(
              date: date,
              mealType: type,
              error: _error,
              quotaNote: _quotaNote,
              pendingCount: pendingCount,
              loaded: loaded,
              hasLoadError: hasLoadError,
              hasDraft: hasDraft,
              draftCount: _drafts.length,
              preparing: _preparing,
              submitting: _submitting,
              submittingAi: _submittingAi,
              canPick: canPick,
              canShoot: canPick && (_demo || _cameraReady),
              onRetryQuota: _controller.refreshAll,
              onReturnToVerifyPending: () => Navigator.pop(context, true),
              onCancel: () => Navigator.pop(context),
              onShoot: () {
                HapticFeedback.mediumImpact();
                _select(gallery: false, remaining: remaining);
              },
              onPickGallery: () => _select(gallery: true, remaining: remaining),
              onUploadOnly: () => _upload(estimateWithAi: false),
              onUploadAndEstimateAi: () => _upload(estimateWithAi: true),
            ),
          ],
        ),
      ),
    );
  }
}
