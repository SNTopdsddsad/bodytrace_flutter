import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/ai/deepseek_config.dart';
import '../../../core/config/app_config.dart';
import '../../../core/media/meal_gallery.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../ai/deepseek_config_sheet.dart';
import '../../foods/food_editor_sheet.dart';
import '../../foods/food_lookup_panel.dart';
import '../../foods/food_widgets.dart';
import '../quick_capture_screen.dart';

/// 按入参优先级（显式模式 -> 相册恢复 -> 子面板直达 -> 偏好记忆）推断初始拍记模式。
CaptureMode resolveInitialCaptureMode({
  required BodyTraceController controller,
  CaptureMode? initialMode,
  RecoveredMealGallery? recoveredGallery,
  required bool openHistory,
  required bool openLibrary,
  required bool openAi,
  required bool hasReferencePhoto,
}) {
  if (initialMode != null) return initialMode;
  if (recoveredGallery != null) return CaptureMode.camera;
  if (openHistory || openLibrary || openAi || hasReferencePhoto) {
    return CaptureMode.input;
  }
  return controller.resolveDefaultCaptureMode();
}

/// 按东八区业务时钟推断当前时段的默认餐次。
MealType resolveDefaultCaptureMealType([MealType? explicit]) {
  if (explicit != null) return explicit;
  final hour = DateTime.now().toUtc().add(AppConfig.appUtcOffset).hour;
  return switch (hour) {
    >= 5 && < 11 => MealType.breakfast,
    >= 11 && < 15 => MealType.lunch,
    >= 17 && < 21 => MealType.dinner,
    _ => MealType.snack,
  };
}

/// 解析并发送极速拍记 AI 营养估算请求（含未配置密钥引导与视觉参考图自动附带）。
///
/// 返回本次是否实际成功附带并发送了参考餐照。
Future<bool> dispatchCaptureAiRequest({
  required BuildContext context,
  required BodyTraceController controller,
  required BodyTraceState state,
  required String text,
  required bool includePhoto,
  required Uint8List? referencePhotoBytes,
  required bool referencePhotoSent,
  required VoidCallback onBeforeSend,
}) async {
  if (!state.isDemo && !state.deepSeekKeyConfigured) {
    await showDeepSeekConfig(
      context,
      initialProvider: includePhoto ? AiProviderPreset.openaiCompatible : null,
    );
    return false;
  }
  controller.resetAiConversationIfSettled(notify: false);
  final chat = controller.ai;
  final supportsVision =
      state.isDemo || (controller.aiConfig?.supportsVision ?? false);
  final photoToSend = includePhoto
      ? referencePhotoBytes
      : (referencePhotoBytes != null &&
                !referencePhotoSent &&
                supportsVision &&
                chat.drafts.isEmpty
            ? referencePhotoBytes
            : null);
  if (text.trim().isEmpty && photoToSend == null) return false;
  FocusScope.of(context).unfocus();
  onBeforeSend();
  await controller.sendAi(text, imageBytes: photoToSend);
  return photoToSend != null &&
      chat == controller.ai &&
      chat.error.isEmpty &&
      chat.drafts.isNotEmpty;
}

