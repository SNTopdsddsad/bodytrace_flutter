import 'package:flutter/material.dart';

import '../../../core/models/meal_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../food_widgets.dart';

/// 中国食物成分表无边框检索结果卡片。
///
/// 由完整食物库查找面板与一页融通输入台共同复用，展示可食部徽章、每 100g 热量及宏量营养素。
class ReferenceFoodSection extends StatelessWidget {
  const ReferenceFoodSection({
    super.key,
    required this.searching,
    required this.error,
    required this.items,
    required this.disabled,
    required this.onRetry,
    required this.onSelectItem,
  });

  final bool searching;
  final String? error;
  final List<ReferenceFoodItem> items;
  final bool disabled;
  final VoidCallback onRetry;
  final ValueChanged<ReferenceFoodItem> onSelectItem;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '中国食物成分表',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              Text(
                '点选输入克数',
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (searching)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: tokens.pill,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
              ),
            ),
          )
        else if (error != null)
          AiryCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    error!,
                    style: TextStyle(fontSize: 12.5, color: tokens.inkSecondary),
                  ),
                ),
                BodyTraceSoftChip(
                  label: '重新搜索',
                  onTap: onRetry,
                  fontSize: 12,
                ),
              ],
            ),
          )
        else if (items.isEmpty)
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Text(
              '参考库里没有匹配的食物',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
            ),
          )
        else
          AiryCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items) ...[
                  if (item != items.first) const Divider(),
                  InkWell(
                    onTap: disabled ? null : () => onSelectItem(item),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: tokens.inkPrimary,
                                        ),
                                      ),
                                    ),
                                    if (item.edible != null) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.blueSoft,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '可食部 ${item.edible}%',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: tokens.blue,
                                            fontFeatures: AppTheme.tabularNums,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if (item.category.trim().isNotEmpty)
                                      item.category.trim(),
                                    '每 100g · ${item.calories == null ? '无能量数据' : '${foodNumber(item.calories)} kcal'}',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkSecondary,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    '蛋白 ${foodNumber(item.protein)} · 碳水 ${foodNumber(item.carbs)} · 脂肪 ${foodNumber(item.fat)}g',
                                    if (item.dietaryFiber != null)
                                      '纤维 ${foodNumber(item.dietaryFiber)}g',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.inkMuted,
                                    fontFeatures: AppTheme.tabularNums,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          BodyTraceSoftChip(
                            label: '选克数',
                            backgroundColor: tokens.pill,
                            foregroundColor: tokens.inkPrimary,
                            fontSize: 12,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            onTap: disabled ? null : () => onSelectItem(item),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
