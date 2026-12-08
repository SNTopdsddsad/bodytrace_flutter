import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/deepseek_config.dart';
import '../../core/ai/nutrition_drafts.dart';
import '../../core/config/app_config.dart';
import '../../core/media/meal_gallery.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import '../ai/ai_nutrition_panel.dart';
import '../ai/deepseek_config_sheet.dart';
import '../foods/food_editor_sheet.dart';
import '../foods/food_lookup_panel.dart';
import '../foods/food_widgets.dart';
import 'meal_photo_camera.dart';
import 'meal_reuse_panel.dart';

export '../../core/models/meal_models.dart' show CaptureMode;

enum _InputView { unified, library, history }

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

/// Screens 02 (一拍即贴相机) & 03 (贴纸氛围头 + 一页融通输入台).
class QuickCaptureScreen extends ConsumerStatefulWidget {
  const QuickCaptureScreen({
    super.key,
    this.initialMealType,
    this.initialMode,
    this.openHistory = false,
    this.openLibrary = false,
    this.openAi = false,
    this.recoveredGallery,
    this.referencePhotoBytes,
    this.referenceStickerBytes,
    this.autoEstimatePhoto = false,
    this.photoSavedBanner,
  });

  final MealType? initialMealType;
  final CaptureMode? initialMode;
  final bool openHistory;
  final bool openLibrary;
  final bool openAi;
  final RecoveredMealGallery? recoveredGallery;
  final Uint8List? referencePhotoBytes;
  final Uint8List? referenceStickerBytes;
  final bool autoEstimatePhoto;
  final String? photoSavedBanner;

  @override
  ConsumerState<QuickCaptureScreen> createState() => _QuickCaptureScreenState();
}

class _QuickCaptureScreenState extends ConsumerState<QuickCaptureScreen> {
  late CaptureMode _mode;
  late _InputView _view;
  late MealType _mealType;
  late bool _aiDraftsExpanded;

  final _omniboxCtrl = TextEditingController();
  Timer? _refDebounce;
  int _refSequence = 0;
  List<ReferenceFoodItem> _referenceHits = [];
  String? _referenceError;
  bool _referenceSearching = false;
  int _refGrams = 100;
  bool _savingRef = false;
  Object? _aiSessionKey;
  Uint8List? _referencePhotoBytes;
  Uint8List? _referenceStickerBytes;
  bool _referencePhotoSent = false;
  String? _photoSavedBanner;

  BodyTraceController get _ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  void _ensureRecentMealsLoaded() {
    final state = ref.read(bodyTraceControllerProvider);
    if (_mode == CaptureMode.input &&
        state.recentMealsDate != state.selectedDate &&
        state.recentMealsError == null &&
        !state.busy) {
      _ctrl.loadRecentMeals();
    }
  }

  void _resetSettledAiOnExit() {
    final ctrl = _ctrl;
    if (!ctrl.isAiSessionSettled) return;
    Future<void>.microtask(() => ctrl.resetAiConversationIfSettled());
  }

