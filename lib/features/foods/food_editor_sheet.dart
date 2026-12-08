import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import '../../core/ai/deepseek_config.dart';
import '../ai/deepseek_config_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import 'food_widgets.dart';

typedef FoodEditorResult = ({FoodItem food, bool logNow});

Future<FoodEditorResult?> showFoodEditor(
  BuildContext context, {
  FoodItem? food,
  String initialName = '',
  MealType? mealType,
}) => showModalBottomSheet<FoodEditorResult>(
  context: context,
  enableDrag: food != null,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.tokens.card,
  builder: (_) =>
      _FoodEditor(food: food, initialName: initialName, mealType: mealType),
);

class _FoodEditor extends ConsumerStatefulWidget {
  const _FoodEditor({this.food, required this.initialName, this.mealType});
  final FoodItem? food;
  final String initialName;
  final MealType? mealType;
  @override
  ConsumerState<_FoodEditor> createState() => _FoodEditorState();
}

enum _Field {
  name('名称'),
  brand('品牌（选填）'),
  calories('热量（kcal）'),
  protein('蛋白质（g）'),
  carbs('碳水（g）'),
  fat('脂肪（g）'),
  serving('一份的克数（选填）');

  const _Field(this.label);
  final String label;
  bool get numeric => index >= calories.index;
}

class _FoodEditorState extends ConsumerState<_FoodEditor> {
  final _form = GlobalKey<FormState>();
  late final Map<_Field, TextEditingController> _inputs;
  bool _saving = false;
  String? _error;
  CancelToken? _prefill;
  String? _basis;
  final _edited = <_Field>{};

  @override
  void initState() {
    super.initState();
    final food = widget.food;
    final values = {
      _Field.name: food?.name ?? widget.initialName,
      _Field.brand: food?.brand,
      _Field.calories: food?.calories,
      _Field.protein: food?.protein,
      _Field.carbs: food?.carbs,
      _Field.fat: food?.fat,
      _Field.serving: food?.servingGrams,
    };
    _inputs = values.map(
      (key, value) =>
          MapEntry(key, TextEditingController(text: value?.toString() ?? '')),
    );
  }

  @override
  void dispose() {
    _prefill?.cancel();
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _cancelFill() {
    _prefill?.cancel();
    _prefill = null;
  }

  Future<void> _fill() async {
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final conversation = ctrl.ai;
    final name = _inputs[_Field.name]!.text.trim();
    final brand = _inputs[_Field.brand]!.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请先填写食物名称');
      return;
    }
    if (!ref.read(bodyTraceControllerProvider).isDemo &&
        ctrl.aiConfig == null) {
      await showDeepSeekConfig(context);
      return;
    }
    _cancelFill();
    final token = CancelToken();
    final initial = _inputs.map((key, input) => MapEntry(key, input.text));
    _edited.clear();
    setState(() {
      _prefill = token;
      _error = null;
      _basis = null;
    });
    try {
      final estimate = await ctrl.prefillAi(name, brand, token);
      if (!mounted || _prefill != token || token.isCancelled) return;
      final draft = estimate.items.single;
      final f = draft.food;
      final values = {
        _Field.calories: f.calories,
        _Field.protein: f.protein,
        _Field.carbs: f.carbs,
        _Field.fat: f.fat,
        _Field.serving: f.servingGrams ?? draft.grams,
      };
      for (final entry in values.entries) {
        if (!_edited.contains(entry.key) &&
            _inputs[entry.key]!.text == initial[entry.key]) {
          _inputs[entry.key]!.text = NutritionMath.formatNumber(entry.value);
        }
      }
      _basis = [
        draft.assumption,
        if (estimate.searchWarning != null &&
            estimate.searchWarning!.isNotEmpty)
          estimate.searchWarning!
        else if (!ref.read(bodyTraceControllerProvider).isDemo &&
            estimate.webSearchUsed &&
            estimate.sources.isEmpty)
          '网页搜索无结果',
      ].where((s) => s.trim().isNotEmpty).join(' ');
    } catch (e) {
      if (mounted && _prefill == token && ctrl.ai == conversation) {
        _error = e is AiError ? e.message : '帮填失败，请重试。';
      }
    } finally {
      if (mounted && _prefill == token) setState(() => _prefill = null);
    }
  }

