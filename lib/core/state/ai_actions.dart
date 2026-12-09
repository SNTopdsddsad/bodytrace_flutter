/// AI 营养估算会话模型、DeepSeek BYOK 本机安全密钥读写、连通性探测与多轮对话生成动作。
///
/// 严格遵守 `AGENTS.md`：DeepSeek API Key 仅保存在本机 `SecureKeyValueStore` 中并按账号绑定，
/// 绝不上传至 BodyTrace 服务端；`notifyAi()` 同步递增 `aiRevision` 以支持窄切片精准刷新。
part of 'app_state.dart';

/// 单轮或多轮 AI 营养估算对话的可变会话容器。
class AiConversation {
  /// 当前待核对或已入账的食物营养草稿列表。
  List<NutritionDraft> drafts = [];

  /// 联网检索引用的网页来源列表。
  List<WebSource> sources = [];

  /// 模型建议的快捷追问词条。
  List<String> replies = [];

  /// 最近最多 6 条的对话上下文历史。
  final history = <Map<String, String>>[];

  String input = '', reply = '', error = '', searchWarning = '';
  bool webSearchUsed = false;
  bool visionUsed = false;
  bool requestUsesVision = false;
  AiStage stage = AiStage.idle;
  CancelToken? generation;
  bool writing = false;
  (String, MealType)? pausedTarget;
}

/// AI 配置管理、连通性探测与营养估算生成扩展动作。
extension AiActions on BodyTraceController {
  /// 当前活跃的 AI 营养对话实例。
  AiConversation get ai => _conversation;

  /// 当前账号在本机安全存储中绑定的 AI 模型配置。
  DeepSeekConfig? get aiConfig => _aiConfig;

  /// 是否检测到旧版未按账号隔离的历史密钥（已自动清理并提示重新绑定）。
  bool get legacyAiKey => _legacyAiKey;

  /// 当前对话草稿是否已全部处理完毕（均已记餐或存入食物库）。
  bool get isAiSessionSettled =>
      ai.drafts.isNotEmpty &&
      ai.drafts.every(
        (d) => d.status == DraftStatus.logged || d.status == DraftStatus.stored,
      );

  /// 广播 AI 配置或对话草稿状态更新：仅递增 `aiRevision` 与 `deepSeekKeyConfigured`，不惊动无关根 Tab。
  void notifyAi() => _data = _data.copyWith(
    deepSeekKeyConfigured: _aiConfig != null,
    aiRevision: _data.aiRevision + 1,
  );

  /// 若上一轮草稿已全部结清且无在途请求，自动重置为空白新对话。
  bool resetAiConversationIfSettled({bool notify = true}) {
    if (!mounted ||
        ai.writing ||
        ai.generation != null ||
        !isAiSessionSettled) {
      return false;
    }
    ai.generation?.cancel();
    _conversation = AiConversation();
    if (notify) notifyAi();
    return true;
  }

  /// 取消所有在途 AI 请求并清空内存中的密钥引用与对话上下文。
  void _resetAiMemory() {
    for (final request in _aiRequests.toList()) {
      request.cancel();
    }
    _aiRequests.clear();
    _conversation.generation = null;
    _aiConfig = null;
    _conversation = AiConversation();
  }

  /// 清理早期版本未绑定 `userId` 的全局遗留密钥键位。
  Future<void> _removeLegacyAiKeys() async {
    for (final key in [
      StorageKeys.deepSeekApiKey,
      StorageKeys.deepSeekBaseUrl,
      StorageKeys.deepSeekModel,
    ]) {
      if (await _secureStore.read(key) != null) {
        if (key == StorageKeys.deepSeekApiKey) _legacyAiKey = true;
        await _secureStore.delete(key);
      }
    }
  }

  /// 从本机安全存储恢复归属于指定用户 [owner] 的 BYOK 配置；跨账号残留自动擦除。
  Future<void> _restoreAiConfig(String owner, int epoch) =>
      _changeAuthStorage(() async {
        final raw = await _secureStore.read(StorageKeys.deepSeekConfig);
        if (!_currentSession(epoch)) return;
        if (_data.user != null && _data.user!.id != owner) _resetAiMemory();
        _aiConfig = DeepSeekConfig.restore(raw, owner);
        if (raw != null && _aiConfig == null) {
          await _secureStore.delete(StorageKeys.deepSeekConfig);
        }
      });