  @override
  void initState() {
    super.initState();
    _ctrl.resetAiConversationIfSettled(notify: false);
    _referencePhotoBytes = widget.referencePhotoBytes;
    _referenceStickerBytes = widget.referenceStickerBytes;
    _photoSavedBanner = widget.photoSavedBanner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.removeCurrentSnackBar();
      _ensureRecentMealsLoaded();
      final pendingQuery = _omniboxCtrl.text.trim();
      if (_mode == CaptureMode.input &&
          !_aiDraftsExpanded &&
          pendingQuery.isNotEmpty) {
        _startReferenceSearch(pendingQuery);
      }
      if (widget.autoEstimatePhoto && _referencePhotoBytes != null) {
        _maybeAutoEstimatePhoto();
      }
    });
    if (widget.initialMode != null) {
      _mode = widget.initialMode!;
    } else if (widget.recoveredGallery != null) {
      _mode = CaptureMode.camera;
    } else if (widget.openHistory ||
        widget.openLibrary ||
        widget.openAi ||
        widget.referencePhotoBytes != null) {
      _mode = CaptureMode.input;
    } else {
      _mode = _ctrl.lastCaptureMode;
    }
    _view = widget.openHistory
        ? _InputView.history
        : widget.openLibrary
        ? _InputView.library
        : _InputView.unified;
    final hour = DateTime.now().toUtc().add(AppConfig.appUtcOffset).hour;
    _mealType =
        widget.initialMealType ??
        switch (hour) {
          >= 5 && < 11 => MealType.breakfast,
          >= 11 && < 15 => MealType.lunch,
          >= 17 && < 21 => MealType.dinner,
          _ => MealType.snack,
        };
    final state = ref.read(bodyTraceControllerProvider);
    _aiSessionKey = (state.user?.id, state.mode, state.baseUrl);
    final chat = _ctrl.ai;
    final hasAiSession = chat.history.isNotEmpty || chat.drafts.isNotEmpty;
    final hasUrgentDraft = chat.drafts.any(
      (d) =>
          (d.editable && !d.validInput) ||
          d.status == DraftStatus.foodUnknown ||
          d.status == DraftStatus.mealUnknown,
    );
    _aiDraftsExpanded = !hasAiSession || widget.openAi || hasUrgentDraft;
    _omniboxCtrl.text = chat.input;
  }

  @override
  void dispose() {
    _refDebounce?.cancel();
    _omniboxCtrl.dispose();
    super.dispose();
  }

  void _syncSessionIfChanged(BodyTraceState state) {
    final key = (state.user?.id, state.mode, state.baseUrl);
    if (key != _aiSessionKey) {
      _aiSessionKey = key;
      _aiDraftsExpanded = true;
      _omniboxCtrl.text = _ctrl.ai.input;
      _refDebounce?.cancel();
      _refSequence++;
      _referenceHits = [];
      _referenceError = null;
      _referenceSearching = false;
      _referencePhotoBytes = null;
      _referenceStickerBytes = null;
      _referencePhotoSent = false;
      _photoSavedBanner = null;
    }
  }

  void _startReferenceSearch(String query) {
    _refDebounce?.cancel();
    final sequence = ++_refSequence;
    setState(() {
      _referenceHits = [];
      _referenceError = null;
      _referenceSearching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    _refDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final hits = await _ctrl.searchReferenceFoods(query);
        if (mounted && sequence == _refSequence) {
          setState(() {
            _referenceHits = hits;
            _referenceSearching = false;
          });
        }
      } catch (error) {
        if (mounted && sequence == _refSequence) {
          setState(() {
            _referenceError = foodErrorMessage(error);
            _referenceSearching = false;
          });
        }
      }
    });
  }

  void _onOmniboxChanged(String raw) {
    final chat = _ctrl.ai;
    chat.input = raw;
    final hasAiSession = chat.history.isNotEmpty || chat.drafts.isNotEmpty;
    if (!hasAiSession && chat.error.isNotEmpty) {
      chat.error = '';
    }
    final query = raw.trim();
    if (hasAiSession && _aiDraftsExpanded) {
      _refDebounce?.cancel();
      _refSequence++;
      setState(() {
        _referenceHits = [];
        _referenceError = null;
        _referenceSearching = false;
      });
      return;
    }
    _startReferenceSearch(query);
  }

  void _toggleAiDraftsExpanded() {
    final next = !_aiDraftsExpanded;
    if (next) {
      _refDebounce?.cancel();
      _refSequence++;
      setState(() {
        _aiDraftsExpanded = true;
        _referenceHits = [];
        _referenceError = null;
        _referenceSearching = false;
      });
    } else {
      setState(() => _aiDraftsExpanded = false);
      _startReferenceSearch(_omniboxCtrl.text.trim());
    }
  }

  void _resetAiConversation() {
    _ctrl.newAiConversation();
    _aiDraftsExpanded = true;
    _referencePhotoSent = false;
    _omniboxCtrl.clear();
    _onOmniboxChanged('');
  }

  void _clearReferencePhoto() {
    setState(() {
      _referencePhotoBytes = null;
      _referenceStickerBytes = null;
      _referencePhotoSent = false;
      _photoSavedBanner = null;
    });
  }

  void _maybeAutoEstimatePhoto() {
    if (!mounted ||
        _mode != CaptureMode.input ||
        _referencePhotoBytes == null ||
        _referencePhotoSent) {
      return;
    }
    final state = ref.read(bodyTraceControllerProvider);
    final supportsVision =
        state.isDemo || (_ctrl.aiConfig?.supportsVision ?? false);
    final chat = _ctrl.ai;
    final hasUnsettled = chat.drafts.any(
      (d) => d.status != DraftStatus.logged && d.status != DraftStatus.stored,
    );
    final busy = chat.writing || chat.generation != null;
    if (!supportsVision || hasUnsettled || busy) return;
    unawaited(_sendAi(_omniboxCtrl.text, includePhoto: true));
  }

  Future<void> _sendAi(String text, {bool includePhoto = false}) async {
    final state = ref.read(bodyTraceControllerProvider);
    if (!state.isDemo && !state.deepSeekKeyConfigured) {
      await showDeepSeekConfig(
        context,
        initialProvider: includePhoto
            ? AiProviderPreset.openaiCompatible
            : null,
      );
      return;
    }
    _ctrl.resetAiConversationIfSettled(notify: false);
    final chat = _ctrl.ai;
    final supportsVision =
        state.isDemo || (_ctrl.aiConfig?.supportsVision ?? false);
    final photoToSend = includePhoto
        ? _referencePhotoBytes
        : (_referencePhotoBytes != null &&
                  !_referencePhotoSent &&
                  supportsVision &&
                  chat.drafts.isEmpty
              ? _referencePhotoBytes
              : null);
    if (text.trim().isEmpty && photoToSend == null) return;
    _omniboxCtrl.text = text;
    FocusScope.of(context).unfocus();
    _refDebounce?.cancel();
    setState(() {
      _aiDraftsExpanded = true;
      _referenceSearching = false;
    });
    await _ctrl.sendAi(text, imageBytes: photoToSend);
    if (mounted && chat == _ctrl.ai) {
      if (photoToSend != null &&
          chat.error.isEmpty &&
          chat.drafts.isNotEmpty) {
        _referencePhotoSent = true;
      }
      _omniboxCtrl.text = chat.input;
      setState(() {});
    }
  }

  Future<void> _showReferencePhotoPreview() async {
    final bytes = _referencePhotoBytes;
    if (bytes == null) return;
    final tokens = context.tokens;
    await showDialog<void>(
      context: context,
      barrierColor: tokens.charcoal.withValues(alpha: 0.85),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 3.5,
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: Material(
                color: tokens.card.withValues(alpha: 0.92),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                  tooltip: '关闭预览',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: Icon(Icons.close_rounded, color: tokens.inkPrimary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _notify(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openPersonalFood(FoodItem food, String date) async {
    final meal = _mealType;
    final route = ModalRoute.of(context);
    final message = await showFoodGramsSheet(
      context,
      food: food,
      meal: meal,
      date: date,
    );
    if (message == null || !mounted || route?.isCurrent != true) return;
    _notify(message);
    Navigator.of(context).pop(true);
  }

  Future<void> _logReference(ReferenceFoodItem item) async {
    if (_savingRef) return;
    final route = ModalRoute.of(context);
    var message = '已转存至食物库并记入${_mealType.label}';
    setState(() => _savingRef = true);
    try {
      await _ctrl.logReferenceFood(
        reference: item,
        mealType: _mealType,
        grams: _refGrams.toDouble(),
      );
    } on MealSaveUnconfirmed catch (error) {
      message = '食物已存入个人库。${error.message}';
    } catch (error) {
      if (mounted && route?.isCurrent == true) {
        _notify(foodErrorMessage(error));
      }
      return;
    } finally {
      if (mounted) setState(() => _savingRef = false);
    }
    if (!mounted || route?.isCurrent != true) return;
    _notify(message);
    Navigator.of(context).pop(true);
  }

  Future<void> _createCustomFood(String date) async {
    final meal = _mealType;
    final result = await showFoodEditor(
      context,
      initialName: _omniboxCtrl.text.trim(),
      mealType: meal,
    );
    if (!mounted || result == null) return;
    if (!result.logNow ||
        ref.read(bodyTraceControllerProvider).selectedDate != date) {
      _notify('已存入食物库');
      return;
    }
    final route = ModalRoute.of(context);
    var message = '已存入食物库并记入${meal.label}';
    setState(() => _savingRef = true);
    try {
      await _ctrl.logMealFromFood(
        food: result.food,
        mealType: meal,
        grams: result.food.servingGrams ?? 100,
      );
    } on MealSaveUnconfirmed catch (error) {
      message = '食物已存入个人库。${error.message}';
    } catch (error) {
      if (mounted && route?.isCurrent == true) {
        _notify('食物已存入，记餐未完成。${foodErrorMessage(error)}');
      }
      return;
    } finally {
      if (mounted) setState(() => _savingRef = false);
    }
    if (!mounted || route?.isCurrent != true) return;
    _notify(message);
    Navigator.of(context).pop(true);
  }

  Future<void> _openManualSheet() async {
    final route = ModalRoute.of(context);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ManualMealSheet(
        mealType: _mealType,
        initialName: _omniboxCtrl.text.trim(),
      ),
    );
    if (saved == true && mounted && route?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
  }

  void _handlePhotoCompleted(
    MealPhotoSlot slot,
    MealPhotoBatchResult result,
    MealPhotoDraft? referenceDraft,
    bool estimateWithAi,
  ) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (!estimateWithAi || result.saved == 0) {
      _finishPhotos(slot, result, referenceDraft: referenceDraft);
      return;
    }
    _ctrl.resetAiConversationIfSettled(notify: false);
    setState(() {
      _mode = CaptureMode.input;
      _view = _InputView.unified;
      _mealType = slot.mealType;
      _referencePhotoBytes = referenceDraft?.jpeg;
      _referenceStickerBytes = referenceDraft?.stickerPng;
      _referencePhotoSent = false;
      _photoSavedBanner = result.saved > 1
          ? '已贴入 ${result.saved} 张餐照'
          : '已贴进${slot.mealType.label}';
      _aiDraftsExpanded = true;
    });
    _ensureRecentMealsLoaded();
    if (result.message != null && result.message!.isNotEmpty) {
      _notify(result.message!);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeAutoEstimatePhoto();
    });
  }

  void _finishPhotos(
    MealPhotoSlot slot,
    MealPhotoBatchResult result, {
    MealPhotoDraft? referenceDraft,
  }) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final controller = _ctrl;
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
                        referencePhotoBytes: referenceDraft?.jpeg,
                        referenceStickerBytes: referenceDraft?.stickerPng,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    _syncSessionIfChanged(state);

    final writing =
        _savingRef ||
        state.mealCopyBusy ||
        state.foodWriteBusy ||
        _ctrl.ai.writing;

    final wash = _mode == CaptureMode.camera
        ? AmbientWash.yellow
        : tokens.mealAmbientWash(_mealType.apiValue);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _resetSettledAiOnExit();
      },
      child: AmbientScaffold(
        wash: wash,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              children: [
                // Minimal top bar: Close + Camera | Input pill
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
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
                        child: SegmentedPill<CaptureMode>(
                          style: SegmentedPillStyle.lightActive,
                          selected: _mode,
                          onChanged: (next) {
                            if (_mode == next) return;
                            setState(() => _mode = next);
                            unawaited(_ctrl.setLastCaptureMode(next));
                            if (next == CaptureMode.input) {
                              _ensureRecentMealsLoaded();
                            }
                          },
                          items: const [
                            (CaptureMode.camera, '相机'),
                            (CaptureMode.input, '输入'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _mode == CaptureMode.camera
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
                          onCompleted: _handlePhotoCompleted,
                        )
                      : _buildInputBody(tokens, state, writing),
                ),
              ],
            ),
          ),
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
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Scheme C · Sticker Editorial Meal Header
          _StickerMealHeader(
            dateLabel: BizDate.displayMonthDay(selectedDate),
            mealType: _mealType,
            disabled: writing,
            onMealChanged: (next) => setState(() => _mealType = next),
          ),
          const SizedBox(height: 14),

          if (_view == _InputView.library) ...[
            _SubViewBackBar(
              title: '全部食物库',
              onBack: () => setState(() => _view = _InputView.unified),
            ),
            const SizedBox(height: 10),
            FoodLookupPanel(
              mealType: _mealType,
              onLogged: () => Navigator.of(context).pop(true),
            ),
          ] else if (_view == _InputView.history) ...[
            _SubViewBackBar(
              title: '历史餐次复用',
              onBack: () => setState(() => _view = _InputView.unified),
            ),
            const SizedBox(height: 10),
            MealReusePanel(
              target: _mealType,
              onLogged: () => Navigator.of(context).pop(true),
            ),
          ] else
            _buildUnifiedCanvas(tokens, state, writing, future),
        ],
      ),
    );
  }

  /// Scheme B · Unified Input Canvas (Omnibox AI + Live Search + Quick Reuse + Recent Foods).
  Widget _buildUnifiedCanvas(
    BodyTraceTokens tokens,
    BodyTraceState state,
    bool writing,
    bool future,
  ) {
    final chat = _ctrl.ai;
    final aiBusy = chat.writing || chat.generation != null;
    final aiConfig = _ctrl.aiConfig;
    final aiConfigured = state.isDemo || state.deepSeekKeyConfigured;
    final supportsVision = state.isDemo || (aiConfig?.supportsVision ?? false);
    final hasAiSession = chat.history.isNotEmpty || chat.drafts.isNotEmpty;
    final hasAiResettable = hasAiSession || chat.error.isNotEmpty;
    final stageLabel = switch (chat.stage) {
      AiStage.preparingImage => '正在压缩餐照…',
      AiStage.searching =>
        state.isDemo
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
    final showExpandedAi = hasAiSession && _aiDraftsExpanded;
    final invalidDrafts = chat.drafts.any((d) => d.editable && !d.validInput);
    final canResetAi =
        !aiBusy &&
        !chat.drafts.any(
          (d) =>
              d.status == DraftStatus.foodUnknown ||
              d.status == DraftStatus.mealUnknown,
        );

    final query = _omniboxCtrl.text.trim();
    final disabledLog = future || writing;
    final matchedPersonal = query.isNotEmpty
        ? state.foods.where((f) => matchesFood(f, query)).toList()
        : <FoodItem>[];
    final previewFoods = state.recentFoods.isNotEmpty
        ? state.recentFoods.take(5).toList()
        : state.foods.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (future) ...[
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
        ],

        if (_referencePhotoBytes != null) ...[
          _ReferencePhotoStrip(
            photoBytes: _referencePhotoBytes!,
            stickerBytes: _referenceStickerBytes,
            mealType: _mealType,
            savedBanner: _photoSavedBanner,
            isDemo: state.isDemo,
            aiConfig: aiConfig,
            busy: aiBusy,
            generatingVision: chat.generation != null && chat.requestUsesVision,
            alreadySent: _referencePhotoSent,
            onPreview: _showReferencePhotoPreview,
            onRemove: _clearReferencePhoto,
            onEstimateWithPhoto: invalidDrafts
                ? null
                : () => _sendAi(_omniboxCtrl.text, includePhoto: true),
            onOpenVisionConfig: () => showDeepSeekConfig(
              context,
              initialProvider: AiProviderPreset.openaiCompatible,
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 1. Universal Omnibox Pure-White Card
        AiryCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (aiConfigured) ...[
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: GestureDetector(
                          onTap: aiBusy
                              ? null
                              : () => showDeepSeekConfig(context),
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
                                    state.isDemo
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
                      onTap: aiBusy ? null : () => showDeepSeekConfig(context),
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
                        onTap: !canResetAi ? null : _resetAiConversation,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
              ] else if (_ctrl.legacyAiKey) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '旧密钥未绑定账号，请重新配置。',
                    style: TextStyle(fontSize: 11.5, color: tokens.coral),
                  ),
                ),
              ],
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
                      controller: _omniboxCtrl,
                      enabled: !aiBusy,
                      minLines: 1,
                      maxLines: 4,
                      onChanged: _onOmniboxChanged,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        color: tokens.inkPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: _referencePhotoBytes != null && supportsVision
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
                      onPressed: () {
                        _omniboxCtrl.clear();
                        _onOmniboxChanged('');
                      },
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: tokens.inkMuted,
                      ),
                    ),
                ],
              ),
              if (aiConfigured &&
                  !hasAiSession &&
                  query.isEmpty &&
                  _referencePhotoBytes == null) ...[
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
                        onTap: aiBusy
                            ? null
                            : () {
                                _omniboxCtrl.text = s;
                                _onOmniboxChanged(s);
                              },
                      ),
                  ],
                ),
              ],
              if (chat.generation != null) ...[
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
              Row(
                children: [
                  Expanded(
                    child: chat.generation != null && stageLabel.isNotEmpty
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
                            'AI 仅生成草稿 · 核对后贴进${_mealType.label}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          )
                        : GestureDetector(
                            onTap: aiBusy
                                ? null
                                : () => showDeepSeekConfig(context),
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
                    onPressed: chat.generation != null
                        ? _ctrl.stopAi
                        : aiBusy ||
                              (aiConfigured && invalidDrafts && showExpandedAi)
                        ? null
                        : () {
                            if (aiConfigured &&
                                invalidDrafts &&
                                !showExpandedAi) {
                              _toggleAiDraftsExpanded();
                              return;
                            }
                            _sendAi(_omniboxCtrl.text);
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
                      chat.generation != null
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
        ),

        // 2. Collapsible AI draft summary bar + inline results when expanded.
        if (hasAiSession) ...[
          const SizedBox(height: 12),
          _AiDraftSummaryBar(
            unsettledCount: unsettledDraftCount,
            totalCount: chat.drafts.length,
            allSettled: _ctrl.isAiSessionSettled,
            hasStoredDraft: chat.drafts.any(
              (d) => d.status == DraftStatus.stored,
            ),
            hasInvalidDraft: invalidDrafts,
            expanded: _aiDraftsExpanded,
            canReset: canResetAi,
            onToggleExpanded: _toggleAiDraftsExpanded,
            onReset: _resetAiConversation,
          ),
        ],
        if (showExpandedAi) ...[
          const SizedBox(height: 12),
          AiDraftResultsView(meal: _mealType, onSendFollowUp: _sendAi),
        ] else ...[
          if (!hasAiSession && chat.error.isNotEmpty) ...[
            const SizedBox(height: 12),
            AiDraftResultsView(meal: _mealType, onSendFollowUp: _sendAi),
          ],
          if (query.isNotEmpty) ...[
            // 3. Instant Personal Library + Reference Table Search Results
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
                  onTap: () => setState(() => _view = _InputView.library),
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                                    : () => _sendAi(_omniboxCtrl.text),
                              ),
                              BodyTraceSoftChip(
                                label: '手动记一笔',
                                fontSize: 12,
                                onTap: writing ? null : _openManualSheet,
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
                                : () => _openPersonalFood(
                                    food,
                                    state.selectedDate,
                                  ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 14),
          ReferenceFoodSection(
            grams: _refGrams,
            onGramsChanged: (g) => setState(() => _refGrams = g),
            searching: _referenceSearching,
            error: _referenceError,
            items: _referenceHits,
            busy: writing,
            disabled: disabledLog,
            onRetry: () => _onOmniboxChanged(_omniboxCtrl.text),
            onLogItem: _logReference,
          ),
        ] else ...[
          // 4. Default Idle Unified Flow: Uncertain Banner -> Quick Reuse -> Recent Foods -> Soft Footer
          const SizedBox(height: 14),
          if (state.uncertainMealCopy != null)
            UncertainCopyBanner(
              onLogged: () => Navigator.of(context).pop(true),
            ),
          MealReuseHorizontalStrip(
            target: _mealType,
            onLogged: () => Navigator.of(context).pop(true),
            onOpenAll: () => setState(() => _view = _InputView.history),
          ),

          // Recent / Frequently Used Personal Foods
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Text(
                  state.recentFoods.isNotEmpty ? '最近常吃' : '我的食物库',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: writing ? null : _openManualSheet,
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
                  onTap: () => setState(() => _view = _InputView.library),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          state.foodsLoaded
                              ? '全部 (${state.foods.length})'
                              : '查库',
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                                : () => _openPersonalFood(
                                    food,
                                    state.selectedDate,
                                  ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 16),

          // Soft Bottom Secondary Entries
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
                onTap: writing ? null : _openManualSheet,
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
                    : () => _createCustomFood(state.selectedDate),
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
                onTap: writing
                    ? null
                    : () => setState(() => _view = _InputView.history),
              ),
            ],
          ),
          ],
        ],
      ],
    );
  }
}

