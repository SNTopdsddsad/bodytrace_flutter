import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/media/meal_gallery.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';
import '../ai/ai_nutrition_panel.dart';
import '../foods/food_lookup_panel.dart';
import 'meal_photo_camera.dart';
import 'meal_reuse_panel.dart';

enum _CaptureMode { camera, input }

enum _InputMode { ai, library, history, manual }

class _QuickFoodPreset {
  const _QuickFoodPreset({
    required this.name,
    required this.grams,
    required this.kcal100,
    required this.protein100,
    required this.carbs100,
    required this.fat100,
  });

  final String name;
  final double grams;
  final double kcal100;
  final double protein100;
  final double carbs100;
  final double fat100;
}

const _presets = <_QuickFoodPreset>[
  _QuickFoodPreset(
    name: '鲜肉生煎包',
    grams: 120,
    kcal100: 266,
    protein100: 12.6,
    carbs100: 32.0,
    fat100: 9.8,
  ),
  _QuickFoodPreset(
    name: '鸡胸肉蔬菜沙拉',
    grams: 280,
    kcal100: 173,
    protein100: 15.0,
    carbs100: 10.2,
    fat100: 5.1,
  ),
  _QuickFoodPreset(
    name: '炙烤三文鱼配青柠',
    grams: 220,
    kcal100: 279,
    protein100: 21.3,
    carbs100: 10.9,
    fat100: 12.0,
  ),
  _QuickFoodPreset(
    name: '冰美式 / 燕麦拿铁',
    grams: 300,
    kcal100: 42,
    protein100: 1.4,
    carbs100: 6.2,
    fat100: 1.2,
  ),
];

/// Screens 02 (一拍即贴相机) & 03 (AI 补记).
class QuickCaptureScreen extends ConsumerStatefulWidget {
  const QuickCaptureScreen({
    super.key,
    this.initialMealType,
    this.openHistory = false,
    this.openLibrary = false,
    this.openAi = false,
    this.recoveredGallery,
  });
  final MealType? initialMealType;
  final bool openHistory;
  final bool openLibrary;
  final bool openAi;
  final RecoveredMealGallery? recoveredGallery;

  @override
  ConsumerState<QuickCaptureScreen> createState() => _QuickCaptureScreenState();
}

