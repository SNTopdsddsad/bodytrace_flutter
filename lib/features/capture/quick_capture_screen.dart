import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/nutrition_drafts.dart';
import '../../core/media/meal_gallery.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../foods/food_widgets.dart';
import 'meal_photo_camera.dart';
import 'meal_reuse_screen.dart';
import 'sheets/capture_action_helpers.dart';
import 'widgets/capture_header_widgets.dart';

export '../../core/models/meal_models.dart' show CaptureMode;
export 'sheets/manual_meal_sheet.dart';
export 'widgets/capture_ai_widgets.dart';
export 'widgets/capture_header_widgets.dart';
export 'widgets/unified_capture_canvas.dart';

/// 核心页面 02（一拍即贴相机）与 03（贴纸氛围头 + 一页融通输入台）容器页。
///
/// 负责相机/输入双模式切换、目标餐次维护、参考食物防抖检索、AI 多模态会话协调
/// 以及各子面板/弹窗的路由编排，具体渲染组件下沉至 `widgets/` 与 `sheets/`。
class QuickCaptureScreen extends ConsumerStatefulWidget {
  const QuickCaptureScreen({
    super.key,
    this.initialMealType,
    this.initialMode,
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
  late CaptureInputView _view;
  late MealType _mealType;
  late bool _aiDraftsExpanded;

  final _omniboxCtrl = TextEditingController();
  Timer? _refDebounce;
  int _refSequence = 0;
  List<ReferenceFoodItem> _referenceHits = [];
  String? _referenceError;
  bool _referenceSearching = false, _savingRef = false, _referencePhotoSent = false;
  Object? _aiSessionKey;
  Uint8List? _referencePhotoBytes, _referenceStickerBytes;
  String? _photoSavedBanner;

  BodyTraceController get _ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  /// 切换到输入模式时按需预加载近 14 天可复用历史餐次。
  void _ensureRecentMealsLoaded() {
    final state = ref.read(bodyTraceControllerProvider);
    if (_mode == CaptureMode.input &&
        state.recentMealsDate != state.selectedDate &&
        state.recentMealsError == null &&
        !state.busy) {
      _ctrl.loadRecentMeals();
    }
  }

  /// 页面退出时若本轮 AI 草稿已全部入账/入库，自动清理会话以免下次残留旧草稿。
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
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..removeCurrentSnackBar();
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
    _mode = resolveInitialCaptureMode(
      controller: _ctrl,
      initialMode: widget.initialMode,
      recoveredGallery: widget.recoveredGallery,
      openLibrary: widget.openLibrary,
      openAi: widget.openAi,
      hasReferencePhoto: widget.referencePhotoBytes != null,
    );
    _view = widget.openLibrary
        ? CaptureInputView.library
        : CaptureInputView.unified;
    _mealType = resolveDefaultCaptureMealType(widget.initialMealType);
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

  /// 检测账号或环境模式变化时同步清空本地检索与餐照缓存，确保跨账号隔离。
  void _syncSessionIfChanged(Object sessionKey) {
    if (sessionKey == _aiSessionKey) return;
    _aiSessionKey = sessionKey;
    _aiDraftsExpanded = true;
    _omniboxCtrl.text = _ctrl.ai.input;
    _refDebounce?.cancel();
    _refSequence++;
    _referenceHits = [];
    _referenceError = _photoSavedBanner = null;
    _referenceSearching = _referencePhotoSent = false;
    _referencePhotoBytes = _referenceStickerBytes = null;
  }

  /// 对中国食物成分表执行 300ms 防抖异步检索，并用序号丢弃过期响应。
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

  /// 处理全能输入框文本变更：展开 AI 会话时暂停参考库检索，收起或无会话时实时检索。
  void _onOmniboxChanged(String raw) {
    final chat = _ctrl.ai;
    chat.input = raw;
    final hasAiSession = chat.history.isNotEmpty || chat.drafts.isNotEmpty;
    if (!hasAiSession && chat.error.isNotEmpty) {
      chat.error = '';
      // 通过 notifyAi 推进 aiRevision，确保纯函数 select 快照与会话错误态严格同步
      _ctrl.notifyAi();
    }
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
    _startReferenceSearch(raw.trim());
  }

  /// 展开或收起 AI 草稿栏，收起后立即按当前输入词恢复参考库匹配。
  void _toggleAiDraftsExpanded() {
    if (!_aiDraftsExpanded) {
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

  void _clearReferencePhoto() => setState(() {
    _referencePhotoBytes = _referenceStickerBytes = null;
    _referencePhotoSent = false;
    _photoSavedBanner = null;
  });

  /// 若携带了餐照且当前视觉模型就绪、无未结草稿，自动发起一次看图估卡。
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
    if (!supportsVision ||
        hasUnsettled ||
        chat.writing ||
        chat.generation != null) {
      return;
    }
    unawaited(_sendAi(_omniboxCtrl.text, includePhoto: true));
  }

  /// 发送文字或餐照给 AI 生成可核对营养草稿。
  Future<void> _sendAi(String text, {bool includePhoto = false}) async {
    final chat = _ctrl.ai;
    final sentPhoto = await dispatchCaptureAiRequest(
      context: context,
      controller: _ctrl,
      state: ref.read(bodyTraceControllerProvider),
      text: text,
      includePhoto: includePhoto,
      referencePhotoBytes: _referencePhotoBytes,
      referencePhotoSent: _referencePhotoSent,
      onBeforeSend: () {
        _omniboxCtrl.text = text;
        _refDebounce?.cancel();
        setState(() {
          _aiDraftsExpanded = true;
          _referenceSearching = false;
        });
      },
    );
    if (mounted && chat == _ctrl.ai) {
      if (sentPhoto) _referencePhotoSent = true;
      _omniboxCtrl.text = chat.input;
      setState(() {});
    }
  }

  /// 推入独立的「复用历史」二级页；复用成功入账后连同输入台一并返回饮食首页。
  Future<void> _openMealReuseScreen() async {
    final logged = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => MealReuseScreen(initialMealType: _mealType),
      ),
    );
    if (logged == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  /// 餐照上传完成回调：选择「贴入并 AI 估卡」时原地切入输入台并携带参考照片。
  void _handlePhotoCompleted(
    MealPhotoSlot slot,
    MealPhotoBatchResult result,
    MealPhotoDraft? referenceDraft,
    bool estimateWithAi,
  ) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (!estimateWithAi || result.saved == 0) {
      finishCapturePhotosAndPop(
        context,
        controller: _ctrl,
        slot: slot,
        result: result,
        referenceDraft: referenceDraft,
      );
      return;
    }
    _ctrl.resetAiConversationIfSettled(notify: false);
    setState(() {
      _mode = CaptureMode.input;
      _view = CaptureInputView.unified;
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.message!)));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeAutoEstimatePhoto();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 纯函数 select：仅订阅 BodyTraceState 自身标量及 aiRevision / sessionEpoch，不在选择器内读取外部可变对象
    final (
      userId,
      sessionMode,
      baseUrl,
      selectedDate,
      photoGeneration,
      mealCopyBusy,
      foodWriteBusy,
      _,
      _,
    ) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.user?.id,
          s.mode,
          s.baseUrl,
          s.selectedDate,
          s.photoGeneration,
          s.mealCopyBusy,
          s.foodWriteBusy,
          s.aiRevision,
          s.sessionEpoch,
        ),
      ),
    );
    _syncSessionIfChanged((userId, sessionMode, baseUrl));

    final writing =
        _savingRef || mealCopyBusy || foodWriteBusy || _ctrl.ai.writing;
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
                CaptureModeTopBar(
                  mode: _mode,
                  writing: writing,
                  onClose: () => Navigator.of(context).pop(),
                  onModeChanged: (next) {
                    if (_mode == next) return;
                    setState(() => _mode = next);
                    unawaited(_ctrl.setLastCaptureMode(next));
                    if (next == CaptureMode.input) _ensureRecentMealsLoaded();
                  },
                ),
                Expanded(
                  child: _mode == CaptureMode.camera
                      ? MealPhotoCamera(
                          key: ValueKey((selectedDate, photoGeneration)),
                          mealType: _mealType,
                          recoveredGallery: widget.recoveredGallery,
                          onMealChanged: (type) =>
                              setState(() => _mealType = type),
                          onFinished: (slot, res) => finishCapturePhotosAndPop(
                            context,
                            controller: _ctrl,
                            slot: slot,
                            result: res,
                          ),
                          onCompleted: _handlePhotoCompleted,
                        )
                      : CaptureInputBodyView(
                          selectedDate: selectedDate,
                          mealType: _mealType,
                          view: _view,
                          writing: writing,
                          omniboxController: _omniboxCtrl,
                          aiDraftsExpanded: _aiDraftsExpanded,
                          referenceSearching: _referenceSearching,
                          referenceError: _referenceError,
                          referenceHits: _referenceHits,
                          referencePhotoBytes: _referencePhotoBytes,
                          referenceStickerBytes: _referenceStickerBytes,
                          referencePhotoSent: _referencePhotoSent,
                          photoSavedBanner: _photoSavedBanner,
                          onMealChanged: (next) =>
                              setState(() => _mealType = next),
                          onViewChanged: (next) => setState(() => _view = next),
                          onOpenHistoryScreen: _openMealReuseScreen,
                          onOmniboxChanged: _onOmniboxChanged,
                          onToggleAiDraftsExpanded: _toggleAiDraftsExpanded,
                          onResetAiConversation: _resetAiConversation,
                          onSendAi: _sendAi,
                          onSendAiWithPhoto: () =>
                              _sendAi(_omniboxCtrl.text, includePhoto: true),
                          onPreviewReferencePhoto: () {
                            final bytes = _referencePhotoBytes;
                            if (bytes != null) {
                              unawaited(
                                showCaptureReferencePhotoPreview(context, bytes),
                              );
                            }
                          },
                          onRemoveReferencePhoto: _clearReferencePhoto,
                          onOpenManualSheet: () => openCaptureManualMealSheet(
                            context,
                            mealType: _mealType,
                            initialName: _omniboxCtrl.text.trim(),
                          ),
                          onOpenPersonalFood: (f, d) => logCapturePersonalFood(
                            context,
                            food: f,
                            mealType: _mealType,
                            date: d,
                          ),
                          onLogReferenceFood: (i, d) => logCaptureReferenceFood(
                            context,
                            item: i,
                            mealType: _mealType,
                            date: d,
                          ),
                          onCreateCustomFood: (d) =>
                              createAndLogCaptureCustomFood(
                                context,
                                controller: _ctrl,
                                currentSelectedDate: () => ref
                                    .read(bodyTraceControllerProvider)
                                    .selectedDate,
                                onSavingChanged: (v) {
                                  if (mounted) setState(() => _savingRef = v);
                                },
                                mealType: _mealType,
                                initialName: _omniboxCtrl.text.trim(),
                                date: d,
                              ),
                          onLoggedAndClose: () => Navigator.pop(context, true),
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
