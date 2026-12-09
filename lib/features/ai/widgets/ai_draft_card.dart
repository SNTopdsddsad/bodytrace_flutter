import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/ai/nutrition_drafts.dart';
import '../../../core/config/app_config.dart';
import '../../../core/models/meal_models.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// AI 估算来源与检索提示胶囊微标。
class AiSourceBadge extends StatelessWidget {
  const AiSourceBadge({
    super.key,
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

/// 单条可核对、可编辑克数与每 100g 营养基准的 AI 饮食草稿卡片。
///
/// 支持勾选参与批量入账、单条直接记入餐次、可选同步存入个人食物库，以及异常态幂等核对。
class AiDraftCard extends StatefulWidget {
  const AiDraftCard({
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
  final bool busy;
  final bool future;
  final MealType meal;
  final VoidCallback changed;
  final VoidCallback commit;
  final VoidCallback review;

  @override
  State<AiDraftCard> createState() => _AiDraftCardState();
}

class _AiDraftCardState extends State<AiDraftCard> {
  late bool _expanded;
  NutritionDraft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    // 若每 100g 基准字段存在非法输入，初始自动展开基准编辑面板
    _expanded = _draft.invalidInputs.keys.any(
      (field) => field != DraftField.grams,
    );
  }

  /// 构建带区间校验与实时错误提示的草稿输入字段。
  Widget _basisField(
    DraftField key,
    String label,
    String initial,
    double? min,
    double? max,
    void Function(String) update, {
    String? suffixText,
  }) => BodyTraceLabeledField(
    fieldKey: ValueKey('draft_${_draft.id}_${key.name}'),
    label: label,
    initialValue: _draft.invalidInputs[key] ?? initial,
    enabled: !widget.busy,
    compact: true,
    tabularNumbers: min != null,
    suffixText: suffixText,
    keyboardType: min == null
        ? TextInputType.text
        : const TextInputType.numberWithOptions(decimal: true),
    errorText: _draft.invalidInputs.containsKey(key)
        ? '请填写有效${min == null ? "名称" : "数值（$min–$max）"}'
        : null,
    onChanged: (text) {
      final n = double.tryParse(text);
      final valid = min == null
          ? text.trim().isNotEmpty && text.trim().length <= 100
          : n != null && n.isFinite && n >= min && n <= max!;
      if (valid) {
        _draft.invalidInputs.remove(key);
        update(text);
      } else {
        _draft.invalidInputs[key] = text;
      }
      widget.changed();
    },
  );

  /// 更新当前草稿每 100g 基准营养快照。
  void _updateBasis(DraftField key, String value) {
    final f = _draft.food;
    _draft.food = FoodCreatePayload(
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
    final d = _draft;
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
                        AiSourceBadge(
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
                    label: _expanded ? '收起每 100g 基准' : '调整每 100g 基准',
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    onTap: () => setState(() => _expanded = !_expanded),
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
              visible: _expanded,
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
