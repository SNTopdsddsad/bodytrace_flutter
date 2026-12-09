import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/media/meal_gallery.dart';
import '../../../core/media/meal_photo_preparer.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/native/sticker_cutout_service.dart';
import '../../../core/state/app_state.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import 'camera_viewfinder_card.dart';

/// 从全局状态提取当前餐次的相机配额与忙碌态标量元组（供 `ref.watch(.select(...))` 零分配复用）。
typedef MealCameraQuotaSlice = (
  String date,
  String today,
  int remaining,
  int pendingCount,
  bool loaded,
  bool canAdd,
  bool hasLoadError,
);

/// 计算指定餐次的配额与可添加状态标量切片。
MealCameraQuotaSlice selectMealCameraQuotaSlice(
  BodyTraceState s,
  MealType type,
) {
  final d = s.selectedDate;
  final remaining = s.remainingPhotoCapacity(d, type);
  final pending = s.pendingPhotos
      .where((p) => p.slot.date == d && p.slot.mealType == type)
      .length;
  final loaded = s.summary?.date == d;
  final canAdd =
      loaded &&
      remaining > 0 &&
      pending == 0 &&
      !s.photosBusyFor(d, type) &&
      !s.photoClearing &&
      !BizDate.isFuture(d, referenceToday: s.today);
  return (
    d,
    s.today,
    remaining,
    pending,
    loaded,
    canAdd,
    s.errorMessage != null,
  );
}

/// 执行餐照草稿批次上传，并返回上传结果或用户可读错误信息。
Future<(MealPhotoBatchResult?, String?)> submitMealPhotoDraftBatch({
  required BodyTraceController controller,
  required MealPhotoSlot slot,
  required List<MealPhotoDraft> drafts,
}) async {
  try {
    final result = await controller.uploadMealPhotos(slot, drafts);
    return (result, null);
  } catch (error) {
    final detail = formatUserError(error, fallback: '请稍后重试。');
    return (null, '上传失败：$detail');
  }
}

/// 根据期望镜头方向挑选可用物理摄像头设备。
CameraDescription selectPreferredCameraDevice(
  List<CameraDescription> devices,
  CameraLensDirection preferredLens,
) =>
    devices.where((d) => d.lensDirection == preferredLens).firstOrNull ??
    devices
        .where((d) => d.lensDirection == CameraLensDirection.back)
        .firstOrNull ??
    devices.first;

/// 枚举物理镜头并初始化期望方向的 `CameraController`，后置镜头默认关闭闪光灯。
Future<(List<CameraDescription>, CameraController)?> openInitializedCamera({
  required CameraLensDirection preferredLens,
  required bool Function() shouldContinue,
  required ValueChanged<CameraController> onControllerCreated,
}) async {
  final devices = await availableCameras();
  if (!shouldContinue() || devices.isEmpty) return null;
  final device = selectPreferredCameraDevice(devices, preferredLens);
  final camera = CameraController(
    device,
    ResolutionPreset.high,
    enableAudio: false,
  );
  onControllerCreated(camera);
  await camera.initialize();
  if (!shouldContinue()) return null;
  if (device.lensDirection != CameraLensDirection.front) {
    try {
      await camera.setFlashMode(FlashMode.off);
    } catch (_) {}
  }
  return (devices, camera);
}

/// 餐照选取与贴纸抠图预处理批次结果。
class PreparedMealPhotoSelection {
  const PreparedMealPhotoSelection({
    required this.drafts,
    this.quotaNote,
    this.error,
    this.cancelled = false,
  });

  final List<MealPhotoDraft> drafts;
  final String? quotaNote;
  final String? error;
  final bool cancelled;
}