/// 弹出支持双指缩放的参考餐照高清预览框。
Future<void> showCaptureReferencePhotoPreview(
  BuildContext context,
  Uint8List bytes,
) async {
  final tokens = context.tokens;
  await showDialog<void>(
    context: context,
    barrierColor: tokens.scrim.withValues(alpha: 0.85),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 3.5,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: Material(
              color: tokens.card.withValues(alpha: 0.92),
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                tooltip: '关闭预览',
                onPressed: () => Navigator.of(ctx).pop(),
                icon: Icon(Icons.close_rounded, color: tokens.inkPrimary),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 打开「手动记一笔」营养快照底部弹窗，记餐成功后关闭当前拍记页。
Future<void> openCaptureManualMealSheet(
  BuildContext context, {
  required MealType mealType,
  required String initialName,
}) async {
  final route = ModalRoute.of(context);
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        ManualMealSheet(mealType: mealType, initialName: initialName),
  );
  if (saved == true && context.mounted && route?.isCurrent == true) {
    Navigator.of(context).pop(true);
  }
}

/// 打开个人食物库条目的克数确认弹窗，记餐成功后提示并关闭拍记页。
Future<void> logCapturePersonalFood(
  BuildContext context, {
  required FoodItem food,
  required MealType mealType,
  required String date,
}) async {
  final route = ModalRoute.of(context);
  final message = await showFoodGramsSheet(
    context,
    food: food,
    meal: mealType,
    date: date,
  );
  if (message == null || !context.mounted || route?.isCurrent != true) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  Navigator.of(context).pop(true);
}

/// 打开中国食物成分表条目的克数确认弹窗，记餐成功后提示并关闭拍记页。
Future<void> logCaptureReferenceFood(
  BuildContext context, {
  required ReferenceFoodItem item,
  required MealType mealType,
  required String date,
}) async {
  final route = ModalRoute.of(context);
  final message = await showReferenceFoodGramsSheet(
    context,
    item: item,
    meal: mealType,
    date: date,
  );
  if (message == null || !context.mounted || route?.isCurrent != true) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  Navigator.of(context).pop(true);
}

/// 打开新建自定义食物弹窗，并在用户选择立即记入时执行餐次写入。
Future<void> createAndLogCaptureCustomFood(
  BuildContext context, {
  required BodyTraceController controller,
  required String Function() currentSelectedDate,
  required ValueChanged<bool> onSavingChanged,
  required MealType mealType,
  required String initialName,
  required String date,
}) async {
  final result = await showFoodEditor(
    context,
    initialName: initialName,
    mealType: mealType,
  );
  if (!context.mounted || result == null) return;
  if (!result.logNow || currentSelectedDate() != date) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已存入食物库')));
    return;
  }
  final route = ModalRoute.of(context);
  var message = '已存入食物库并记入${mealType.label}';
  onSavingChanged(true);
  try {
    await controller.logMealFromFood(
      food: result.food,
      mealType: mealType,
      grams: result.logGrams ?? result.food.servingGrams ?? 100,
    );
  } on MealSaveUnconfirmed catch (error) {
    message = '食物已存入个人库。${error.message}';
  } catch (error) {
    if (context.mounted && route?.isCurrent == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('食物已存入，记餐未完成。${foodErrorMessage(error)}')),
      );
    }
    return;
  } finally {
    onSavingChanged(false);
  }
  if (!context.mounted || route?.isCurrent != true) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  Navigator.of(context).pop(true);
}

/// 仅保存餐照后关闭拍记页，并在底部 SnackBar 提供「顺手记营养」快捷回跳入口。
void finishCapturePhotosAndPop(
  BuildContext context, {
  required BodyTraceController controller,
  required MealPhotoSlot slot,
  required MealPhotoBatchResult result,
  MealPhotoDraft? referenceDraft,
}) {
  if (ModalRoute.of(context)?.isCurrent != true) return;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  navigator.pop(true);
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        [
          if (result.saved > 0) '${result.saved} 张餐照已贴进${slot.mealType.label}',
          if (result.message != null) result.message!,
        ].join('。'),
      ),
      action: result.saved == 0
          ? null
          : SnackBarAction(
              label: '顺手记营养',
              onPressed: () {
                if (!navigator.mounted || !controller.isPhotoSlotCurrent(slot)) {
                  return;
                }
                navigator.push(
                  MaterialPageRoute<bool>(
                    builder: (_) => QuickCaptureScreen(
                      initialMealType: slot.mealType,
                      openAi: true,
                      referencePhotoBytes: referenceDraft?.jpeg,
                      referenceStickerBytes: referenceDraft?.stickerPng,
                    ),
                  ),
                );
              },
            ),
    ),
  );
}
