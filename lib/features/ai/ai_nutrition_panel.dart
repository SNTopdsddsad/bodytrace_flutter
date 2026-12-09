import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/nutrition_drafts.dart';
import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import 'widgets/ai_draft_card.dart';

export 'widgets/ai_draft_card.dart' show AiDraftCard, AiSourceBadge;

/// 当 AI 草稿保存个人库或记餐响应因网络超时处于未知态时，弹出的核对对账底部面板。
Future<void> reviewAiDraft(
  BuildContext context,
  BodyTraceController controller,
  NutritionDraft d,
) async {
  final chat = controller.ai;
  try {
    final isFood = d.status == DraftStatus.foodUnknown;
    final foods = isFood ? await controller.aiReviewFoods() : <FoodItem>[];
    final entries = isFood
        ? <MealEntry>[]
        : await controller.aiReviewMeals(d);
    if (!context.mounted || chat != controller.ai) return;
    final tokens = context.tokens;
    final answer = await showModalBottomSheet<Object>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => BodyTraceSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isFood
                  ? '在个人库核对「${d.food.name}」'
                  : '${d.targetDate} · ${d.targetMeal!.label}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isFood ? '请选择刚保存的食物，核对名称、品牌和营养。' : '核对「${d.food.name}」是否已经记入。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 12),
            if (foods.isNotEmpty || entries.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  color: tokens.canvas,
                  borderRadius: BorderRadius.circular(18),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    for (final f in foods) ...[
                      if (f != foods.first) const Divider(),
                      InkWell(
                        onTap: () => Navigator.pop(ctx, f),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      f.name,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.inkPrimary,
                                      ),
                                    ),
                                    if (f.brand?.isNotEmpty == true)
                                      Text(
                                        f.brand!,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Text(
                                '${NutritionMath.formatNumber(f.calories)} kcal/100g',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.inkSecondary,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    for (final e in entries) ...[
                      if (e != entries.first) const Divider(),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.name,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                            ),
                            Text(
                              '${NutritionMath.formatNumber(e.grams)}g · ${NutritionMath.formatNumber(e.calories)} kcal',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: tokens.inkSecondary,
                                fontFeatures: AppTheme.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 14),
            if (!isFood && entries.isNotEmpty) ...[
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确认已记入'),
              ),
              const SizedBox(height: 8),
            ],
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                BodyTraceSoftChip(
                  label: isFood ? '已核对，确认未保存' : '已核对，确认未记入',
                  onTap: () => Navigator.pop(ctx, false),
                ),
                BodyTraceSoftChip(
                  label: '稍后核对',
                  onTap: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (answer != null && context.mounted && chat == controller.ai) {
      controller.reconcileAi(
        d,
        saved: answer is FoodItem ? answer : null,
        mealFound: answer == true,
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('核对列表暂时无法加载，请稍后重试。')));
    }
  }
}

/// 可复用的 AI 对话回复、检索网页来源、追问快捷词与营养草稿卡片列表视图。
///
/// 通过精细化 `.select(...)` 仅监听业务日期、演示模式及 `aiRevision` / `sessionEpoch`，
/// 避免后台贴纸重生成或离线提示等无关状态发射导致已展开的草稿输入卡重建。
class AiDraftResultsView extends ConsumerStatefulWidget {
  const AiDraftResultsView({
    super.key,
    required this.meal,
    required this.onSendFollowUp,
  });

  final MealType meal;
  final ValueChanged<String> onSendFollowUp;

  @override
  ConsumerState<AiDraftResultsView> createState() => _AiDraftResultsViewState();
}

class _AiDraftResultsViewState extends ConsumerState<AiDraftResultsView> {
  bool _showHistory = false;
  bool _showSources = false;

  BodyTraceController get _ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  /// 将勾选的草稿批量或单条提交记入当前餐次（未来日期仅存入个人库）。
  Future<void> _commit(List<NutritionDraft> drafts) async {
    final meal = widget.meal;
    await _ctrl.commitAi(
      drafts,
      meal,
      sameMeal: () => mounted && widget.meal == meal,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (selectedDate, today, isDemo, _, _) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.selectedDate,
          s.today,
          s.isDemo,
          s.aiRevision,
          s.sessionEpoch,
        ),
      ),
    );
    final chat = _ctrl.ai;
    final busy = chat.writing || chat.generation != null;
    final future = BizDate.isFuture(selectedDate, referenceToday: today);
    final invalid = chat.drafts.any((d) => d.editable && !d.validInput);
    final selected = chat.drafts
        .where(
          (d) =>
              d.selected &&
              d.editable &&
              (!future || (d.personal == null && d.savedFood == null)),
        )
        .toList();

    if (chat.error.isEmpty && chat.history.isEmpty && chat.drafts.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chat.error.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.coralSoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    chat.error,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: tokens.coral,
                    ),
                  ),
                ),
                if (chat.input.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  BodyTraceSoftChip(
                    label: '重试',
                    backgroundColor: tokens.card,
                    foregroundColor: tokens.coral,
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    onTap: busy
                        ? null
                        : () => widget.onSendFollowUp(chat.input),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (chat.history.isNotEmpty) ...[
          AiryCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (chat.history.length > 2) ...[
                  GestureDetector(
                    onTap: () => setState(() => _showHistory = !_showHistory),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(
                            _showHistory
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 16,
                            color: tokens.inkMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '此前对话（${(chat.history.length - 2) ~/ 2} 轮）',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showHistory)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final turn in chat.history.take(
                            chat.history.length - 2,
                          ))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                turn['content'] ?? '',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: turn['role'] == 'user'
                                      ? tokens.inkPrimary
                                      : tokens.inkSecondary,
                                  fontWeight: turn['role'] == 'user'
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
                Text(
                  chat.history[chat.history.length - 2]['content'] ?? '',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  chat.reply,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: tokens.inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (isDemo)
                      AiSourceBadge(
                        label: chat.visionUsed
                            ? '来源 · 本机演示（看图估卡）'
                            : '来源 · 本机模拟数据',
                        backgroundColor: tokens.pill,
                        foregroundColor: tokens.inkSecondary,
                      )
                    else if (chat.sources.isNotEmpty)
                      GestureDetector(
                        onTap: () =>
                            setState(() => _showSources = !_showSources),
                        child: AiSourceBadge(
                          label:
                              '网页来源（${chat.sources.length}） ${_showSources ? '▴' : '▾'}',
                          backgroundColor: tokens.blueSoft,
                          foregroundColor: tokens.blue,
                        ),
                      )
                    else if (chat.searchWarning.isNotEmpty)
                      AiSourceBadge(
                        label: chat.searchWarning,
                        backgroundColor: tokens.honeySoft,
                        foregroundColor: tokens.inkSecondary,
                      )
                    else if (chat.webSearchUsed)
                      AiSourceBadge(
                        label: '本次网页搜索无结果，按模型与食物库估算',
                        backgroundColor: tokens.pill,
                        foregroundColor: tokens.inkMuted,
                      )
                    else if (chat.visionUsed)
                      AiSourceBadge(
                        label: '看图估算 · 模型与食物库',
                        backgroundColor: tokens.blueSoft,
                        foregroundColor: tokens.blue,
                      )
                    else
                      AiSourceBadge(
                        label: '模型与食物库估算',
                        backgroundColor: tokens.pill,
                        foregroundColor: tokens.inkSecondary,
                      ),
                  ],
                ),
                if (_showSources && chat.sources.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.canvas,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final s in chat.sources) ...[
                          if (s != chat.sources.first)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 6),
                              child: Divider(),
                            ),
                          Text(
                            s.title,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          SelectableText(
                            s.url,
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (chat.replies.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in chat.replies)
                        BodyTraceSoftChip(
                          label: s,
                          fontSize: 12,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          onTap: busy || invalid
                              ? null
                              : () => widget.onSendFollowUp(s),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        for (final d in chat.drafts)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AiDraftCard(
              key: ObjectKey(d),
              draft: d,
              busy: busy,
              future: future,
              meal: widget.meal,
              changed: _ctrl.notifyAi,
              commit: () => _commit([d]),
              review: () => reviewAiDraft(context, _ctrl, d),
            ),
          ),
        if (chat.drafts.where((d) => d.editable).length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: FilledButton(
              onPressed:
                  busy || selected.isEmpty || selected.any((d) => !d.validInput)
                  ? null
                  : () => _commit(selected),
              child: Text(
                future
                    ? '批量存入食物库（${selected.length} 项）'
                    : '批量记入已选（${selected.length} 项）',
              ),
            ),
          ),
      ],
    );
  }
}