  /// 保存或清除当前账号在本机 `SecureKeyValueStore` 中的 AI 模型配置。
  Future<void> setAiConfig(DeepSeekConfig? config) async {
    final epoch = _sessionEpoch;
    if (!_data.isAuthenticated ||
        (config != null && config.userId != _data.user?.id)) {
      throw const AiError('账号已切换。');
    }
    if (ai.writing) throw const AiError('请等待本次记餐完成。');
    if (!_data.isDemo) {
      await _changeAuthStorage(() async {
        if (!_currentSession(epoch)) return;
        if (config == null) {
          await _secureStore.delete(StorageKeys.deepSeekConfig);
        } else {
          await _secureStore.write(StorageKeys.deepSeekConfig, config.encode());
        }
      });
    }
    if (!_currentSession(epoch)) return;
    for (final request in _aiRequests.toList()) {
      request.cancel();
    }
    ai.generation = null;
    _aiConfig = config;
    _legacyAiKey = false;
    notifyAi();
  }

  /// 统一包裹 AI 网络请求，绑定会话代数守卫、取消令牌监听与超时保护。
  Future<T> _withAiRequest<T>(
    CancelToken token,
    int seconds,
    Future<T> Function() run,
  ) async {
    if (!_data.isAuthenticated || token.isCancelled) {
      throw const AiError('已停止生成');
    }
    final epoch = _sessionEpoch;
    _aiRequests.add(token);
    try {
      final result =
          await Future.any<T>([
            run(),
            token.whenCancel.then<T>((_) => throw const AiError('已停止生成')),
          ]).timeout(
            Duration(seconds: seconds),
            onTimeout: () {
              token.cancel();
              throw AiError(
                _aiConfig?.isOfficialDeepSeek ?? true
                    ? 'DeepSeek 响应超时，请重试。'
                    : 'AI 服务响应超时，请重试。',
              );
            },
          );
      if (token.isCancelled || !_currentSession(epoch)) {
        throw const AiError('已停止生成');
      }
      return result;
    } finally {
      _aiRequests.remove(token);
    }
  }

  /// 测试候选 AI 配置的模型端点与密钥连通性。
  Future<void> probeAi(DeepSeekConfig config, CancelToken token) =>
      _withAiRequest(token, 15, () async {
        if (config.userId != _data.user?.id) throw const AiError('账号已切换。');
        if (!_data.isDemo) await _aiClient.testConnection(config, token);
      });

  /// 读取已配置的 AI 凭据；未配置时抛出中文引导错误。
  DeepSeekConfig get _requiredConfig =>
      _aiConfig ?? (throw const AiError('请先配置 AI 模型与本机 API Key。'));

  /// 在新建个人食物表单中根据食物名称与品牌单次预填每 100g 营养估算值。
  Future<NutritionEstimate> prefillAi(
    String name,
    String brand,
    CancelToken token,
  ) => _withAiRequest(token, 30, () async {
    if (_data.isDemo) {
      await Future<void>.delayed(const Duration(milliseconds: 180));
      return _demoEstimate(name, [], prefill: true);
    }
    return _aiClient.estimate(_requiredConfig, name, token, brand: brand);
  });

  /// 手动中止正在进行的 AI 营养生成请求。
  void stopAi() {
    ai.generation?.cancel();
    ai.generation = null;
    ai.stage = AiStage.idle;
    ai.requestUsesVision = false;
    notifyAi();
  }

  /// 开启新一轮空白对话（存在未决待核对入库/记餐状态时禁止覆盖）。
  void newAiConversation() {
    if (ai.writing ||
        ai.drafts.any(
          (d) =>
              d.status == DraftStatus.foodUnknown ||
              d.status == DraftStatus.mealUnknown,
        )) {
      return;
    }
    ai.generation?.cancel();
    _conversation = AiConversation();
    notifyAi();
  }