class _QuickCaptureScreenState extends ConsumerState<QuickCaptureScreen> {
  late _CaptureMode _mode;
  late _InputMode _input;
  late MealType _mealType;
  final _nameCtrl = TextEditingController();
  final _gramsCtrl = TextEditingController(text: '200');
  final _kcalCtrl = TextEditingController(text: '165');
  final _proteinCtrl = TextEditingController(text: '14');
  final _carbsCtrl = TextEditingController(text: '18');
  final _fatCtrl = TextEditingController(text: '5');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The previous meal's nutrition action belongs to the journal it was shown on.
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.removeCurrentSnackBar();
    });
    _mode = widget.openHistory || widget.openLibrary || widget.openAi
        ? _CaptureMode.input
        : _CaptureMode.camera;
    _input = widget.openHistory
        ? _InputMode.history
        : widget.openLibrary
        ? _InputMode.library
        : _InputMode.ai;
    final hour = DateTime.now().toUtc().add(AppConfig.appUtcOffset).hour;
    _mealType =
        widget.initialMealType ??
        switch (hour) {
          >= 5 && < 11 => MealType.breakfast,
          >= 11 && < 15 => MealType.lunch,
          >= 17 && < 21 => MealType.dinner,
          _ => MealType.snack,
        };
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _gramsCtrl.dispose();
    _kcalCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(_QuickFoodPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _nameCtrl.text = preset.name;
      _gramsCtrl.text = preset.grams.round().toString();
      _kcalCtrl.text = preset.kcal100.round().toString();
      _proteinCtrl.text = NutritionMath.formatNumber(preset.protein100);
      _carbsCtrl.text = NutritionMath.formatNumber(preset.carbs100);
      _fatCtrl.text = NutritionMath.formatNumber(preset.fat100);
    });
  }

  Future<void> _saveMeal() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    final grams = double.tryParse(_gramsCtrl.text.trim());
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    final protein = double.tryParse(_proteinCtrl.text.trim()) ?? 0;
    final carbs = double.tryParse(_carbsCtrl.text.trim()) ?? 0;
    final fat = double.tryParse(_fatCtrl.text.trim()) ?? 0;

    if (name.isEmpty ||
        grams == null ||
        grams < 1 ||
        grams > 5000 ||
        kcal == null ||
        kcal < 0 ||
        kcal > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写食物名称、克数（1-5000）与每 100g 热量（0-2000）。')),
      );
      return;
    }

    final session = ref.read(bodyTraceControllerProvider);
    final route = ModalRoute.of(context);
    String? unconfirmed;
    setState(() => _saving = true);
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .logQuickSnapshotMeal(
            mealType: _mealType,
            name: name,
            grams: grams,
            caloriesPer100g: kcal,
            proteinPer100g: protein,
            carbsPer100g: carbs,
            fatPer100g: fat,
          );
    } on MealSaveUnconfirmed catch (error) {
      unconfirmed = error.message;
    } catch (error) {
      if (!mounted || route?.isCurrent != true) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存失败：$error')));
      return;
    }
    if (!mounted || route?.isCurrent != true) return;
    final current = ref.read(bodyTraceControllerProvider);
    if (session.mode != current.mode ||
        session.user?.id != current.user?.id ||
        session.baseUrl != current.baseUrl) {
      return;
    }
    if (unconfirmed == null) HapticFeedback.lightImpact();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop(true);
    messenger.showSnackBar(SnackBar(content: Text(unconfirmed ?? '餐食已保存')));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final writing =
        _saving ||
        state.mealCopyBusy ||
        state.foodWriteBusy ||
        ref.read(bodyTraceControllerProvider.notifier).ai.writing;

    return AmbientScaffold(
      wash: _mode == _CaptureMode.camera
          ? AmbientWash.yellow
          : AmbientWash.blue,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              // Top bar: close + SegmentedPill (相机 | 输入)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: tokens.inkPrimary,
                        ),
                        tooltip: '关闭',
                      ),
                    ),
                    AbsorbPointer(
                      absorbing: writing,
                      child: SegmentedPill<_CaptureMode>(
                        style: SegmentedPillStyle.lightActive,
                        selected: _mode,
                        onChanged: (next) => setState(() => _mode = next),
                        items: const [
                          (_CaptureMode.camera, '相机'),
                          (_CaptureMode.input, '输入'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: _mode == _CaptureMode.camera
                    ? MealPhotoCamera(
                        key: ValueKey((
                          state.selectedDate,
                          state.photoGeneration,
                        )),
                        mealType: _mealType,
                        recoveredGallery: widget.recoveredGallery,
                        onMealChanged: (type) =>
                            setState(() => _mealType = type),
                        onFinished: _finishPhotos,
                      )
                    : _buildInputBody(tokens, state, writing),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _finishPhotos(MealPhotoSlot slot, MealPhotoBatchResult result) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    navigator.pop(true);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          [
            if (result.saved > 0)
              '${result.saved} 张餐照已贴进${slot.mealType.label}',
            if (result.message != null) result.message!,
          ].join('。'),
        ),
        action: result.saved == 0
            ? null
            : SnackBarAction(
                label: '顺手记营养',
                onPressed: () {
                  if (!navigator.mounted ||
                      !controller.isPhotoSlotCurrent(slot)) {
                    return;
                  }
                  navigator.push(
                    MaterialPageRoute<bool>(
                      builder: (_) => QuickCaptureScreen(
                        initialMealType: slot.mealType,
                        openAi: true,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildInputBody(
    BodyTraceTokens tokens,
    BodyTraceState state,
    bool writing,
  ) {
    final selectedDate = state.selectedDate;
    final future = BizDate.isFuture(selectedDate, referenceToday: state.today);
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Text(
              '${BizDate.displayMonthDay(selectedDate)} · ${_mealType.label}',
              style: TextStyle(
                fontSize: 12,
                color: tokens.inkMuted,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Meal slot selector
          Center(
            child: Wrap(
              spacing: 8,
              children: [
                for (final type in MealType.values)
                  ChoiceChip(
                    label: Text(type.label),
                    selected: _mealType == type,
                    showCheckmark: false,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    selectedColor: tokens.charcoal,
                    backgroundColor: tokens.card.withValues(alpha: 0.9),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _mealType == type
                          ? tokens.inkOnDark
                          : tokens.inkSecondary,
                    ),
                    onSelected: writing
                        ? null
                        : (_) => setState(() => _mealType = type),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          Center(
            child: AbsorbPointer(
              absorbing: writing,
              child: SegmentedPill<_InputMode>(
                selected: _input,
                onChanged: (value) => setState(() => _input = value),
                items: const [
                  (_InputMode.ai, 'AI 估算'),
                  (_InputMode.library, '查库'),
                  (_InputMode.history, '复用'),
                  (_InputMode.manual, '手动'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (future && _input != _InputMode.ai) const Text('不能记录未来日期的饮食。'),
          Visibility(
            visible: _input == _InputMode.ai,
            maintainState: true,
            child: AiNutritionPanel(
              key: ValueKey((state.user?.id, state.mode, state.baseUrl)),
              meal: _mealType,
            ),
          ),
          if (_input == _InputMode.library)
            FoodLookupPanel(
              mealType: _mealType,
              onLogged: () => Navigator.of(context).pop(true),
            )
          else if (_input == _InputMode.history)
            MealReusePanel(
              target: _mealType,
              onLogged: () => Navigator.of(context).pop(true),
            )
          else if (_input == _InputMode.manual) ...[
            // Quick sticker presets (one-tap prefill)
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _presets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final item = _presets[index];
                  return ActionChip(
                    backgroundColor: tokens.card,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    label: Text(
                      '${item.name} · ${item.grams.round()}g',
                      style: TextStyle(fontSize: 12, color: tokens.inkPrimary),
                    ),
                    onPressed: () => _applyPreset(item),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            // Pure-white floating input card
            AiryCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '快速记一餐（一次性快照，不污染个人食物库）',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      hintText: '例如：鲜肉生煎包 / 鸡胸肉沙拉',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _gramsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '实际份量',
                            suffixText: 'g',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _kcalCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '每100g热量',
                            suffixText: 'kcal',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _proteinCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '蛋白/100g',
                            suffixText: 'g',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _carbsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '碳水/100g',
                            suffixText: 'g',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _fatCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '脂肪/100g',
                            suffixText: 'g',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: writing || future ? null : _saveMeal,
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.charcoal,
                      foregroundColor: tokens.inkOnDark,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      _saving ? '正在贴进口袋...' : '确认贴进今日口袋',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