/// 从示例资产、相册或相机快门读取原始图像，并执行端侧 JPEG 压缩与白边贴纸抠图。
///
/// 通过 [isCurrent] 令牌在每个异步节点检测会话或餐次是否已切换，并确保所有临时文件在 `finally` 中安全释放。
Future<PreparedMealPhotoSelection> loadAndPrepareMealPhotoDrafts({
  required bool isDemo,
  required bool gallery,
  required int remaining,
  required MealPhotoSlot slot,
  required MealPhotoPreparer preparer,
  required StickerCutoutService cutoutService,
  required bool Function() isCurrent,
  required VoidCallback onPickingFinished,
  required Future<bool?> Function() selectDemoSource,
  required Future<List<XFile>> Function() pickFromGallery,
  required Future<XFile> Function() takeCameraPicture,
  List<XFile>? recovered,
}) async {
  var pictures = recovered ?? <XFile>[];
  try {
    final drafts = <MealPhotoDraft>[];
    final demoPicker = isDemo && gallery && recovered == null;
    final demoSource = demoPicker ? await selectDemoSource() : null;
    if (demoPicker && demoSource == null) {
      return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
    }
    final useDemoExample = isDemo && (!gallery || demoSource == true);
    if (!isCurrent()) {
      return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
    }

    if (useDemoExample) {
      final original = await rootBundle.load('assets/demo_photos/coffee.jpg');
      final sticker = await rootBundle.load(
        'assets/demo_photos/coffee_sticker.png',
      );
      if (!isCurrent()) {
        return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
      }
      drafts.add(
        MealPhotoDraft(
          jpeg: Uint8List.sublistView(original),
          stickerPng: Uint8List.sublistView(sticker),
        ),
      );
      return PreparedMealPhotoSelection(drafts: drafts);
    }

    if (recovered == null) {
      pictures = gallery
          ? await pickFromGallery()
          : [await takeCameraPicture()];
    }
    if (!isCurrent()) {
      return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
    }
    onPickingFinished();
    final quotaNote = pictures.length > remaining
        ? '这一餐还可以添加 $remaining 张照片'
        : null;

    String? itemError;
    for (final picture in pictures.take(remaining)) {
      try {
        final jpeg = await preparer.prepare(await picture.readAsBytes());
        if (!isCurrent()) {
          return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
        }
        Uint8List? sticker;
        try {
          sticker = (await cutoutService.generateDieCutSticker(jpeg)).pngBytes;
        } catch (_) {
          // 贴纸抠图失败时自动降级保留完整清晰原图，不阻断记餐
        }
        if (!isCurrent()) {
          return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
        }
        drafts.add(MealPhotoDraft(jpeg: jpeg, stickerPng: sticker));
      } catch (error) {
        if (!isCurrent()) {
          return const PreparedMealPhotoSelection(drafts: [], cancelled: true);
        }
        itemError = error is FormatException
            ? error.message
            : '部分照片无法读取，请改选 JPEG 或 PNG。';
      }
    }
    return PreparedMealPhotoSelection(
      drafts: drafts,
      quotaNote: quotaNote,
      error: itemError,
    );
  } catch (_) {
    return const PreparedMealPhotoSelection(
      drafts: [],
      error: '无法读取餐照，请检查权限，或重新选择 JPEG、PNG 照片。',
    );
  } finally {
    await releasePhotoSources(pictures);
  }
}

/// 在相机支持的情况下应用点击手动对焦与点测光。
Future<void> applyCameraTapFocusAndExposure({
  required CameraController camera,
  required bool Function() isStillActive,
  required Offset localPosition,
  required Size boxSize,
  required Size previewLogicalSize,
}) async {
  final point = MealCameraViewfinderCard.mapTapToSensorPoint(
    localPosition,
    boxSize,
    previewLogicalSize,
  );
  try {
    await camera.setFocusMode(FocusMode.auto);
  } catch (_) {}
  if (!isStillActive()) return;
  try {
    await camera.setFocusPoint(point);
  } catch (_) {}
  if (!isStillActive()) return;
  try {
    await camera.setExposureMode(ExposureMode.auto);
  } catch (_) {}
  if (!isStillActive()) return;
  try {
    await camera.setExposurePoint(point);
  } catch (_) {}
}

/// 循环切换后置镜头闪光模式（关闭 -> 自动 -> 常亮补光，不支持常亮时降级为强制闪光）。
Future<FlashMode?> cycleRearCameraFlashMode(
  CameraController camera,
  FlashMode current,
) async {
  if (camera.description.lensDirection == CameraLensDirection.front) {
    return null;
  }
  final next = switch (current) {
    FlashMode.off => FlashMode.auto,
    FlashMode.auto => FlashMode.torch,
    _ => FlashMode.off,
  };
  HapticFeedback.selectionClick();
  try {
    await camera.setFlashMode(next);
    return next;
  } on CameraException {
    if (next == FlashMode.torch) {
      try {
        await camera.setFlashMode(FlashMode.always);
        return FlashMode.always;
      } catch (_) {}
    }
  } catch (_) {}
  return null;
}