  /// 发送自然语言描述或餐照字节，结合个人食物库与标准成分表生成/修订营养草稿。
  Future<void> sendAi(String raw, {Uint8List? imageBytes}) async {
    final text = raw.trim();
    if ((text.isEmpty && imageBytes == null) ||
        ai.generation != null ||
        ai.writing) {
      return;
    }
    if (isAiSessionSettled) {
      resetAiConversationIfSettled(notify: false);
    }
    final chat = ai;
    final token = CancelToken();
    final useVision =
        imageBytes != null &&
        (_data.isDemo || (_aiConfig?.supportsVision ?? false));
    chat.input = text;
    chat.error = '';
    chat.searchWarning = '';
    chat.generation = token;
    chat.requestUsesVision = useVision;
    chat.stage = useVision ? AiStage.preparingImage : AiStage.searching;
    notifyAi();
    try {
      final result = await _withAiRequest(token, 45, () async {
        if (_data.isDemo) {
          chat.stage = useVision ? AiStage.estimating : AiStage.searching;
          notifyAi();
          await Future<void>.delayed(const Duration(milliseconds: 180));
          return _demoEstimate(text, chat.drafts, hasImage: useVision);
        }
        final config = _requiredConfig;
        if (imageBytes != null && !config.supportsVision && text.isEmpty) {
          throw const AiError('当前模型不支持识图，请补充文字描述或切换支持视觉的模型。');
        }
        var foods = _data.foods;
        final terms = text.isEmpty
            ? const <String>[]
            : extractReferenceSearchTerms(text);
        if (!_data.foodsLoaded || terms.isNotEmpty) {
          chat.stage = AiStage.searching;
          notifyAi();
        }
        // 并发检索个人食物库与权威标准食物参考库，为大模型提供精准营养锚点。
        final references = await Future.wait([
          if (!_data.foodsLoaded)
            _repo
                .searchFoods(cancelToken: token)
                .then((result) {
                  foods = result;
                  return <ReferenceFoodItem>[];
                })
                .onError<ApiException>((e, stack) {
                  if (e.isUnauthorized || token.isCancelled) throw e;
                  return <ReferenceFoodItem>[];
                }),
          for (final term in terms)
            _repo
                .searchReferenceFoods(term, cancelToken: token)
                .onError<ApiException>((e, stack) {
                  if (e.isUnauthorized || token.isCancelled) throw e;
                  return <ReferenceFoodItem>[];
                }),
        ], eagerError: true);
        if (token.isCancelled) throw const AiError('已停止生成');
        final byCode = {
          for (final f in references.expand((r) => r)) f.foodCode: f,
        };
        return _aiClient.estimate(
          config,
          text,
          token,
          personal: selectPersonalFoodContext(text, foods, chat.drafts),
          previous: chat.drafts,
          history: chat.history,
          references: byCode.values.take(10).toList(),
          imageBytes: config.supportsVision ? imageBytes : null,
          onStage: (stage) {
            if (chat.generation == token && chat == ai && chat.stage != stage) {
              chat.stage = stage;
              notifyAi();
            }
          },
        );
      });
      if (chat.generation != token || chat != ai) return;
      chat.drafts = chat.drafts.isEmpty
          ? result.items
          : revisePendingDrafts(chat.drafts, result.items);
      chat.reply = result.reply;
      chat.sources = result.sources;
      chat.searchWarning = result.searchWarning ?? '';
      chat.webSearchUsed = result.webSearchUsed;
      chat.visionUsed = result.visionUsed;
      chat.replies = result.replies;
      final historyPrompt = result.visionUsed
          ? (text.isEmpty ? '📷 看图估卡' : '📷 看图估卡 · $text')
          : text;
      chat.history.addAll([
        {'role': 'user', 'content': historyPrompt},
        {'role': 'assistant', 'content': result.reply},
      ]);
      if (chat.history.length > 6) {
        chat.history.removeRange(0, chat.history.length - 6);
      }
      chat.input = '';
    } catch (e) {
      if (chat.generation == token && chat == ai) chat.error = _aiMessage(e);
    } finally {
      if (chat.generation == token && chat == ai) {
        chat.generation = null;
        chat.stage = AiStage.idle;
        chat.requestUsesVision = false;
        notifyAi();
      }
    }
  }

  /// 将 AI 与网络异常规范化为用户可读的中文错误提示。
  String _aiMessage(Object e) => e is AiError
      ? e.message
      : e is ApiException
      ? e.message
      : '操作失败，请重试。';
}
