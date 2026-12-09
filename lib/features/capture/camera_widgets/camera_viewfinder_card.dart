import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../journal/meal_photo_image.dart';
import 'camera_controls_and_overlays.dart';

/// 一拍即贴相机主取景框与贴纸抠图预览卡片。
///
/// 在未选图时展示实时相机流（支持点击对焦测光、闪光灯切换、前后镜切换与虚线引导框）
/// 或无权限/Web 相册引导；在生成草稿后原地切换为白边贴纸/原图预览及多张翻页管理。
class MealCameraViewfinderCard extends StatelessWidget {
  const MealCameraViewfinderCard({
    super.key,
    required this.frameHeight,
    required this.isDemo,
    required this.camera,
    required this.cameraReady,
    required this.cameraDenied,
    required this.hasMultipleLensDirections,
    required this.flashMode,
    required this.focusPointVisual,
    required this.focusSeq,
    required this.preparing,
    required this.picking,
    required this.submitting,
    required this.canPick,
    required this.draft,
    required this.draftCount,
    required this.previewIndex,
    required this.originalMode,
    required this.onTapViewfinder,
    required this.onCycleFlashMode,
    required this.onSwitchLens,
    required this.onPickFromFallback,
    required this.onRetake,
    required this.onToggleOriginalMode,
    required this.onPreviousDraft,
    required this.onNextDraft,
    required this.onRemoveCurrentDraft,
  });

  final double frameHeight;
  final bool isDemo;
  final CameraController? camera;
  final bool cameraReady;
  final bool cameraDenied;
  final bool hasMultipleLensDirections;
  final FlashMode flashMode;
  final Offset? focusPointVisual;
  final int focusSeq;
  final bool preparing;
  final bool picking;
  final bool submitting;
  final bool canPick;
  final MealPhotoDraft? draft;
  final int draftCount;
  final int previewIndex;
  final bool originalMode;
  final void Function(
    Offset localPosition,
    Size boxSize,
    Size previewLogicalSize,
  )
  onTapViewfinder;
  final VoidCallback onCycleFlashMode;
  final VoidCallback onSwitchLens;
  final VoidCallback onPickFromFallback;
  final VoidCallback onRetake;
  final VoidCallback onToggleOriginalMode;
  final VoidCallback? onPreviousDraft;
  final VoidCallback? onNextDraft;
  final VoidCallback? onRemoveCurrentDraft;

  /// 根据相机预览尺寸与当前屏幕方向计算逻辑预览宽高，避免竖屏拉伸变形。
  static Size resolvePreviewLogicalSize(CameraValue cameraValue) {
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

  /// 将 `BoxFit.cover` 裁切后的取景框点击坐标逆映射为 `[0, 1]` 归一化传感器坐标。
  static Offset mapTapToSensorPoint(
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

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final activeCamera = camera;
    final currentDraft = draft;
    final hasDraft = currentDraft != null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Container(
        height: frameHeight,
        color: t.pill,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (currentDraft != null)
              // 已选图状态：展示带回弹动效的写实白边贴纸或原图餐照
              Padding(
                padding: const EdgeInsets.all(28),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: Tween(begin: 0.94, end: 1.0).animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutBack,
                      ),
                    ),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: MealPhotoImage(
                    key: ValueKey((currentDraft.requestId, originalMode)),
                    original: MemoryImage(currentDraft.jpeg),
                    sticker: originalMode ? null : currentDraft.stickerPng,
                    stickerMode: !originalMode,
                  ),
                ),
              )
            else if (preparing && picking)
              const Icon(Icons.photo_library_outlined, size: 38)
            else if (preparing)
              CircularProgressIndicator(
                color: t.honey,
                semanticsLabel: '正在准备餐照',
              )
            else ...[
              // 实时取景或回退占位
              if (isDemo)
                Image.asset(
                  'assets/demo_photos/coffee.jpg',
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                )
              else if (activeCamera != null && cameraReady)
                Positioned.fill(
                  child: ValueListenableBuilder<CameraValue>(
                    valueListenable: activeCamera,
                    builder: (context, cameraValue, _) {
                      return LayoutBuilder(
                        builder: (context, viewConstraints) {
                          final boxSize = viewConstraints.biggest;
                          final previewLogicalSize = resolvePreviewLogicalSize(
                            cameraValue,
                          );
                          return GestureDetector(
                            key: const ValueKey('camera_viewfinder_tap_area'),
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) => onTapViewfinder(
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
                                      height: previewLogicalSize.height,
                                      child: CameraPreview(activeCamera),
                                    ),
                                  ),
                                ),
                                if (focusPointVisual != null)
                                  Positioned(
                                    left: focusPointVisual!.dx - 28,
                                    top: focusPointVisual!.dy - 28,
                                    child: IgnorePointer(
                                      child: CameraFocusRingIndicator(
                                        key: ValueKey(focusSeq),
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
                            : cameraDenied
                            ? '未获得相机权限，可在系统设置开启，或从相册选图'
                            : '相机未就绪，可从相册选图',
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: canPick ? onPickFromFallback : null,
                        child: const Text('从相册选图'),
                      ),
                    ],
                  ),
                ),

              // 贴纸虚线取景引导框
              Positioned.fill(
                child: IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: CustomPaint(
                      painter: CameraReticlePainter(t.cameraOverlayInk),
                    ),
                  ),
                ),
              ),

              // 顶部闪光灯与镜头切换浮标
              if (activeCamera != null && cameraReady)
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (activeCamera.description.lensDirection !=
                          CameraLensDirection.front)
                        CameraOverlayPill(
                          pillKey: const ValueKey('camera_flash_toggle'),
                          tooltip: '闪光灯',
                          icon: switch (flashMode) {
                            FlashMode.auto => Icons.flash_auto_rounded,
                            FlashMode.torch ||
                            FlashMode.always => Icons.flash_on_rounded,
                            FlashMode.off => Icons.flash_off_rounded,
                          },
                          label: switch (flashMode) {
                            FlashMode.auto => '自动',
                            FlashMode.torch || FlashMode.always => '常亮',
                            FlashMode.off => '闪光关',
                          },
                          active: flashMode != FlashMode.off,
                          onTap: onCycleFlashMode,
                        )
                      else
                        const SizedBox.shrink(),
                      if (hasMultipleLensDirections)
                        CameraOverlayPill(
                          pillKey: const ValueKey('camera_lens_toggle'),
                          tooltip: '切换镜头',
                          icon: Icons.cameraswitch_outlined,
                          label: '镜头',
                          onTap: onSwitchLens,
                        ),
                    ],
                  ),
                ),
            ],

            // 草稿态顶部：重拍 + 贴纸/原图模式切换
            if (hasDraft)
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: CameraOverlayPill(
                        icon: Icons.refresh_rounded,
                        label: '重拍',
                        onTap: submitting ? null : onRetake,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: CameraOverlayPill(
                        label: originalMode ? '贴纸效果' : '原图餐照',
                        onTap: onToggleOriginalMode,
                      ),
                    ),
                  ],
                ),
              ),

            // 多张草稿态底部：左右翻页器 + 移除当前张按钮
            if (hasDraft && draftCount > 1)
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
                              onPressed: onPreviousDraft,
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Text(
                              '${previewIndex + 1} / $draftCount',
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
                              onPressed: onNextDraft,
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                      ),
                      CameraOverlayPill(
                        pillKey: const ValueKey('camera_remove_current_draft'),
                        tooltip: '移除当前张',
                        icon: Icons.delete_outline_rounded,
                        label: '移除当前张',
                        destructive: true,
                        onTap: onRemoveCurrentDraft,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
