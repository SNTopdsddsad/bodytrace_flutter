import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/deepseek_config.dart';
import '../../../core/ai/nutrition_drafts.dart';
import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../../ai/ai_nutrition_panel.dart';
import '../../ai/deepseek_config_sheet.dart';
import '../../foods/food_lookup_panel.dart';
import '../../foods/food_widgets.dart';
import '../meal_reuse_panel.dart';
import 'capture_ai_widgets.dart';

/// 一页融通输入台主画布（Scheme B）。
///
/// 整合全能输入框（AI 估算 + 食物名检索）、可折叠 AI 草稿栏、个人食物库与
/// 中国食物成分表即时匹配结果，以及空闲态下的顺手复用横条与最近常吃卡片。
/// 通过精细化 `.select(...)` 订阅状态切片，隔离身体指标、补剂与训练等无关更新。
class UnifiedCaptureCanvas extends ConsumerWidget {
  const UnifiedCaptureCanvas({
    super.key,
    required this.mealType,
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
    required this.onOmniboxChanged,
    required this.onToggleAiDraftsExpanded,
    required this.onResetAiConversation,
    required this.onSendAi,
    required this.onSendAiWithPhoto,
    required this.onPreviewReferencePhoto,
    required this.onRemoveReferencePhoto,
    required this.onOpenLibraryView,
    required this.onOpenHistoryView,
    required this.onOpenManualSheet,
    required this.onOpenPersonalFood,
    required this.onLogReferenceFood,
    required this.onCreateCustomFood,
    required this.onLoggedAndClose,
  });

