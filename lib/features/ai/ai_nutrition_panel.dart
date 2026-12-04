import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ai/deepseek_config.dart';
import '../../core/ai/nutrition_drafts.dart';
import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import 'deepseek_config_sheet.dart';

class AiNutritionPanel extends ConsumerStatefulWidget {
  const AiNutritionPanel({super.key, required this.meal});
  final MealType meal;
  @override
  ConsumerState<AiNutritionPanel> createState() => _PanelState();
}

class _PanelState extends ConsumerState<AiNutritionPanel> {
  final input = TextEditingController();
  BodyTraceController get ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);
  @override
  void initState() {
    super.initState();
    input.text = ctrl.ai.input;
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> send(String text) async {
    final chat = ctrl.ai;
    input.text = text;
    FocusScope.of(context).unfocus();
    await ctrl.sendAi(text);
    if (mounted && chat == ctrl.ai) input.text = chat.input;
  }

  Future<void> commit(List<NutritionDraft> drafts) async {
    final meal = widget.meal;
    await ctrl.commitAi(
      drafts,
      meal,
      sameMeal: () => mounted && widget.meal == meal,
    );
  }

  Future<void> review(NutritionDraft d) async {
    final controller = ctrl, chat = controller.ai;
    try {
      final isFood = d.status == DraftStatus.foodUnknown;
      final foods = isFood ? await controller.aiReviewFoods() : <FoodItem>[];
      final entries = isFood
          ? <MealEntry>[]
          : await controller.aiReviewMeals(d);
      if (!mounted || chat != controller.ai) return;
      final answer = await showModalBottomSheet<Object>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: context.tokens.card,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                isFood
                    ? '在个人库核对「${d.food.name}」'
                    : '${d.targetDate} · ${d.targetMeal!.label}',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              Text(
                isFood ? '请选择刚保存的食物，核对名称、品牌和营养。' : '核对「${d.food.name}」是否已经记入。',
              ),
              for (final f in foods)
                ListTile(
                  title: Text(f.name),
                  subtitle: Text(
                    '${f.brand ?? ""} · ${f.calories} kcal / 100g',
                  ),
                  onTap: () => Navigator.pop(ctx, f),
                ),
              for (final e in entries)
                ListTile(
                  title: Text(e.name),
                  subtitle: Text('${e.grams}g · ${e.calories} kcal'),
                ),
              if (!isFood && entries.isNotEmpty)
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('确认已记入'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(isFood ? '已核对，确认未保存' : '已核对，确认未记入'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('稍后核对'),
              ),
            ],
          ),
        ),
      );
      if (answer != null && mounted && chat == controller.ai) {
        controller.reconcileAi(
          d,
          saved: answer is FoodItem ? answer : null,
          mealFound: answer == true,
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('核对列表暂时无法加载，请稍后重试。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bodyTraceControllerProvider);
    final chat = ctrl.ai, busy = chat.writing || chat.generation != null;
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
    if (!state.isDemo && !state.deepSeekKeyConfigured) {
      return AiryCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '用自己的 DeepSeek Key 估算营养',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              '饮食描述与相关食物资料直连 DeepSeek 官方。密钥仅加密存于本机，退出时清除。网页搜索有结果按次计费，模型按用量计费。',
            ),
            if (ctrl.legacyAiKey) const Text('旧密钥未绑定账号，请重新配置。'),
            FilledButton(
              onPressed: () => showDeepSeekConfig(context),
              child: const Text('配置 DeepSeek Key'),
            ),
          ],
        ),
      );
    }
    final invalid = chat.drafts.any((d) => d.editable && !d.validInput);
    final selected = chat.drafts
        .where(
          (d) =>
              d.selected &&
              d.editable &&
              (!future || (d.personal == null && d.savedFood == null)),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              state.isDemo
                  ? '离线演示'
                  : ctrl.aiConfig?.model ?? defaultDeepSeekModel,
            ),
            TextButton(
              onPressed: busy ? null : () => showDeepSeekConfig(context),
              child: const Text('设置'),
            ),
            TextButton(
              onPressed:
                  busy ||
                      chat.drafts.any(
                        (d) =>
                            d.status == DraftStatus.foodUnknown ||
                            d.status == DraftStatus.mealUnknown,
                      )
                  ? null
                  : () {
                      ctrl.newAiConversation();
                      input.clear();
                    },
              child: const Text('新对话'),
            ),
          ],
        ),
        if (future) const Text('未来日期不可记餐，仅可将草稿存入我的食物库'),
        AiryCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: input,
                enabled: !busy,
                minLines: 2,
                maxLines: 5,
                onChanged: (s) => chat.input = s,
                decoration: const InputDecoration(
                  labelText: '说说吃了什么',
                  hintText: '中午一碗兰州牛肉面加一个卤蛋',
                ),
              ),
              if (chat.history.isEmpty)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final s in ['牛肉面加卤蛋', '一杯豆浆', '一份鸡胸肉'])
                      ActionChip(
                        label: Text(s),
                        onPressed: busy
                            ? null
                            : () {
                                input.text = s;
                                chat.input = s;
                              },
                      ),
                  ],
                ),
              FilledButton(
                onPressed: chat.generation != null
                    ? ctrl.stopAi
                    : chat.writing || invalid
                    ? null
                    : () => send(input.text),
                child: Text(chat.generation != null ? '停止生成' : '发送估算'),
              ),
            ],
          ),
        ),
        if (chat.error.isNotEmpty)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(chat.error, style: TextStyle(color: context.tokens.coral)),
              if (chat.input.isNotEmpty)
                TextButton(
                  onPressed: busy ? null : () => send(chat.input),
                  child: const Text('重试'),
                ),
            ],
          ),
        if (chat.history.isNotEmpty) ...[
          const SizedBox(height: 14),
          if (chat.history.length > 2)
            ExpansionTile(
              title: const Text('此前对话'),
              children: [
                for (final turn in chat.history.take(chat.history.length - 2))
                  ListTile(dense: true, title: Text(turn['content'] ?? '')),
              ],
            ),
          Text(
            chat.history[chat.history.length - 2]['content'] ?? '',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(chat.reply),
          if (state.isDemo)
            const Text('来源 · 本机模拟数据')
          else if (chat.sources.isEmpty)
            const Text('本次网页搜索无结果，按常识估算')
          else
            ExpansionTile(
              title: Text('网页来源（${chat.sources.length}）'),
              children: [
                for (final s in chat.sources)
                  ListTile(
                    title: Text(s.title),
                    subtitle: SelectableText(s.url),
                  ),
              ],
            ),
          Wrap(
            spacing: 6,
            children: [
              for (final s in chat.replies)
                ActionChip(
                  label: Text(s),
                  onPressed: busy || invalid ? null : () => send(s),
                ),
            ],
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
              changed: ctrl.notifyAi,
              commit: () => commit([d]),
              review: () => review(d),
            ),
          ),
        if (chat.drafts.where((d) => d.editable).length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton(
              onPressed:
                  busy || selected.isEmpty || selected.any((d) => !d.validInput)
                  ? null
                  : () => commit(selected),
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

  Widget field(
    DraftField key,
    String label,
    String initial,
    double? min,
    double? max,
    void Function(String) update,
  ) => TextFormField(
    initialValue: d.invalidInputs[key] ?? initial,
    enabled: !widget.busy,
    keyboardType: min == null
        ? TextInputType.text
        : const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      errorText: d.invalidInputs.containsKey(key)
          ? '请填写有效${min == null ? "名称" : "数值（$min–$max）"}'
          : null,
    ),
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
  void basis(DraftField key, String value) {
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
    final f = d.food;
    final status = switch (d.status) {
      DraftStatus.foodUnknown => '食物保存待核对',
      DraftStatus.mealUnknown => '记餐结果待核对',
      DraftStatus.stored => '已存入我的食物库',
      DraftStatus.logged => d.message ?? '已记入',
      _ => d.message ?? '未提交',
    };
    return AiryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (d.editable)
                Checkbox(
                  value: d.selected,
                  onChanged: widget.busy
                      ? null
                      : (v) {
                          d.selected = v == true;
                          widget.changed();
                        },
                ),
              Expanded(
                child: Text(
                  f.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                d.source == 'personal'
                    ? '我的食物库'
                    : d.source == 'reference'
                    ? '成分表'
                    : 'AI 估算',
              ),
            ],
          ),
          Text(d.assumption),
          if (d.editable) ...[
            field(
              DraftField.grams,
              '食用克数',
              NutritionMath.formatNumber(d.grams),
              1,
              5000,
              (s) => d.grams = double.parse(s),
            ),
            Row(
              children: [
                for (final pair in [
                  ('kcal', f.calories),
                  ('蛋白 g', f.protein),
                  ('碳水 g', f.carbs),
                  ('脂肪 g', f.fat),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        children: [
                          Text(
                            pair.$1,
                            style: TextStyle(
                              fontSize: 11,
                              color: context.tokens.inkMuted,
                            ),
                          ),
                          Text(
                            NutritionMath.formatNumber(
                              NutritionMath.scaleFromPer100g(pair.$2, d.grams),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: const Text('调整每 100g 基准'),
            ),
            Visibility(
              visible: expanded,
              maintainState: true,
              child: Column(
                children: [
                  field(
                    DraftField.name,
                    '食物名称',
                    f.name,
                    null,
                    null,
                    (s) => basis(DraftField.name, s),
                  ),
                  for (final row in [
                    ('热量 kcal', DraftField.calories, f.calories, 2000.0),
                    ('蛋白质 g', DraftField.protein, f.protein, 200.0),
                    ('碳水 g', DraftField.carbs, f.carbs, 200.0),
                    ('脂肪 g', DraftField.fat, f.fat, 200.0),
                  ])
                    field(
                      row.$2,
                      row.$1,
                      NutritionMath.formatNumber(row.$3),
                      0,
                      row.$4,
                      (s) => basis(row.$2, s),
                    ),
                ],
              ),
            ),
            if (d.personal == null && d.savedFood == null && !widget.future)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('同时存入我的食物库'),
                value: d.saveToLibrary,
                onChanged: widget.busy
                    ? null
                    : (v) {
                        d.saveToLibrary = v;
                        widget.changed();
                      },
              ),
            if (!widget.future || (d.personal == null && d.savedFood == null))
              FilledButton(
                onPressed: widget.busy || !d.validInput ? null : widget.commit,
                child: Text(
                  widget.future ? '仅存入食物库' : '记入${widget.meal.label}',
                ),
              ),
          ],
          Text(status),
          if (d.status == DraftStatus.foodUnknown ||
              d.status == DraftStatus.mealUnknown)
            TextButton(
              onPressed: widget.busy ? null : widget.review,
              child: Text(
                d.status == DraftStatus.foodUnknown ? '查看个人库' : '查看该餐日记',
              ),
            ),
        ],
      ),
    );
  }
}