  String? _validate(_Field field, String? raw) {
    final text = raw?.trim() ?? '';
    if (field == _Field.name) {
      return text.isEmpty || text.length > 100 ? '名称须为 1–100 字' : null;
    }
    if (field == _Field.brand) return text.length > 50 ? '品牌最多 50 字' : null;
    if (text.isEmpty && field != _Field.calories) return null;
    final value = double.tryParse(text);
    final (min, max) = switch (field) {
      _Field.calories => (0, 2000),
      _Field.serving => (1, 5000),
      _ => (0, 200),
    };
    return value == null || !value.isFinite || value < min || value > max
        ? '请输入 $min–$max 之间的数值'
        : null;
  }

  Future<void> _save(bool logNow) async {
    if (_saving || !_form.currentState!.validate()) return;
    _cancelFill();
    setState(() {
      _saving = true;
      _error = null;
    });
    String value(_Field field) => _inputs[field]!.text.trim();
    double? number(_Field field) => double.tryParse(value(field));
    final payload = FoodCreatePayload(
      name: value(_Field.name),
      brand: value(_Field.brand),
      calories: number(_Field.calories)!,
      protein: number(_Field.protein) ?? 0,
      carbs: number(_Field.carbs) ?? 0,
      fat: number(_Field.fat) ?? 0,
      servingGrams: number(_Field.serving),
    );
    try {
      final controller = ref.read(bodyTraceControllerProvider.notifier);
      final food = widget.food;
      if (food != null) {
        final patch = FoodPatchPayload.changes(food, payload);
        if (patch.toJson().isNotEmpty) {
          await controller.updateFood(food.id, patch);
        }
        if (mounted) Navigator.pop(context, (food: food, logNow: false));
      } else {
        final created = await controller.createFood(payload);
        if (mounted) Navigator.pop(context, (food: created, logNow: logNow));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = foodErrorMessage(error);
        });
      }
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    final food = widget.food!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${food.name}」？'),
        content: const Text('已记录的历史饮食会保留当时的名称和营养快照。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('确认删除', style: TextStyle(color: ctx.tokens.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(bodyTraceControllerProvider.notifier).deleteFood(food.id);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = foodErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bodyTraceControllerProvider);
    final busy = _saving || state.foodWriteBusy;
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
    return PopScope(
      canPop: !busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            widget.food == null ? '新建自定义食物' : '编辑食物',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          for (final field in _Field.values) ...[
                            const SizedBox(height: 10),
                            if (field == _Field.calories) ...[
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.auto_awesome),
                                  label: Text(
                                    _prefill == null ? 'AI 帮填' : '取消帮填',
                                  ),
                                  onPressed: busy
                                      ? null
                                      : _prefill == null
                                      ? _fill
                                      : () => setState(_cancelFill),
                                ),
                              ),
                              if (_basis != null) Text(_basis!),
                              const Padding(
                                padding: EdgeInsets.only(bottom: 8),
                                child: Text('每 100g 的营养'),
                              ),
                            ],
                            TextFormField(
                              enabled: !busy,
                              controller: _inputs[field],
                              onChanged: (_) {
                                if (field == _Field.name ||
                                    field == _Field.brand) {
                                  setState(() {
                                    _cancelFill();
                                    _basis = null;
                                  });
                                } else {
                                  _edited.add(field);
                                }
                              },
                              validator: (text) => _validate(field, text),
                              keyboardType: field.numeric
                                  ? const TextInputType.numberWithOptions(
                                      decimal: true,
                                    )
                                  : TextInputType.text,
                              textInputAction: field == _Field.serving
                                  ? TextInputAction.done
                                  : TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: field.label,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (_error != null)
                  Text(_error!, style: TextStyle(color: context.tokens.coral)),
                const SizedBox(height: 12),
                if (busy) const LinearProgressIndicator(),
                FilledButton(
                  onPressed: busy ? null : () => _save(false),
                  child: Text(widget.food == null ? '存入食物库' : '保存修改'),
                ),
                if (widget.mealType != null)
                  TextButton(
                    onPressed: busy || future ? null : () => _save(true),
                    child: Text('存入并记入${widget.mealType!.label}'),
                  ),
                if (widget.food != null)
                  TextButton(
                    onPressed: busy ? null : _delete,
                    child: Text(
                      '删除食物',
                      style: TextStyle(color: context.tokens.coral),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
