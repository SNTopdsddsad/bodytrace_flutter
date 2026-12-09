import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/ai/deepseek_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 紧贴在全能输入框下方的可折叠 AI 草稿摘要横条。
///
/// 支持随时收起 AI 草稿以恢复实时食物库检索与历史餐次复用，同时不丢失待核对草稿。
class CaptureAiDraftSummaryBar extends StatelessWidget {
  const CaptureAiDraftSummaryBar({
    super.key,
    required this.unsettledCount,
    required this.totalCount,
    required this.allSettled,
    required this.hasStoredDraft,
    required this.hasInvalidDraft,
    required this.expanded,
    required this.canReset,
    required this.onToggleExpanded,
    required this.onReset,
  });

  final int unsettledCount;
  final int totalCount;
  final bool allSettled;
  final bool hasStoredDraft;
  final bool hasInvalidDraft;
  final bool expanded;
  final bool canReset;
  final VoidCallback onToggleExpanded;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dotColor = hasInvalidDraft
        ? tokens.coral
        : allSettled
        ? tokens.sage
        : tokens.blue;
    final label = hasInvalidDraft && unsettledCount > 0
        ? '还有 $unsettledCount 条 AI 草稿待修正'
        : unsettledCount > 0
        ? '还有 $unsettledCount 条 AI 草稿未核对'
        : allSettled
        ? (hasStoredDraft
              ? '本轮 $totalCount 条 AI 草稿已全部处理'
              : '本轮 $totalCount 条 AI 草稿已全部入账')
        : '保留了上一轮 AI 对话';

    return AiryCard(
      key: const ValueKey('capture_ai_draft_summary_bar'),
      radius: BodyTraceTokens.miniCardRadius,
      padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: tokens.inkPrimary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
          const SizedBox(width: 8),
          BodyTraceSoftChip(
            label: expanded ? '收起' : '展开',
            backgroundColor: expanded ? tokens.pill : tokens.blueSoft,
            foregroundColor: expanded ? tokens.inkSecondary : tokens.blue,
            fontSize: 11.5,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            onTap: onToggleExpanded,
          ),
          const SizedBox(width: 6),
          BodyTraceSoftChip(
            label: '清空',
            backgroundColor: tokens.pill,
            foregroundColor: tokens.inkSecondary,
            fontSize: 11.5,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            onTap: canReset ? onReset : null,
          ),
        ],
      ),
    );
  }
}

/// 从相机/相册流转至输入台时展示的参考餐照贴纸预览条。
///
/// 支持点击放大预览原图、一键触发多模态看图估卡，或在未配置视觉模型时引导切换。
class CaptureReferencePhotoStrip extends StatelessWidget {
  const CaptureReferencePhotoStrip({
    super.key,
    required this.photoBytes,
    required this.stickerBytes,
    required this.mealType,
    required this.savedBanner,
    required this.isDemo,
    required this.aiConfig,
    required this.busy,
    required this.generatingVision,
    required this.alreadySent,
    required this.onPreview,
    required this.onRemove,
    required this.onEstimateWithPhoto,
    required this.onOpenVisionConfig,
  });

  final Uint8List photoBytes;
  final Uint8List? stickerBytes;
  final MealType mealType;
  final String? savedBanner;
  final bool isDemo;
  final DeepSeekConfig? aiConfig;
  final bool busy;
  final bool generatingVision;
  final bool alreadySent;
  final VoidCallback onPreview;
  final VoidCallback onRemove;
  final VoidCallback? onEstimateWithPhoto;
  final VoidCallback onOpenVisionConfig;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final supportsVision = isDemo || (aiConfig?.supportsVision ?? false);
    final configured = isDemo || aiConfig != null;
    final helperText = supportsVision
        ? generatingVision
              ? '正在结合餐照识别菜品与份量…'
              : alreadySent
              ? '已参考此图生成草稿 · 可继续文字追问调整'
              : '支持看图估卡 · 可直接识别或补充说明后估算'
        : !configured
        ? '配置支持视觉的模型后可自动看图估卡'
        : aiConfig!.isOfficialDeepSeek
        ? 'DeepSeek 官方暂不支持识图 · 可对照照片输入或切换视觉模型'
        : '当前模型未开启识图 · 可对照照片输入或切换视觉模型';

    return AiryCard(
      key: const ValueKey('capture_reference_photo_strip'),
      radius: BodyTraceTokens.miniCardRadius,
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onPreview,
            child: Semantics(
              button: true,
              label: '查看大图餐照',
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: tokens.mealSoft(mealType.apiValue),
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                padding: stickerBytes != null
                    ? const EdgeInsets.all(4)
                    : EdgeInsets.zero,
                child: stickerBytes != null
                    ? Image.memory(stickerBytes!, fit: BoxFit.contain)
                    : Image.memory(photoBytes, fit: BoxFit.cover),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '参考餐照',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    if (savedBanner != null && savedBanner!.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.sageSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          savedBanner!,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.sage,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  helperText,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: tokens.inkSecondary,
                  ),
                ),
                if (!busy) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (supportsVision)
                        BodyTraceSoftChip(
                          label: alreadySent ? '重新看图估卡' : '看图估卡',
                          icon: Icons.auto_awesome_rounded,
                          selected: !alreadySent,
                          fontSize: 11.5,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          onTap: onEstimateWithPhoto,
                        )
                      else
                        BodyTraceSoftChip(
                          label: configured ? '切换视觉模型' : '去配置视觉模型',
                          backgroundColor: tokens.blueSoft,
                          foregroundColor: tokens.blue,
                          fontSize: 11.5,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          onTap: onOpenVisionConfig,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '移除参考餐照',
            visualDensity: VisualDensity.compact,
            onPressed: busy ? null : onRemove,
            icon: Icon(Icons.close_rounded, size: 17, color: tokens.inkMuted),
          ),
        ],
      ),
    );
  }
}
