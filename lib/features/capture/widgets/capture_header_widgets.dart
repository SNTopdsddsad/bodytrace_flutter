import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../../../core/widgets/segmented_pill.dart';
import '../../../core/widgets/sticker_hero.dart';
import '../../foods/food_lookup_panel.dart';
import '../meal_reuse_panel.dart';
import 'unified_capture_canvas.dart';

/// 极速拍记页面顶栏：左侧关闭按钮 + 居中「相机 | 输入」分段胶囊切换器。
class CaptureModeTopBar extends StatelessWidget {
  const CaptureModeTopBar({
    super.key,
    required this.mode,
    required this.writing,
    required this.onClose,
    required this.onModeChanged,
  });

  final CaptureMode mode;
  final bool writing;
  final VoidCallback onClose;
  final ValueChanged<CaptureMode> onModeChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              onPressed: onClose,
              icon: Icon(Icons.close_rounded, color: tokens.inkPrimary),
              tooltip: '关闭',
            ),
          ),
          AbsorbPointer(
            absorbing: writing,
            child: SegmentedPill<CaptureMode>(
              style: SegmentedPillStyle.lightActive,
              selected: mode,
              onChanged: onModeChanged,
              items: const [
                (CaptureMode.camera, '相机'),
                (CaptureMode.input, '输入'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 极速拍记输入台子视图枚举：一页融通画布、全部食物库、历史餐次复用。
enum CaptureInputView { unified, library, history }

/// 输入模式滚动主体：贴纸氛围头 + 子视图路由（全部食物库 / 历史复用 / 一页融通画布）。
class CaptureInputBodyView extends StatelessWidget {
  const CaptureInputBodyView({
    super.key,
    required this.selectedDate,
    required this.mealType,
    required this.view,
    required this.writing,
    required this.omniboxController,
    required this.aiDraftsExpanded,
    required this.referenceSearching,
    required this.referenceError,
    required this.referenceHits,
    required this.referencePhotoBytes,
    required this.referenceStickerBytes,
    required this.referencePhotoSent,
    required this.photoSavedBanner,
    required this.onMealChanged,
    required this.onViewChanged,
    required this.onOmniboxChanged,
    required this.onToggleAiDraftsExpanded,
    required this.onResetAiConversation,
    required this.onSendAi,
    required this.onSendAiWithPhoto,
    required this.onPreviewReferencePhoto,
    required this.onRemoveReferencePhoto,
    required this.onOpenManualSheet,
    required this.onOpenPersonalFood,
    required this.onLogReferenceFood,
    required this.onCreateCustomFood,
    required this.onLoggedAndClose,
  });

  final String selectedDate;
  final MealType mealType;
  final CaptureInputView view;
  final bool writing;
  final TextEditingController omniboxController;
  final bool aiDraftsExpanded;
  final bool referenceSearching;
  final String? referenceError;
  final List<ReferenceFoodItem> referenceHits;
  final Uint8List? referencePhotoBytes;
  final Uint8List? referenceStickerBytes;
  final bool referencePhotoSent;
  final String? photoSavedBanner;
  final ValueChanged<MealType> onMealChanged;
  final ValueChanged<CaptureInputView> onViewChanged;
  final ValueChanged<String> onOmniboxChanged;
  final VoidCallback onToggleAiDraftsExpanded;
  final VoidCallback onResetAiConversation;
  final ValueChanged<String> onSendAi;
  final VoidCallback onSendAiWithPhoto;
  final VoidCallback onPreviewReferencePhoto;
  final VoidCallback onRemoveReferencePhoto;
  final VoidCallback onOpenManualSheet;
  final void Function(FoodItem food, String date) onOpenPersonalFood;
  final void Function(ReferenceFoodItem item, String date) onLogReferenceFood;
  final ValueChanged<String> onCreateCustomFood;
  final VoidCallback onLoggedAndClose;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StickerMealHeader(
            dateLabel: BizDate.displayMonthDay(selectedDate),
            mealType: mealType,
            disabled: writing,
            onMealChanged: onMealChanged,
          ),
          const SizedBox(height: 14),
          if (view == CaptureInputView.library) ...[
            CaptureSubViewBackBar(
              title: '全部食物库',
              onBack: () => onViewChanged(CaptureInputView.unified),
            ),
            const SizedBox(height: 10),
            FoodLookupPanel(mealType: mealType, onLogged: onLoggedAndClose),
          ] else if (view == CaptureInputView.history) ...[
            CaptureSubViewBackBar(
              title: '历史餐次复用',
              onBack: () => onViewChanged(CaptureInputView.unified),
            ),
            const SizedBox(height: 10),
            MealReusePanel(target: mealType, onLogged: onLoggedAndClose),
          ] else
            UnifiedCaptureCanvas(
              mealType: mealType,
              writing: writing,
              omniboxController: omniboxController,
              aiDraftsExpanded: aiDraftsExpanded,
              referenceSearching: referenceSearching,
              referenceError: referenceError,
              referenceHits: referenceHits,
              referencePhotoBytes: referencePhotoBytes,
              referenceStickerBytes: referenceStickerBytes,
              referencePhotoSent: referencePhotoSent,
              photoSavedBanner: photoSavedBanner,
              onOmniboxChanged: onOmniboxChanged,
              onToggleAiDraftsExpanded: onToggleAiDraftsExpanded,
              onResetAiConversation: onResetAiConversation,
              onSendAi: onSendAi,
              onSendAiWithPhoto: onSendAiWithPhoto,
              onPreviewReferencePhoto: onPreviewReferencePhoto,
              onRemoveReferencePhoto: onRemoveReferencePhoto,
              onOpenLibraryView: () => onViewChanged(CaptureInputView.library),
              onOpenHistoryView: () => onViewChanged(CaptureInputView.history),
              onOpenManualSheet: onOpenManualSheet,
              onOpenPersonalFood: onOpenPersonalFood,
              onLogReferenceFood: onLogReferenceFood,
              onCreateCustomFood: onCreateCustomFood,
              onLoggedAndClose: onLoggedAndClose,
            ),
        ],
      ),
    );
  }
}

