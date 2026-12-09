import 'package:flutter/material.dart';

import '../../../core/ai/deepseek_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';

export 'capture_photo_and_draft_bars.dart'
    show CaptureAiDraftSummaryBar, CaptureReferencePhotoStrip;

/// 一页融通输入台的全能输入框纯白浮卡（AI 自然语言估算 + 实时查食物库合一）。
///
/// 遵循无外框、纯白圆角浮卡与极细发丝分隔线规范，统一承载模型状态胶囊、
/// 快捷示例词、生成进度条、阶段提示文案与「发送估算 / 停止生成」主按钮。
class CaptureOmniboxCard extends StatelessWidget {
  const CaptureOmniboxCard({
    super.key,
    required this.controller,
    required this.mealType,
    required this.query,
    required this.isDemo,
    required this.aiConfigured,
    required this.aiConfig,
    required this.legacyAiKey,
    required this.aiBusy,
    required this.isGenerating,
    required this.stageLabel,
    required this.hasAiSession,
    required this.hasAiResettable,
    required this.canResetAi,
    required this.invalidDrafts,
    required this.showExpandedAi,
    required this.hasReferencePhoto,
    required this.supportsVision,
    required this.onQueryChanged,
    required this.onClearQuery,
    required this.onPickSuggestion,
    required this.onOpenConfig,
    required this.onResetConversation,
    required this.onStopGenerating,
    required this.onExpandInvalidDrafts,
    required this.onSubmitAi,
  });

  final TextEditingController controller;
  final MealType mealType;
  final String query;
  final bool isDemo;
  final bool aiConfigured;
  final DeepSeekConfig? aiConfig;
  final bool legacyAiKey;
  final bool aiBusy;
  final bool isGenerating;
  final String stageLabel;
  final bool hasAiSession;
  final bool hasAiResettable;
  final bool canResetAi;
  final bool invalidDrafts;
  final bool showExpandedAi;
  final bool hasReferencePhoto;
  final bool supportsVision;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final ValueChanged<String> onPickSuggestion;
  final VoidCallback onOpenConfig;
  final VoidCallback onResetConversation;
  final VoidCallback onStopGenerating;
  final VoidCallback onExpandInvalidDrafts;
  final VoidCallback onSubmitAi;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部 AI 在线模型状态点与「设置 / 新对话」快捷胶囊
          if (aiConfigured) ...[
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onTap: aiBusy ? null : onOpenConfig,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.sageSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: tokens.sage,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                isDemo
                                    ? '离线演示'
                                    : '${aiConfig?.model ?? defaultDeepSeekModel}${aiConfig?.supportsVision == true ? " · 视觉" : ""}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.sage,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                BodyTraceSoftChip(
                  label: '设置',
                  fontSize: 11.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  onTap: aiBusy ? null : onOpenConfig,
                ),
                if (!hasAiSession && hasAiResettable) ...[
                  const SizedBox(width: 6),
                  BodyTraceSoftChip(
                    label: '新对话',
                    fontSize: 11.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    onTap: !canResetAi ? null : onResetConversation,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ] else if (legacyAiKey) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '旧密钥未绑定账号，请重新配置。',
                style: TextStyle(fontSize: 11.5, color: tokens.coral),
              ),
            ),
          ],

          // 核心无边框多行输入框：兼容自然语言描述与食物名即时检索
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, right: 8),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: aiConfigured ? tokens.blue : tokens.inkMuted,
                ),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('capture_omnibox_input'),
                  controller: controller,
                  enabled: !aiBusy,
                  minLines: 1,
                  maxLines: 4,
                  onChanged: onQueryChanged,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.45,
                    color: tokens.inkPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: hasReferencePhoto && supportsVision
                        ? '可补充份量或做法（选填），或直接看图估卡…'
                        : '输入吃了什么，或直接搜食物名…',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              if (query.isNotEmpty && !aiBusy)
                IconButton(
                  tooltip: '清空搜索',
                  visualDensity: VisualDensity.compact,
                  onPressed: onClearQuery,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: tokens.inkMuted,
                  ),
                ),
            ],
          ),

          // 空闲无会话时展示轻量化快捷输入示例胶囊
          if (aiConfigured &&
              !hasAiSession &&
              query.isEmpty &&
              !hasReferencePhoto) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in const ['牛肉面加卤蛋', '一杯豆浆', '一份鸡胸肉'])
                  BodyTraceSoftChip(
                    label: s,
                    fontSize: 11.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    onTap: aiBusy ? null : () => onPickSuggestion(s),
                  ),
              ],
            ),
          ],

          // 生成进行中的 4pt 极细丝线进度条
          if (isGenerating) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: tokens.pill,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
              ),
            ),
          ],
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 9),

          // 底部状态提示 + 炭黑主操作按钮
          Row(
            children: [
              Expanded(
                child: isGenerating && stageLabel.isNotEmpty
                    ? Text(
                        stageLabel,
                        key: const ValueKey('ai_stage_status_label'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: tokens.inkSecondary,
                        ),
                      )
                    : aiConfigured
                    ? Text(
                        'AI 仅生成草稿 · 核对后贴进${mealType.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      )
                    : GestureDetector(
                        onTap: aiBusy ? null : onOpenConfig,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  '配置 AI 模型与 Key 开启估算',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.blue,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: tokens.blue,
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: isGenerating
                    ? onStopGenerating
                    : aiBusy || (aiConfigured && invalidDrafts && showExpandedAi)
                    ? null
                    : () {
                        // 若草稿已折叠但存在待修正输入，点击优先展开草稿供用户核对
                        if (aiConfigured && invalidDrafts && !showExpandedAi) {
                          onExpandInvalidDrafts();
                          return;
                        }
                        onSubmitAi();
                      },
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  minimumSize: const Size(0, 36),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  isGenerating
                      ? '停止生成'
                      : aiConfigured
                      ? '发送估算'
                      : 'AI 估算',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
