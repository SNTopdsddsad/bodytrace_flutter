import 'package:flutter/material.dart';

import '../../../core/models/meal_models.dart';
import '../../../core/theme/bodytrace_tokens.dart';

/// 离线演示模式下从相册入口弹出的餐照来源选择器（咖啡示例或本机相册）。
Future<bool?> selectDemoMealPhotoSource(BuildContext context) {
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

/// 一拍即贴相机顶部的四餐次胶囊切换条与当前餐次剩余配额副标题。
class MealCameraSlotHeader extends StatelessWidget {
  const MealCameraSlotHeader({
    super.key,
    required this.date,
    required this.mealType,
    required this.loaded,
    required this.remaining,
    required this.onSelectMeal,
  });

  final String date;
  final MealType mealType;
  final bool loaded;
  final int remaining;
  final ValueChanged<MealType> onSelectMeal;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final quotaText = !loaded
        ? '配额读取中'
        : remaining == 0
        ? '已满 6/6 张'
        : '已拍 ${6 - remaining} / 6 张';

    return Column(
      children: [
        Center(
          child: Wrap(
            spacing: 5,
            children: [
              for (final meal in MealType.values)
                ChoiceChip(
                  label: Text(meal.label),
                  selected: mealType == meal,
                  showCheckmark: false,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  selectedColor: t.charcoal,
                  backgroundColor: t.card,
                  labelStyle: TextStyle(
                    color: mealType == meal ? t.inkOnDark : t.inkSecondary,
                  ),
                  onSelected: (_) => onSelectMeal(meal),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$date · ${mealType.label} · $quotaText',
          textAlign: TextAlign.center,
          style: TextStyle(color: t.inkSecondary),
        ),
      ],
    );
  }
}

/// 一拍即贴相机底部操作区：承载错误/配额提示、快门与相册入口，或选图后的「贴入 / 贴入并 AI 估卡」双按钮。
class MealCameraBottomControls extends StatelessWidget {
  const MealCameraBottomControls({
    super.key,
    required this.date,
    required this.mealType,
    required this.error,
    required this.quotaNote,
    required this.pendingCount,
    required this.loaded,
    required this.hasLoadError,
    required this.hasDraft,
    required this.draftCount,
    required this.preparing,
    required this.submitting,
    required this.submittingAi,
    required this.canPick,
    required this.canShoot,
    required this.onRetryQuota,
    required this.onReturnToVerifyPending,
    required this.onCancel,
    required this.onShoot,
    required this.onPickGallery,
    required this.onUploadOnly,
    required this.onUploadAndEstimateAi,
  });

  final String date;
  final MealType mealType;
  final String? error;
  final String? quotaNote;
  final int pendingCount;
  final bool loaded;
  final bool hasLoadError;
  final bool hasDraft;
  final int draftCount;
  final bool preparing;
  final bool submitting;
  final bool submittingAi;
  final bool canPick;
  final bool canShoot;
  final VoidCallback onRetryQuota;
  final VoidCallback onReturnToVerifyPending;
  final VoidCallback onCancel;
  final VoidCallback onShoot;
  final VoidCallback onPickGallery;
  final VoidCallback onUploadOnly;
  final VoidCallback onUploadAndEstimateAi;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) Text(error!, style: TextStyle(color: t.coral)),
        if (quotaNote != null)
          Text(
            quotaNote!,
            textAlign: TextAlign.center,
            style: TextStyle(color: t.inkSecondary),
          ),
        if (pendingCount > 0 && !hasDraft)
          TextButton(
            onPressed: onReturnToVerifyPending,
            child: Text('回日记核对 $pendingCount 张餐照'),
          ),
        if (!loaded && hasLoadError)
          TextButton(
            onPressed: onRetryQuota,
            child: const Text('重试读取餐照配额'),
          ),
        if (hasDraft || preparing) ...[
          Text(
            preparing
                ? '正在准备餐照…'
                : '已选择 $draftCount 张 · $date ${mealType.label}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              // 左侧轻柔白胶囊：仅上传贴入餐照
              Expanded(
                flex: 4,
                child: Material(
                  color: t.card.withValues(alpha: 0.92),
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: canPick && hasDraft ? onUploadOnly : null,
                    child: SizedBox(
                      height: 44,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              submitting && !submittingAi
                                  ? '正在贴入…'
                                  : '贴进${mealType.label}',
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
              // 右侧炭黑主胶囊：保存餐照并衔接 AI 看图估卡
              Expanded(
                flex: 6,
                child: FilledButton(
                  key: const ValueKey('camera_save_and_ai_button'),
                  onPressed: canPick && hasDraft ? onUploadAndEstimateAi : null,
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
                          submitting && submittingAi ? '正在贴入…' : '贴入并 AI 估卡',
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
          // 取景态极简三键底栏：取消 / 悬浮圆形快门 / 相册
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: '取消',
                onPressed: onCancel,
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
                  onPressed: canShoot ? onShoot : null,
                  icon: const Icon(Icons.camera_alt_rounded),
                ),
              ),
              IconButton(
                tooltip: '相册',
                onPressed: canPick ? onPickGallery : null,
                icon: const Icon(Icons.photo_library_outlined),
              ),
            ],
          ),
      ],
    );
  }
}

/// 轻点取景框对焦时的回弹圆环视觉指示器。
class CameraFocusRingIndicator extends StatelessWidget {
  const CameraFocusRingIndicator({super.key});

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

/// 取景框与预览框顶部/底部的半透悬浮控制胶囊（闪光灯、切镜头、重拍、贴纸/原图切换、删草稿）。
class CameraOverlayPill extends StatelessWidget {
  const CameraOverlayPill({
    super.key,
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

/// 取景框内的圆角虚线贴纸识别引导线画笔。
class CameraReticlePainter extends CustomPainter {
  const CameraReticlePainter(this.color);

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
  bool shouldRepaint(CameraReticlePainter oldDelegate) =>
      color != oldDelegate.color;
}