/// 贴纸手账风餐次氛围头组件（Scheme C）。
///
/// 左侧展示随餐次切换的写实白边贴纸与极淡星芒，中部展示日期与餐次主标题，
/// 右侧提供轻盈无边框的四餐次圆点切换器，避免过多深炭黑块压迫视觉。
class StickerMealHeader extends StatelessWidget {
  const StickerMealHeader({
    super.key,
    required this.dateLabel,
    required this.mealType,
    required this.disabled,
    required this.onMealChanged,
  });

  final String dateLabel;
  final MealType mealType;
  final bool disabled;
  final ValueChanged<MealType> onMealChanged;

  static String _shortLabel(MealType type) => switch (type) {
    MealType.breakfast => '早',
    MealType.lunch => '午',
    MealType.dinner => '晚',
    MealType.snack => '加',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accent = tokens.mealAccent(mealType.apiValue);
    return Row(
      children: [
        // 左侧写实白边餐次贴纸 + 2 颗极淡四角星芒点缀
        SizedBox(
          width: 54,
          height: 54,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned(
                top: 0,
                right: 0,
                child: Text(
                  '✦',
                  style: TextStyle(
                    fontSize: 10,
                    height: 1,
                    color: accent.withValues(alpha: 0.85),
                  ),
                ),
              ),
              Positioned(
                bottom: 2,
                left: -2,
                child: Text(
                  '✦',
                  style: TextStyle(
                    fontSize: 8,
                    height: 1,
                    color: accent.withValues(alpha: 0.55),
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                child: StickerHero(
                  key: ValueKey(mealType.apiValue),
                  assetPath: StickerAssets.forMealType(mealType.apiValue),
                  size: 48,
                  showSparkles: false,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 11),
        // 中部日期微标与「记一顿X餐」页面主标题
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$dateLabel · ${mealType.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '记一顿${mealType.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  letterSpacing: -0.3,
                  color: tokens.inkPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // 右侧半透胶囊四餐次快速切换轨道
        AbsorbPointer(
          absorbing: disabled,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.card.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final type in MealType.values)
                  _MealDotButton(
                    short: _shortLabel(type),
                    fullLabel: type.label,
                    active: mealType == type,
                    onTap: () {
                      if (mealType != type) {
                        HapticFeedback.selectionClick();
                        onMealChanged(type);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 餐次切换轨道中的单枚圆形按钮。
class _MealDotButton extends StatelessWidget {
  const _MealDotButton({
    required this.short,
    required this.fullLabel,
    required this.active,
    required this.onTap,
  });

  final String short;
  final String fullLabel;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      selected: active,
      label: fullLabel,
      child: Tooltip(
        message: fullLabel,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: active ? tokens.elevatedPill : Colors.transparent,
              shape: BoxShape.circle,
              boxShadow: active ? tokens.pillShadow : null,
            ),
            alignment: Alignment.center,
            child: Text(
              short,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? tokens.inkPrimary : tokens.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 子视图（全部食物库 / 历史餐次复用）顶部的返回导航条。
class CaptureSubViewBackBar extends StatelessWidget {
  const CaptureSubViewBackBar({
    super.key,
    required this.title,
    required this.onBack,
  });

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        BodyTraceSoftChip(
          label: '返回输入台',
          icon: Icons.arrow_back_ios_new_rounded,
          backgroundColor: tokens.card.withValues(alpha: 0.88),
          foregroundColor: tokens.inkPrimary,
          fontSize: 12,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          onTap: onBack,
        ),
        const Spacer(),
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}
