import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/nutrition_drafts.dart';
import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';

/// Shared review bottom sheet for reconciling unconfirmed AI food/meal writes.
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

/// Reusable AI reply, sources, quick follow-up chips, and editable nutrition
/// draft cards. Used inside both [AiNutritionPanel] and the unified capture flow.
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
    final state = ref.watch(bodyTraceControllerProvider);
    final chat = _ctrl.ai;
    final busy = chat.writing || chat.generation != null;
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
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
                    onTap: busy ? null : () => widget.onSendFollowUp(chat.input),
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
                  if (_showHistory) ...[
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
                    if (state.isDemo)
                      _SourceBadge(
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
                        child: _SourceBadge(
                          label:
                              '网页来源（${chat.sources.length}） ${_showSources ? '▴' : '▾'}',
                          backgroundColor: tokens.blueSoft,
                          foregroundColor: tokens.blue,
                        ),
                      )
                    else if (chat.searchWarning.isNotEmpty)
                      _SourceBadge(
                        label: chat.searchWarning,
                        backgroundColor: tokens.honeySoft,
                        foregroundColor: tokens.inkSecondary,
                      )
                    else if (chat.webSearchUsed)
                      _SourceBadge(
                        label: '本次网页搜索无结果，按模型与食物库估算',
                        backgroundColor: tokens.pill,
                        foregroundColor: tokens.inkMuted,
                      )
                    else if (chat.visionUsed)
                      _SourceBadge(
                        label: '看图估算 · 模型与食物库',
                        backgroundColor: tokens.blueSoft,
                        foregroundColor: tokens.blue,
                      )
                    else
                      _SourceBadge(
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
            child: _DraftCard(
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

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: foregroundColor,
        ),
      ),
    );
  }
}

class _DraftCard extends StatefulWidget {
  const _DraftCard({
    super.key,
    required this.draft,
    required this.busy,
    required this.future,
    required this.meal,
    required this.changed,
    required this.commit,
    required this.review,
  });
  final NutritionDraft draft;
  final bool busy, future;
  final MealType meal;
  final VoidCallback changed, commit, review;
  @override
  State<_DraftCard> createState() => _DraftCardState();
}

class _DraftCardState extends State<_DraftCard> {
  late bool expanded;
  NutritionDraft get d => widget.draft;

  @override
  void initState() {
    super.initState();
    expanded = d.invalidInputs.keys.any((field) => field != DraftField.grams);
  }

  Widget _basisField(
    DraftField key,
    String label,
    String initial,
    double? min,
    double? max,
    void Function(String) update, {
    String? suffixText,
  }) => BodyTraceLabeledField(
    fieldKey: ValueKey('draft_${d.id}_${key.name}'),
    label: label,
    initialValue: d.invalidInputs[key] ?? initial,
    enabled: !widget.busy,
    compact: true,
    tabularNumbers: min != null,
    suffixText: suffixText,
    keyboardType: min == null
        ? TextInputType.text
        : const TextInputType.numberWithOptions(decimal: true),
    errorText: d.invalidInputs.containsKey(key)
        ? '请填写有效${min == null ? "名称" : "数值（$min–$max）"}'
        : null,
    onChanged: (text) {
      final n = double.tryParse(text);
      final valid = min == null
          ? text.trim().isNotEmpty && text.trim().length <= 100
          : n != null && n.isFinite && n >= min && n <= max!;
      if (valid) {
        d.invalidInputs.remove(key);
        update(text);
      } else {
        d.invalidInputs[key] = text;
      }
      widget.changed();
    },
  );