  final MealType mealType;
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
  final ValueChanged<String> onOmniboxChanged;
  final VoidCallback onToggleAiDraftsExpanded;
  final VoidCallback onResetAiConversation;
  final ValueChanged<String> onSendAi;
  final VoidCallback onSendAiWithPhoto;
  final VoidCallback onPreviewReferencePhoto;
  final VoidCallback onRemoveReferencePhoto;
  final VoidCallback onOpenLibraryView;
  final VoidCallback onOpenHistoryView;
  final VoidCallback onOpenManualSheet;
  final void Function(FoodItem food, String date) onOpenPersonalFood;
  final void Function(ReferenceFoodItem item, String date) onLogReferenceFood;
  final ValueChanged<String> onCreateCustomFood;
  final VoidCallback onLoggedAndClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);

    // 纯函数 select：仅监听输入台所需的不可变状态字段与 aiRevision / sessionEpoch，绝不读取外部可变引用或分配新集合
    final (
      selectedDate,
      today,
      isDemo,
      deepSeekKeyConfigured,
      hasUncertainMealCopy,
      foodsLoaded,
      foods,
      recentFoods,
      _,
      _,
    ) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.selectedDate,
          s.today,
          s.isDemo,
          s.deepSeekKeyConfigured,
          s.uncertainMealCopy != null,
          s.foodsLoaded,
          s.foods,
          s.recentFoods,
          s.aiRevision,
          s.sessionEpoch,
        ),
      ),
    );

    final future = BizDate.isFuture(selectedDate, referenceToday: today);
    final chat = ctrl.ai;
    final isGenerating = chat.generation != null;
    final aiBusy = chat.writing || isGenerating;
    final aiConfig = ctrl.aiConfig;
    final aiConfigured = isDemo || deepSeekKeyConfigured;
    final supportsVision = isDemo || (aiConfig?.supportsVision ?? false);
    final hasAiSession = chat.history.isNotEmpty || chat.drafts.isNotEmpty;
    final hasAiResettable = hasAiSession || chat.error.isNotEmpty;
    final stageLabel = switch (chat.stage) {
      AiStage.preparingImage => '正在压缩餐照…',
      AiStage.searching =>
        isDemo
            ? '准备演示估算…'
            : aiConfig?.usesOfficialWebSearch == true
            ? '检索成分表与网页资料中…'
            : '检索成分表中…',
      AiStage.estimating =>
        chat.requestUsesVision ? '正在看图估算营养…' : '正在估算营养…',
      AiStage.idle => '',
    };
    final unsettledDraftCount = chat.drafts
        .where(
          (d) =>
              d.status != DraftStatus.logged && d.status != DraftStatus.stored,
        )
        .length;
    final showExpandedAi = hasAiSession && aiDraftsExpanded;
    final invalidDrafts = chat.drafts.any((d) => d.editable && !d.validInput);
    final canResetAi =
        !aiBusy &&
        !chat.drafts.any(
          (d) =>
              d.status == DraftStatus.foodUnknown ||
              d.status == DraftStatus.mealUnknown,
        );

    final query = omniboxController.text.trim();
    final disabledLog = future || writing;
    final matchedPersonal = query.isNotEmpty
        ? foods.where((f) => matchesFood(f, query)).toList()
        : const <FoodItem>[];
    final previewFoods = recentFoods.isNotEmpty
        ? recentFoods.take(5).toList()
        : foods.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 未来日期只读提示条（遵循业务日期铁律：拒绝未来日期记餐写入）
        if (future)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: tokens.coralSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '未来日期暂不可记餐，可继续整理食物库或将 AI 草稿存入个人库。',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: tokens.coral,
              ),
            ),
          ),

        // 餐照参考贴纸条
        if (referencePhotoBytes != null) ...[
          CaptureReferencePhotoStrip(
            photoBytes: referencePhotoBytes!,
            stickerBytes: referenceStickerBytes,
            mealType: mealType,
            savedBanner: photoSavedBanner,
            isDemo: isDemo,
            aiConfig: aiConfig,
            busy: aiBusy,
            generatingVision: isGenerating && chat.requestUsesVision,
            alreadySent: referencePhotoSent,
            onPreview: onPreviewReferencePhoto,
            onRemove: onRemoveReferencePhoto,
            onEstimateWithPhoto: invalidDrafts ? null : onSendAiWithPhoto,
            onOpenVisionConfig: () => showDeepSeekConfig(
              context,
              initialProvider: AiProviderPreset.openaiCompatible,
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 1. 全能输入框纯白浮卡
        CaptureOmniboxCard(
          controller: omniboxController,
          mealType: mealType,
          query: query,
          isDemo: isDemo,
          aiConfigured: aiConfigured,
          aiConfig: aiConfig,
          legacyAiKey: ctrl.legacyAiKey,
          aiBusy: aiBusy,
          isGenerating: isGenerating,
          stageLabel: stageLabel,
          hasAiSession: hasAiSession,
          hasAiResettable: hasAiResettable,
          canResetAi: canResetAi,
          invalidDrafts: invalidDrafts,
          showExpandedAi: showExpandedAi,
          hasReferencePhoto: referencePhotoBytes != null,
          supportsVision: supportsVision,
          onQueryChanged: onOmniboxChanged,
          onClearQuery: () {
            omniboxController.clear();
            onOmniboxChanged('');
          },
          onPickSuggestion: (suggestion) {
            omniboxController.text = suggestion;
            onOmniboxChanged(suggestion);
          },
          onOpenConfig: () => showDeepSeekConfig(context),
          onResetConversation: onResetAiConversation,
          onStopGenerating: ctrl.stopAi,
          onExpandInvalidDrafts: onToggleAiDraftsExpanded,
          onSubmitAi: () => onSendAi(omniboxController.text),
        ),

        // 2. 可折叠 AI 草稿摘要条与展开态结果流
        if (hasAiSession) ...[
          const SizedBox(height: 12),
          CaptureAiDraftSummaryBar(
            unsettledCount: unsettledDraftCount,
            totalCount: chat.drafts.length,
            allSettled: ctrl.isAiSessionSettled,
            hasStoredDraft: chat.drafts.any(
              (d) => d.status == DraftStatus.stored,
            ),
            hasInvalidDraft: invalidDrafts,
            expanded: aiDraftsExpanded,
            canReset: canResetAi,
            onToggleExpanded: onToggleAiDraftsExpanded,
            onReset: onResetAiConversation,
          ),
        ],
        if (showExpandedAi) ...[
          const SizedBox(height: 12),
          AiDraftResultsView(meal: mealType, onSendFollowUp: onSendAi),
        ] else ...[
          if (!hasAiSession && chat.error.isNotEmpty) ...[
            const SizedBox(height: 12),
            AiDraftResultsView(meal: mealType, onSendFollowUp: onSendAi),
          ],
          if (query.isNotEmpty) ...[
            // 3. 输入非空且未展开 AI 草稿：实时匹配个人食物库 + 中国食物成分表
            const SizedBox(height: 14),
            if (writing) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  backgroundColor: tokens.pill,
                  valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  Text(
                    '个人食物库匹配',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: onOpenLibraryView,
                    child: Text(
                      '全部食物库 ›',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FoodDataView(
              child: AiryCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: matchedPersonal.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          children: [
                            Text(
                              '个人库未找到「$query」',
                              style: TextStyle(
                                fontSize: 13,
                                color: tokens.inkMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                BodyTraceSoftChip(
                                  label: aiConfigured
                                      ? '直接用 AI 估算'
                                      : '配置 Key 用 AI 估算',
                                  fontSize: 12,
                                  onTap: aiBusy
                                      ? null
                                      : () => onSendAi(omniboxController.text),
                                ),
                                BodyTraceSoftChip(
                                  label: '手动记一笔',
                                  fontSize: 12,
                                  onTap: writing ? null : onOpenManualSheet,
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          for (final food in matchedPersonal) ...[
                            if (food != matchedPersonal.first) const Divider(),
                            FoodRow(
                              food: food,
                              onTap: disabledLog
                                  ? null
                                  : () => onOpenPersonalFood(
                                      food,
                                      selectedDate,
                                    ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 14),
            ReferenceFoodSection(
              searching: referenceSearching,
              error: referenceError,
              items: referenceHits,
              disabled: disabledLog,
              onRetry: () => onOmniboxChanged(omniboxController.text),
              onSelectItem: (item) => onLogReferenceFood(item, selectedDate),
            ),
          ] else ...[
            // 4. 默认空闲态流：待核对提醒 -> 近 14 天顺手复用 -> 最近常吃 -> 底部柔和次级入口
            const SizedBox(height: 14),
            if (hasUncertainMealCopy)
              UncertainCopyBanner(onLogged: onLoggedAndClose),
            MealReuseHorizontalStrip(
              target: mealType,
              onLogged: onLoggedAndClose,
              onOpenAll: onOpenHistoryView,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  Text(
                    recentFoods.isNotEmpty ? '最近常吃' : '我的食物库',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: writing ? null : onOpenManualSheet,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '手动记一笔',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: onOpenLibraryView,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            foodsLoaded ? '全部 (${foods.length})' : '查库',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FoodDataView(
              child: AiryCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: previewFoods.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Column(
                          children: [
                            Text(
                              '个人食物库还是空的',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '可以在上方搜索成分表、新建常吃食物，或直接手动记一笔。',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          for (final food in previewFoods) ...[
                            if (food != previewFoods.first) const Divider(),
                            FoodRow(
                              food: food,
                              onTap: disabledLog
                                  ? null
                                  : () => onOpenPersonalFood(
                                      food,
                                      selectedDate,
                                    ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                BodyTraceSoftChip(
                  label: '手动填写一份营养',
                  icon: Icons.edit_outlined,
                  backgroundColor: tokens.card.withValues(alpha: 0.9),
                  foregroundColor: tokens.inkSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 9,
                  ),
                  onTap: writing ? null : onOpenManualSheet,
                ),
                BodyTraceSoftChip(
                  label: '新建食物',
                  icon: Icons.add_rounded,
                  backgroundColor: tokens.card.withValues(alpha: 0.9),
                  foregroundColor: tokens.inkSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 9,
                  ),
                  onTap: writing
                      ? null
                      : () => onCreateCustomFood(selectedDate),
                ),
                BodyTraceSoftChip(
                  label: '复用历史',
                  icon: Icons.history_rounded,
                  backgroundColor: tokens.card.withValues(alpha: 0.9),
                  foregroundColor: tokens.inkSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 9,
                  ),
                  onTap: writing ? null : onOpenHistoryView,
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
