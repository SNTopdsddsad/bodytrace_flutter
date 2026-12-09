import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/media/meal_gallery.dart';
import '../../core/media/meal_photo_preparer.dart';
import '../../core/models/meal_models.dart';
import '../../core/native/sticker_cutout_service.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../journal/meal_photo_image.dart';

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
  int _focusSeq = 0;
  Timer? _focusTimer;
  bool _cameraReady = false;
  bool _cameraDenied = false;
  int _cameraGeneration = 0;
  Future<void> _cameraRelease = Future.value();
  int _selection = 0;
  MealPhotoSlot? _slot;
  List<MealPhotoDraft> _drafts = [];
  bool _preparing = false;
  bool _picking = false;
  bool _submitting = false;
  bool _submittingAi = false;
  bool _original = false;
  int _previewIndex = 0;
  String? _error;
  String? _quotaNote;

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
    if (!_demo && !kIsWeb) {
      unawaited(widget.cutoutService.warmUp());
    }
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

  Future<void> _startCamera() async {
    if (_camera != null || _cameraDenied || !_needsLiveCamera) return;
    final generation = ++_cameraGeneration;
    await _cameraRelease;
    if (!mounted || generation != _cameraGeneration || !_needsLiveCamera) {
      return;
    }
    try {
      final devices = await availableCameras();
      if (!mounted ||
          generation != _cameraGeneration ||
          !_needsLiveCamera ||
          devices.isEmpty) {
        return;
      }
      _cameras = devices;
      final device =
          devices
              .where((d) => d.lensDirection == _preferredLens)
              .firstOrNull ??
          devices
              .where((d) => d.lensDirection == CameraLensDirection.back)
              .firstOrNull ??
          devices.first;
      final camera = CameraController(
        device,
        ResolutionPreset.high,
        enableAudio: false,
      );
      _camera = camera;
      await camera.initialize();
      if (mounted && generation == _cameraGeneration && _needsLiveCamera) {
        _flashMode = FlashMode.off;
        if (device.lensDirection != CameraLensDirection.front) {
          try {
            await camera.setFlashMode(FlashMode.off);
          } catch (_) {}
        }
        if (!mounted || generation != _cameraGeneration || !_needsLiveCamera) {
          if (identical(_camera, camera)) _stopCamera();
          return;
        }
        setState(() {
          _cameraReady = true;
          _cameraDenied = false;
          _focusPointVisual = null;
        });
      } else if (identical(_camera, camera)) {
        _stopCamera();
      }
    } on CameraException catch (error) {
      if (mounted && generation == _cameraGeneration) {
        final code = error.code.toLowerCase();
        final denied = code.contains('denied') || code.contains('restricted');
        _stopCamera();
        setState(() => _cameraDenied = denied);
      }
    } catch (_) {
      if (mounted && generation == _cameraGeneration) {
        _stopCamera();
        setState(() {});
      }
    }
  }

  void _clearFocusIndicator() {
    _focusTimer?.cancel();
    _focusTimer = null;
    _focusPointVisual = null;
  }

  void _turnOffTorchQuietly() {
    final camera = _camera;
    if (_flashMode != FlashMode.off && camera != null && _cameraReady) {
      _flashMode = FlashMode.off;
      unawaited(camera.setFlashMode(FlashMode.off).catchError((Object _) {}));
    }
  }

  void _stopCamera() {
    _cameraGeneration++;
    _cameraReady = false;
    _flashMode = FlashMode.off;
    _clearFocusIndicator();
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
      // 系统权限弹窗会让应用短暂失焦，保留这次初始化以接收授权结果。
      if (state == AppLifecycleState.inactive &&
          _camera != null &&
          !_cameraReady) {
        return;
      }
      if (state == AppLifecycleState.paused) _cameraDenied = false;
      setState(_stopCamera);
    }
  }

  void _reset() {
    _selection++;
    _clearFocusIndicator();
    _turnOffTorchQuietly();
    final slot = _slot;
    if (_submitting && slot != null) _controller.cancelMealPhotoUploads(slot);
    _slot = null;
    _drafts = [];
    _picking = _preparing = _submitting = _submittingAi = _original = false;
    _previewIndex = 0;
    _error = null;
    _quotaNote = null;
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
      _quotaNote = null;
      _error = null;
    });
  }

  Future<void> _cycleFlashMode() async {
    final camera = _camera;
    if (camera == null ||
        !_cameraReady ||
        camera.description.lensDirection == CameraLensDirection.front) {
      return;
    }
    final next = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.torch,
      _ => FlashMode.off,
    };
    HapticFeedback.selectionClick();
    try {
      await camera.setFlashMode(next);
      if (mounted && identical(_camera, camera)) {
        setState(() => _flashMode = next);
      }
    } on CameraException {
      if (next == FlashMode.torch) {
        try {
          await camera.setFlashMode(FlashMode.always);
          if (mounted && identical(_camera, camera)) {
            setState(() => _flashMode = FlashMode.always);
          }
          return;
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _switchCameraLens() async {
    if (!_hasMultipleLensDirections || _preparing || _submitting) return;
    HapticFeedback.selectionClick();
    final currentDirection =
        _camera?.description.lensDirection ?? _preferredLens;
    final nextDirection = currentDirection == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    setState(() {
      _preferredLens = nextDirection;
      _stopCamera();
    });
    await _startCamera();
  }

  Size _resolvePreviewLogicalSize(CameraValue cameraValue) {
    final orientation =
        cameraValue.previewPauseOrientation ??
        cameraValue.lockedCaptureOrientation ??
        cameraValue.deviceOrientation;
    final isLandscape =
        orientation == DeviceOrientation.landscapeLeft ||
        orientation == DeviceOrientation.landscapeRight;
    final raw = cameraValue.previewSize;
    if (raw != null && raw.width > 0 && raw.height > 0) {
      return isLandscape
          ? Size(raw.width, raw.height)
          : Size(raw.height, raw.width);
    }
    final ratio = cameraValue.aspectRatio;
    final safeRatio = (ratio.isFinite && ratio > 0) ? ratio : (4 / 3);
    return isLandscape ? Size(360 * safeRatio, 360) : Size(360, 360 * safeRatio);
  }

  Offset _mapTapToSensorPoint(
    Offset localPosition,
    Size boxSize,
    Size previewLogicalSize,
  ) {
    if (boxSize.width <= 0 ||
        boxSize.height <= 0 ||
        previewLogicalSize.width <= 0 ||
        previewLogicalSize.height <= 0) {
      return const Offset(0.5, 0.5);
    }
    final scale = math.max(
      boxSize.width / previewLogicalSize.width,
      boxSize.height / previewLogicalSize.height,
    );
    final scaledW = previewLogicalSize.width * scale;
    final scaledH = previewLogicalSize.height * scale;
    final offsetX = (scaledW - boxSize.width) / 2;
    final offsetY = (scaledH - boxSize.height) / 2;
    return Offset(
      ((localPosition.dx + offsetX) / scaledW).clamp(0.0, 1.0),
      ((localPosition.dy + offsetY) / scaledH).clamp(0.0, 1.0),
    );
  }

  Future<void> _handleViewfinderTap(
    Offset localPosition,
    Size boxSize,
    Size previewLogicalSize,
  ) async {
    final camera = _camera;
    if (camera == null || !_cameraReady || _preparing || _submitting) return;
    final clampedVisual = Offset(
      localPosition.dx.clamp(34.0, math.max(34.0, boxSize.width - 34.0)),
      localPosition.dy.clamp(34.0, math.max(34.0, boxSize.height - 34.0)),
    );
    final seq = ++_focusSeq;
    setState(() => _focusPointVisual = clampedVisual);
    HapticFeedback.selectionClick();
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted && _focusSeq == seq) {
        setState(() => _focusPointVisual = null);
      }
    });

    final point = _mapTapToSensorPoint(
      localPosition,
      boxSize,
      previewLogicalSize,
    );
    try {
      await camera.setFocusMode(FocusMode.auto);
    } catch (_) {}
    if (!mounted || !identical(_camera, camera)) return;
    try {
      await camera.setFocusPoint(point);
    } catch (_) {}
    if (!mounted || !identical(_camera, camera)) return;
    try {
      await camera.setExposureMode(ExposureMode.auto);
    } catch (_) {}
    if (!mounted || !identical(_camera, camera)) return;
    try {
      await camera.setExposurePoint(point);
    } catch (_) {}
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
      _error = null;
      _quotaNote = null;
      _preparing = true;
      _picking = gallery && recovered == null;
    });
    var pictures = recovered ?? <XFile>[];
    try {
      final drafts = <MealPhotoDraft>[];
      final demoPicker = _demo && gallery && recovered == null;
      final demoSource = demoPicker ? await _selectDemoSource(context) : null;
      if (demoPicker && demoSource == null) return;
      final example = _demo && (!gallery || demoSource == true);
      if (!_isCurrent(selection, slot)) return;
      if (example) {
        final original = await rootBundle.load('assets/demo_photos/coffee.jpg');
        final sticker = await rootBundle.load(
          'assets/demo_photos/coffee_sticker.png',
        );
        if (!_isCurrent(selection, slot)) return;
        drafts.add(
          MealPhotoDraft(
            jpeg: Uint8List.sublistView(original),
            stickerPng: Uint8List.sublistView(sticker),
          ),
        );
      } else {
        if (recovered == null) {
          pictures = gallery
              ? await (widget.pickGallery?.call() ??
                    ref.read(mealGalleryProvider).pick(slot))
              : [await _camera!.takePicture()];
        }
        if (!_isCurrent(selection, slot)) return;
        setState(() {
          _picking = false;
          if (pictures.length > remaining) {
            _quotaNote = '这一餐还可以添加 $remaining 张照片';
          }
        });
        for (final picture in pictures.take(remaining)) {
          try {
            final jpeg = await widget.preparer.prepare(
              await picture.readAsBytes(),
            );
            if (!_isCurrent(selection, slot)) return;
            Uint8List? sticker;
            try {
              sticker =
                  (await widget.cutoutService.generateDieCutSticker(
                    jpeg,
                  )).pngBytes;
            } catch (_) {
              // A cutout failure still leaves a valid, full-size meal photo.
            }
            if (!_isCurrent(selection, slot)) return;
            drafts.add(MealPhotoDraft(jpeg: jpeg, stickerPng: sticker));
          } catch (error) {
            if (!_isCurrent(selection, slot)) return;
            _error = error is FormatException
                ? error.message
                : '部分照片无法读取，请改选 JPEG 或 PNG。';
          }
        }
      }
      if (_isCurrent(selection, slot)) {
        if (drafts.isNotEmpty) _turnOffTorchQuietly();
        setState(() {
          _drafts = drafts;
          _previewIndex = 0;
        });
      }
    } catch (_) {
      if (_isCurrent(selection, slot)) {
        setState(() => _error = '无法读取餐照，请检查权限，或重新选择 JPEG、PNG 照片。');
      }
    } finally {
      if (_isCurrent(selection, slot)) {
        setState(() {
          _preparing = false;
          _picking = false;
        });
        if (_drafts.isNotEmpty) {
          _stopCamera();
        } else {
          _startCamera();
        }
      }
      await releasePhotoSources(pictures);
    }
  }

  Future<void> _upload({required bool estimateWithAi}) async {
    final slot = _slot;
    final selection = _selection;
    if (slot == null ||
        !_isCurrent(selection, slot) ||
        _drafts.isEmpty ||
        _submitting) {
      return;
    }
    final safeIndex = _previewIndex.clamp(0, _drafts.length - 1);
    final referenceDraft = _drafts[safeIndex];
    setState(() {
      _submitting = true;
      _submittingAi = estimateWithAi;
    });
    try {
      final result = await _controller.uploadMealPhotos(slot, _drafts);
      if (!_isCurrent(selection, slot)) return;
      setState(() {
        _submitting = false;
        _submittingAi = false;
        _drafts = [];
      });
      if (widget.onCompleted != null) {
        widget.onCompleted!(slot, result, referenceDraft, estimateWithAi);
      } else {
        widget.onFinished(slot, result);
      }
    } catch (error) {
      if (_isCurrent(selection, slot)) {
        final detail = formatUserError(error, fallback: '请稍后重试。');
        setState(() {
          _error = '上传失败：$detail';
          _submitting = false;
          _submittingAi = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final date = state.selectedDate;
    final type = widget.mealType;
    final remaining = state.remainingPhotoCapacity(date, type);
    final pending = state.pendingPhotosFor(date, type);
    final loaded = state.summary?.date == date;
    final canAdd =
        loaded &&
        remaining > 0 &&
        pending.isEmpty &&
        !state.photosBusyFor(date, type) &&
        !state.photoClearing &&
        !BizDate.isFuture(date, referenceToday: state.today);
    final canPick = canAdd && !_preparing && !_submitting;
    final hasDraft = _drafts.isNotEmpty;
    final safePreviewIndex = hasDraft
        ? _previewIndex.clamp(0, _drafts.length - 1)
        : 0;
    final draft = hasDraft ? _drafts[safePreviewIndex] : null;
    final camera = _camera;

    return PopScope<bool>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _reset();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final frameHeight = (constraints.maxHeight - 210).clamp(172.0, 570.0);
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
            children: [
              Center(
                child: Wrap(
                  spacing: 5,
                  children: [
                    for (final meal in MealType.values)
                      ChoiceChip(
                        label: Text(meal.label),
                        selected: type == meal,
                        showCheckmark: false,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        selectedColor: t.charcoal,
                        backgroundColor: t.card,
                        labelStyle: TextStyle(
                          color: type == meal ? t.inkOnDark : t.inkSecondary,
                        ),
                        onSelected: (_) {
                          if (type == meal) return;
                          _retake();
                          widget.onMealChanged(meal);
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$date · ${type.label} · ${!loaded
                    ? "配额读取中"
                    : remaining == 0
                    ? "已满 6/6 张"
                    : "已拍 ${6 - remaining} / 6 张"}',
                textAlign: TextAlign.center,
                style: TextStyle(color: t.inkSecondary),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: Container(
                  height: frameHeight,
                  color: t.pill,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (draft != null)
                        Padding(
                          padding: const EdgeInsets.all(28),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 280),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(
                                  scale: Tween(begin: 0.94, end: 1.0).animate(
                                    CurvedAnimation(
                                      parent: animation,
                                      curve: Curves.easeOutBack,
                                    ),
                                  ),
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                                ),
                            child: MealPhotoImage(
                              key: ValueKey((draft.requestId, _original)),
                              original: MemoryImage(draft.jpeg),
                              sticker: _original ? null : draft.stickerPng,
                              stickerMode: !_original,
                            ),
                          ),
                        )
                      else if (_preparing && _picking)
                        const Icon(Icons.photo_library_outlined, size: 38)
                      else if (_preparing)
                        CircularProgressIndicator(
                          color: t.honey,
                          semanticsLabel: '正在准备餐照',
                        )
                      else ...[
                        if (_demo)
                          Image.asset(
                            'assets/demo_photos/coffee.jpg',
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: double.infinity,
                          )
                        else if (camera != null && _cameraReady)
                          Positioned.fill(
                            child: ValueListenableBuilder<CameraValue>(
                              valueListenable: camera,
                              builder: (context, cameraValue, _) {
                                return LayoutBuilder(
                                  builder: (context, viewConstraints) {
                                    final boxSize = viewConstraints.biggest;
                                    final previewLogicalSize =
                                        _resolvePreviewLogicalSize(cameraValue);
                                    return GestureDetector(
                                      key: const ValueKey(
                                        'camera_viewfinder_tap_area',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onTapUp: (details) =>
                                          _handleViewfinderTap(
                                            details.localPosition,
                                            boxSize,
                                            previewLogicalSize,
                                          ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ClipRect(
                                            child: FittedBox(
                                              fit: BoxFit.cover,
                                              clipBehavior: Clip.hardEdge,
                                              child: SizedBox(
                                                width: previewLogicalSize.width,
                                                height:
                                                    previewLogicalSize.height,
                                                child: CameraPreview(camera),
                                              ),
                                            ),
                                          ),
                                          if (_focusPointVisual != null)
                                            Positioned(
                                              left: _focusPointVisual!.dx - 28,
                                              top: _focusPointVisual!.dy - 28,
                                              child: IgnorePointer(
                                                child: _FocusRingIndicator(
                                                  key: ValueKey(_focusSeq),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.all(34),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.photo_camera_outlined,
                                  size: 38,
                                  color: t.inkSecondary,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  kIsWeb
                                      ? '从相册选择餐照'
                                      : _cameraDenied
                                      ? '未获得相机权限，可在系统设置开启，或从相册选图'
                                      : '相机未就绪，可从相册选图',
                                  textAlign: TextAlign.center,
                                ),
                                TextButton(
                                  onPressed: canPick
                                      ? () => _select(
                                          gallery: true,
                                          remaining: remaining,
                                        )
                                      : null,
                                  child: const Text('从相册选图'),
                                ),
                              ],
                            ),
                          ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: CustomPaint(
                                painter: _Reticle(t.cameraOverlayInk),
                              ),
                            ),
                          ),
                        ),
                        if (camera != null && _cameraReady)
                          Positioned(
                            top: 12,
                            left: 12,
                            right: 12,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (camera.description.lensDirection !=
                                    CameraLensDirection.front)
                                  _PreviewOverlayPill(
                                    pillKey: const ValueKey(
                                      'camera_flash_toggle',
                                    ),
                                    tooltip: '闪光灯',
                                    icon: switch (_flashMode) {
                                      FlashMode.auto =>
                                        Icons.flash_auto_rounded,
                                      FlashMode.torch ||
                                      FlashMode.always =>
                                        Icons.flash_on_rounded,
                                      FlashMode.off => Icons.flash_off_rounded,
                                    },
                                    label: switch (_flashMode) {
                                      FlashMode.auto => '自动',
                                      FlashMode.torch ||
                                      FlashMode.always =>
                                        '常亮',
                                      FlashMode.off => '闪光关',
                                    },
                                    active: _flashMode != FlashMode.off,
                                    onTap: _cycleFlashMode,
                                  )
                                else
                                  const SizedBox.shrink(),
                                if (_hasMultipleLensDirections)
                                  _PreviewOverlayPill(
                                    pillKey: const ValueKey(
                                      'camera_lens_toggle',
                                    ),
                                    tooltip: '切换镜头',
                                    icon: Icons.cameraswitch_outlined,
                                    label: '镜头',
                                    onTap: _switchCameraLens,
                                  ),
                              ],
                            ),
                          ),
                      ],
                      if (draft != null)
                        Positioned(
                          left: 12,
                          right: 12,
                          top: 12,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: _PreviewOverlayPill(
                                  icon: Icons.refresh_rounded,
                                  label: '重拍',
                                  onTap: _submitting ? null : _retake,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: _PreviewOverlayPill(
                                  label: _original ? '贴纸效果' : '原图餐照',
                                  onTap: () =>
                                      setState(() => _original = !_original),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (hasDraft && _drafts.length > 1)
                        Positioned(
                          bottom: 10,
                          left: 12,
                          right: 12,
                          child: Center(
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Material(
                                  color: t.card.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(999),
                                  clipBehavior: Clip.antiAlias,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: '上一张',
                                        visualDensity: VisualDensity.compact,
                                        onPressed:
                                            !_submitting && _previewIndex > 0
                                            ? () =>
                                                  setState(() => _previewIndex--)
                                            : null,
                                        icon: const Icon(
                                          Icons.chevron_left_rounded,
                                        ),
                                      ),
                                      Text(
                                        '${_previewIndex + 1} / ${_drafts.length}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: t.inkPrimary,
                                          fontFeatures: AppTheme.tabularNums,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '下一张',
                                        visualDensity: VisualDensity.compact,
                                        onPressed:
                                            !_submitting &&
                                                _previewIndex + 1 <
                                                    _drafts.length
                                            ? () =>
                                                  setState(() => _previewIndex++)
                                            : null,
                                        icon: const Icon(
                                          Icons.chevron_right_rounded,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _PreviewOverlayPill(
                                  pillKey: const ValueKey(
                                    'camera_remove_current_draft',
                                  ),
                                  tooltip: '移除当前张',
                                  icon: Icons.delete_outline_rounded,
                                  label: '移除当前张',
                                  destructive: true,
                                  onTap: _submitting
                                      ? null
                                      : _removeCurrentDraft,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_error != null)
                Text(_error!, style: TextStyle(color: t.coral)),
              if (_quotaNote != null)
                Text(
                  _quotaNote!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.inkSecondary),
                ),
              if (pending.isNotEmpty && !hasDraft)
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text('回日记核对 ${pending.length} 张餐照'),
                ),
              if (!loaded && state.errorMessage != null)
                TextButton(
                  onPressed: _controller.refreshAll,
                  child: const Text('重试读取餐照配额'),
                ),
              if (hasDraft || _preparing) ...[
                Text(
                  _preparing
                      ? '正在准备餐照…'
                      : '已选择 ${_drafts.length} 张 · $date ${type.label}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: Material(
                        color: t.card.withValues(alpha: 0.92),
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: canPick && hasDraft
                              ? () => _upload(estimateWithAi: false)
                              : null,
                          child: SizedBox(
                            height: 44,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _submitting && !_submittingAi
                                        ? '正在贴入…'
                                        : '贴进${type.label}',
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: canPick && hasDraft
                                          ? t.inkPrimary
                                          : t.inkMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 6,
                      child: FilledButton(
                        key: const ValueKey('camera_save_and_ai_button'),
                        onPressed: canPick && hasDraft
                            ? () => _upload(estimateWithAi: true)
                            : null,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.auto_awesome_rounded, size: 15),
                              const SizedBox(width: 5),
                              Text(
                                _submitting && _submittingAi
                                    ? '正在贴入…'
                                    : '贴入并 AI 估卡',
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: '取消',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    Container(
                      width: 72,
                      height: 72,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: t.card,
                        boxShadow: t.cardShadow,
                      ),
                      child: IconButton.filled(
                        tooltip: '拍照',
                        onPressed: canPick && (_demo || _cameraReady)
                            ? () {
                                HapticFeedback.mediumImpact();
                                _select(gallery: false, remaining: remaining);
                              }
                            : null,
                        icon: const Icon(Icons.camera_alt_rounded),
                      ),
                    ),
                    IconButton(
                      tooltip: '相册',
                      onPressed: canPick
                          ? () => _select(gallery: true, remaining: remaining)
                          : null,
                      icon: const Icon(Icons.photo_library_outlined),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

Future<bool?> _selectDemoSource(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Image.asset(
                'assets/demo_photos/coffee.jpg',
                width: 48,
                height: 48,
                fit: BoxFit.cover,
              ),
              title: const Text('选用咖啡示例'),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从设备相册选择'),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FocusRingIndicator extends StatelessWidget {
  const _FocusRingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 1.24, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        key: const ValueKey('camera_focus_ring'),
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: t.cameraOverlayInk.withValues(alpha: 0.16),
          boxShadow: t.pillShadow,
          border: Border.all(
            color: t.cameraOverlayInk.withValues(alpha: 0.92),
            width: 1.8,
          ),
        ),
        alignment: Alignment.center,
        child: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: t.cameraOverlayInk.withValues(alpha: 0.95),
          ),
        ),
      ),
    );
  }
}

class _PreviewOverlayPill extends StatelessWidget {
  const _PreviewOverlayPill({
    required this.label,
    required this.onTap,
    this.icon,
    this.tooltip,
    this.pillKey,
    this.active = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? tooltip;
  final Key? pillKey;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = active
        ? t.charcoal.withValues(alpha: 0.88)
        : t.card.withValues(alpha: 0.92);
    final fg = onTap == null
        ? t.inkMuted
        : active
        ? t.inkOnDark
        : destructive
        ? t.coral
        : t.inkPrimary;
    Widget pill = Material(
      key: pillKey,
      color: bg,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      pill = Tooltip(message: tooltip!, child: pill);
    }
    return pill;
  }
}

class _Reticle extends CustomPainter {
  const _Reticle(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(24)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final metric in path.computeMetrics()) {
      for (double start = 0; start < metric.length; start += 17) {
        canvas.drawPath(metric.extractPath(start, start + 10), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Reticle oldDelegate) => color != oldDelegate.color;
}