  void _updateBasis(DraftField key, String value) {
    final f = d.food;
    d.food = FoodCreatePayload(
      name: key == DraftField.name ? value.trim() : f.name,
      calories: key == DraftField.calories ? double.parse(value) : f.calories,
      protein: key == DraftField.protein ? double.parse(value) : f.protein,
      carbs: key == DraftField.carbs ? double.parse(value) : f.carbs,
      fat: key == DraftField.fat ? double.parse(value) : f.fat,
      servingGrams: f.servingGrams,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final f = d.food;
    final (sourceLabel, sourceBg, sourceFg) = switch (d.source) {
      'personal' => ('我的食物库', tokens.sageSoft, tokens.sage),
      'reference' => ('成分表', tokens.blueSoft, tokens.blue),
      _ => ('AI 估算', tokens.honeySoft, tokens.inkSecondary),
    };
    final status = switch (d.status) {
      DraftStatus.foodUnknown => '食物保存待核对',
      DraftStatus.mealUnknown => '记餐结果待核对',
      DraftStatus.stored => '已存入我的食物库',
      DraftStatus.logged => d.message ?? '已记入',
      _ => d.message,
    };
    final isWarning =
        d.status == DraftStatus.foodUnknown ||
        d.status == DraftStatus.mealUnknown;
    final isDone =
        d.status == DraftStatus.logged || d.status == DraftStatus.stored;

    String scaled(double per100) => NutritionMath.formatNumber(
      NutritionMath.scaleFromPer100g(per100, d.grams),
    );

    return AiryCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d.editable) ...[
                Semantics(
                  checked: d.selected,
                  enabled: !widget.busy,
                  label: '选择${f.name}',
                  child: GestureDetector(
                    onTap: widget.busy
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            d.selected = !d.selected;
                            widget.changed();
                          },
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10, bottom: 8),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 22,
                        height: 22,
                        margin: const EdgeInsets.only(top: 1),
                        decoration: BoxDecoration(
                          color: d.selected ? tokens.charcoal : tokens.pill,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: d.selected
                            ? Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: tokens.inkOnDark,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ] else if (isDone) ...[
                Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(top: 1, right: 10),
                  decoration: BoxDecoration(
                    color: tokens.sageSoft,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.check_rounded,
                    size: 14,
                    color: tokens.sage,
                  ),
                ),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            f.name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _SourceBadge(
                          label: sourceLabel,
                          backgroundColor: sourceBg,
                          foregroundColor: sourceFg,
                        ),
                      ],
                    ),
                    if (d.assumption.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        d.assumption,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          BodyTraceNutritionStrip(
            calories: scaled(f.calories),
            protein: scaled(f.protein),
            carbs: scaled(f.carbs),
            fat: scaled(f.fat),
          ),
          if (d.editable) ...[
            const SizedBox(height: 12),
            _basisField(
              DraftField.grams,
              '食用克数',
              NutritionMath.formatNumber(d.grams),
              1,
              5000,
              (s) => d.grams = double.parse(s),
              suffixText: 'g',
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  BodyTraceSoftChip(
                    label: expanded ? '收起每 100g 基准' : '调整每 100g 基准',
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    onTap: () => setState(() => expanded = !expanded),
                  ),
                  if (!widget.future ||
                      (d.personal == null && d.savedFood == null))
                    FilledButton(
                      onPressed: widget.busy || !d.validInput
                          ? null
                          : widget.commit,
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
                        widget.future ? '仅存入食物库' : '记入${widget.meal.label}',
                      ),
                    ),
                ],
              ),
            ),
            Visibility(
              visible: expanded,
              maintainState: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(),
                    const SizedBox(height: 12),
                    _basisField(
                      DraftField.name,
                      '食物名称',
                      f.name,
                      null,
                      null,
                      (s) => _updateBasis(DraftField.name, s),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _basisField(
                            DraftField.calories,
                            '热量 kcal',
                            NutritionMath.formatNumber(f.calories),
                            0,
                            2000,
                            (s) => _updateBasis(DraftField.calories, s),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _basisField(
                            DraftField.protein,
                            '蛋白质 g',
                            NutritionMath.formatNumber(f.protein),
                            0,
                            200,
                            (s) => _updateBasis(DraftField.protein, s),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _basisField(
                            DraftField.carbs,
                            '碳水 g',
                            NutritionMath.formatNumber(f.carbs),
                            0,
                            200,
                            (s) => _updateBasis(DraftField.carbs, s),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _basisField(
                            DraftField.fat,
                            '脂肪 g',
                            NutritionMath.formatNumber(f.fat),
                            0,
                            200,
                            (s) => _updateBasis(DraftField.fat, s),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (d.personal == null && d.savedFood == null && !widget.future) ...[
              const SizedBox(height: 10),
              GestureDetector(
                onTap: widget.busy
                    ? null
                    : () {
                        d.saveToLibrary = !d.saveToLibrary;
                        widget.changed();
                      },
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '同时存入我的食物库',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: d.saveToLibrary,
                        activeTrackColor: tokens.charcoal,
                        activeThumbColor: tokens.inkOnDark,
                        inactiveTrackColor: tokens.pillMuted,
                        onChanged: widget.busy
                            ? null
                            : (v) {
                                d.saveToLibrary = v;
                                widget.changed();
                              },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
          if (status != null && status.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    status,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isWarning
                          ? tokens.coral
                          : isDone
                          ? tokens.sage
                          : tokens.inkMuted,
                    ),
                  ),
                ),
                if (isWarning)
                  BodyTraceSoftChip(
                    label: d.status == DraftStatus.foodUnknown
                        ? '查看个人库'
                        : '查看该餐日记',
                    backgroundColor: tokens.coralSoft,
                    foregroundColor: tokens.coral,
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    onTap: widget.busy ? null : widget.review,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