/// Scheme C · Sticker Editorial Meal Header:
/// Left: die-cut meal sticker with subtle sparkles + dynamic ambient pairing.
/// Center: date·meal micro-caption + editorial title.
/// Right: ultra-lightweight translucent 4-meal switcher (zero charcoal overload).
class _StickerMealHeader extends StatelessWidget {
  const _StickerMealHeader({
    required this.dateLabel,
    required this.mealType,
    required this.disabled,
    required this.onMealChanged,
  });

  final String dateLabel;
  final MealType mealType;
  final bool disabled;
  final ValueChanged<MealType> onMealChanged;

  static String _shortLabel(MealType type) => switch (type) {
    MealType.breakfast => '早',
    MealType.lunch => '午',
    MealType.dinner => '晚',
    MealType.snack => '加',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accent = tokens.mealAccent(mealType.apiValue);
    return Row(
      children: [
        SizedBox(
          width: 54,
          height: 54,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned(
                top: 0,
                right: 0,
                child: Text(
                  '✦',
                  style: TextStyle(
                    fontSize: 10,
                    height: 1,
                    color: accent.withValues(alpha: 0.85),
                  ),
                ),
              ),
              Positioned(
                bottom: 2,
                left: -2,
                child: Text(
                  '✦',
                  style: TextStyle(
                    fontSize: 8,
                    height: 1,
                    color: accent.withValues(alpha: 0.55),
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                child: StickerHero(
                  key: ValueKey(mealType.apiValue),
                  assetPath: StickerAssets.forMealType(mealType.apiValue),
                  size: 48,
                  showSparkles: false,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$dateLabel · ${mealType.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '记一顿${mealType.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  letterSpacing: -0.3,
                  color: tokens.inkPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        AbsorbPointer(
          absorbing: disabled,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.card.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final type in MealType.values)
                  _MealDotButton(
                    short: _shortLabel(type),
                    fullLabel: type.label,
                    active: mealType == type,
                    onTap: () {
                      if (mealType != type) {
                        HapticFeedback.selectionClick();
                        onMealChanged(type);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MealDotButton extends StatelessWidget {
  const _MealDotButton({
    required this.short,
    required this.fullLabel,
    required this.active,
    required this.onTap,
  });

  final String short;
  final String fullLabel;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      selected: active,
      label: fullLabel,
      child: Tooltip(
        message: fullLabel,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: active ? tokens.card : Colors.transparent,
              shape: BoxShape.circle,
              boxShadow: active ? BodyTraceTokens.activePillShadow : null,
            ),
            alignment: Alignment.center,
            child: Text(
              short,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? tokens.inkPrimary : tokens.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SubViewBackBar extends StatelessWidget {
  const _SubViewBackBar({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        BodyTraceSoftChip(
          label: '返回输入台',
          icon: Icons.arrow_back_ios_new_rounded,
          backgroundColor: tokens.card.withValues(alpha: 0.88),
          foregroundColor: tokens.inkPrimary,
          fontSize: 12,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          onTap: onBack,
        ),
        const Spacer(),
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}

/// Redesigned borderless Manual Meal Bottom Sheet with live calorie preview,
/// full-bleed presets, external top labels, and zero-truncation macro inputs.
class _ManualMealSheet extends ConsumerStatefulWidget {
  const _ManualMealSheet({
    required this.mealType,
    required this.initialName,
  });

  final MealType mealType;
  final String initialName;

  @override
  ConsumerState<_ManualMealSheet> createState() => _ManualMealSheetState();
}

class _ManualMealSheetState extends ConsumerState<_ManualMealSheet> {
  late final TextEditingController _nameCtrl;
  final _gramsCtrl = TextEditingController(text: '200');
  final _kcalCtrl = TextEditingController(text: '165');
  final _proteinCtrl = TextEditingController(text: '14');
  final _carbsCtrl = TextEditingController(text: '18');
  final _fatCtrl = TextEditingController(text: '5');
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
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
      _error = null;
      _nameCtrl.text = preset.name;
      _gramsCtrl.text = preset.grams.round().toString();
      _kcalCtrl.text = preset.kcal100.round().toString();
      _proteinCtrl.text = NutritionMath.formatNumber(preset.protein100);
      _carbsCtrl.text = NutritionMath.formatNumber(preset.carbs100);
      _fatCtrl.text = NutritionMath.formatNumber(preset.fat100);
    });
  }

  String _scaled(TextEditingController per100Ctrl) {
    final g = double.tryParse(_gramsCtrl.text.trim());
    final v = double.tryParse(per100Ctrl.text.trim());
    if (g == null || !g.isFinite || g <= 0 || v == null || !v.isFinite || v < 0) {
      return '-';
    }
    return NutritionMath.formatNumber(NutritionMath.scaleFromPer100g(v, g));
  }

  static double? _parseOptionalMacro(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 200) {
      return null;
    }
    return parsed;
  }

  Future<void> _saveMeal() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    final grams = double.tryParse(_gramsCtrl.text.trim());
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    final protein = _parseOptionalMacro(_proteinCtrl.text);
    final carbs = _parseOptionalMacro(_carbsCtrl.text);
    final fat = _parseOptionalMacro(_fatCtrl.text);

    if (name.isEmpty ||
        grams == null ||
        !grams.isFinite ||
        grams < 1 ||
        grams > 5000 ||
        kcal == null ||
        !kcal.isFinite ||
        kcal < 0 ||
        kcal > 2000) {
      setState(() => _error = '请填写食物名称、份量（1–5000g）与每 100g 热量（0–2000）。');
      return;
    }
    if (protein == null || carbs == null || fat == null) {
      setState(() => _error = '每 100g 蛋白、碳水、脂肪请填写 0–200 之间的数值。');
      return;
    }

    final session = ref.read(bodyTraceControllerProvider);
    final route = ModalRoute.of(context);
    String? unconfirmed;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .logQuickSnapshotMeal(
            mealType: widget.mealType,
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
      setState(() {
        _saving = false;
        _error = '保存失败：$error';
      });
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
    final future = BizDate.isFuture(
      state.selectedDate,
      referenceToday: state.today,
    );
    final isToday = state.selectedDate == state.today;
    final busy = _saving || state.foodWriteBusy;

    return PopScope(
      canPop: !busy,
      child: BodyTraceSheetFrame(
        backgroundColor: tokens.canvas,
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '手动记一笔',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '仅记入本次${widget.mealType.label} · 不存入个人食物库',
                        style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  backgroundColor: tokens.card,
                  onTap: busy ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Full-bleed horizontal presets (clipBehavior: Clip.none avoids harsh right cut)
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: _presets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final item = _presets[index];
                  return BodyTraceSoftChip(
                    label: '${item.name} · ${item.grams.round()}g',
                    backgroundColor: tokens.card,
                    foregroundColor: tokens.inkPrimary,
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    onTap: busy ? null : () => _applyPreset(item),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            AiryCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Editorial live total calorie hero
                  Column(
                    children: [
                      Text(
                        '本份预计摄入',
                        style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _scaled(_kcalCtrl),
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'kcal',
                            style: TextStyle(
                              fontSize: 13,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '蛋白 ${_scaled(_proteinCtrl)}g · 碳水 ${_scaled(_carbsCtrl)}g · 脂肪 ${_scaled(_fatCtrl)}g',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 14),

                  BodyTraceLabeledField(
                    fieldKey: const ValueKey('manual_name_input'),
                    label: '食物名称',
                    controller: _nameCtrl,
                    enabled: !busy,
                    hintText: '例如：鲜肉生煎包 / 鸡胸肉沙拉',
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: BodyTraceLabeledField(
                          fieldKey: const ValueKey('manual_grams_input'),
                          label: '本次食用份量',
                          controller: _gramsCtrl,
                          enabled: !busy,
                          compact: true,
                          tabularNumbers: true,
                          suffixText: 'g',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() => _error = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: BodyTraceLabeledField(
                          fieldKey: const ValueKey('manual_kcal_input'),
                          label: '每 100g 热量',
                          controller: _kcalCtrl,
                          enabled: !busy,
                          compact: true,
                          tabularNumbers: true,
                          suffixText: 'kcal',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() => _error = null),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Row(
                      children: [
                        Text(
                          '每 100g 营养素（选填）',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: tokens.inkMuted,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '单位 g',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _CompactMacroInput(
                          label: '蛋白质',
                          controller: _proteinCtrl,
                          enabled: !busy,
                          onChanged: () => setState(() => _error = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _CompactMacroInput(
                          label: '碳水',
                          controller: _carbsCtrl,
                          enabled: !busy,
                          onChanged: () => setState(() => _error = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _CompactMacroInput(
                          label: '脂肪',
                          controller: _fatCtrl,
                          enabled: !busy,
                          onChanged: () => setState(() => _error = null),
                        ),
                      ),
                    ],
                  ),

                  if (future) ...[
                    const SizedBox(height: 10),
                    Text(
                      '不能记录未来日期的饮食。',
                      style: TextStyle(fontSize: 12, color: tokens.coral),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(fontSize: 12, color: tokens.coral),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy || future ? null : _saveMeal,
                    child: Text(
                      _saving
                          ? '正在贴进口袋...'
                          : isToday
                          ? '确认贴进今日${widget.mealType.label}'
                          : '确认贴进 ${BizDate.displayMonthDay(state.selectedDate)} ${widget.mealType.label}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactMacroInput extends StatelessWidget {
  const _CompactMacroInput({
    required this.label,
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: tokens.pill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: tokens.inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          TextField(
            controller: controller,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => onChanged(),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
              fontFeatures: AppTheme.tabularNums,
            ),
            decoration: const InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact collapsible summary bar shown beneath the omnibox whenever an AI
/// draft session exists, allowing the user to fold drafts away and resume live
/// library search / quick meal reuse without losing pending drafts.
class _AiDraftSummaryBar extends StatelessWidget {
  const _AiDraftSummaryBar({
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
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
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

/// Compact borderless sticker preview card shown above the Omnibox when a meal
/// photo is carried over from the camera/gallery flow.
class _ReferencePhotoStrip extends StatelessWidget {
  const _ReferencePhotoStrip({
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
            icon: Icon(
              Icons.close_rounded,
              size: 17,
              color: tokens.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}
