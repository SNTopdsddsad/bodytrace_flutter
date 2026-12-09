import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/deepseek_config.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';

/// 打开本机 AI 模型与 API Key 安全配置底部弹窗（密钥仅保存在本机 `SecureKeyValueStore`）。
Future<void> showDeepSeekConfig(
  BuildContext context, {
  AiProviderPreset? initialProvider,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _ConfigSheet(initialProvider: initialProvider),
);

/// 支持「DeepSeek 官方 / OpenAI 兼容端点」双模式与多模态视觉开关的配置表单。
class _ConfigSheet extends ConsumerStatefulWidget {
  const _ConfigSheet({this.initialProvider});

  final AiProviderPreset? initialProvider;

  @override
  ConsumerState<_ConfigSheet> createState() => _ConfigState();
}

class _ConfigState extends ConsumerState<_ConfigSheet> {
  late final TextEditingController url, model, keyInput;
  late final String? owner;
  late final AiConversation original;
  late AiProviderPreset provider;
  late bool supportsVision;
  late String _officialUrl;
  late String _officialModel;
  late String _compatUrl;
  late String _compatModel;
  CancelToken? request;
  String message = '';
  bool messageIsError = false;
  bool visible = false, busy = false;

  @override
  void initState() {
    super.initState();
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final stored = ctrl.aiConfig;
    original = ctrl.ai;
    owner = ref.read(bodyTraceControllerProvider).user?.id;
    provider =
        widget.initialProvider ??
        stored?.provider ??
        AiProviderPreset.deepseekOfficial;
    _officialUrl = stored != null && stored.isOfficialDeepSeek
        ? stored.baseUrl
        : officialDeepSeek;
    _officialModel = stored != null && stored.isOfficialDeepSeek
        ? stored.model
        : defaultDeepSeekModel;
    _compatUrl = stored != null && !stored.isOfficialDeepSeek
        ? stored.baseUrl
        : '';
    _compatModel = stored != null && !stored.isOfficialDeepSeek
        ? stored.model
        : '';
    supportsVision = stored != null && !stored.isOfficialDeepSeek
        ? stored.supportsVision
        : provider == AiProviderPreset.openaiCompatible;
    url = TextEditingController(
      text: provider == AiProviderPreset.deepseekOfficial
          ? _officialUrl
          : _compatUrl,
    );
    model = TextEditingController(
      text: provider == AiProviderPreset.deepseekOfficial
          ? _officialModel
          : _compatModel,
    );
    keyInput = TextEditingController();
  }

  @override
  void dispose() {
    request?.cancel();
    url.dispose();
    model.dispose();
    keyInput.dispose();
    super.dispose();
  }

  void _switchProvider(AiProviderPreset next) {
    if (provider == next || busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (provider == AiProviderPreset.deepseekOfficial) {
        _officialUrl = url.text;
        _officialModel = model.text;
      } else {
        _compatUrl = url.text;
        _compatModel = model.text;
      }
      provider = next;
      if (next == AiProviderPreset.deepseekOfficial) {
        url.text = _officialUrl.trim().isEmpty
            ? officialDeepSeek
            : _officialUrl;
        model.text = _officialModel.trim().isEmpty
            ? defaultDeepSeekModel
            : _officialModel;
      } else {
        url.text = _compatUrl;
        model.text = _compatModel;
        if (_compatUrl.trim().isEmpty && _compatModel.trim().isEmpty) {
          supportsVision = true;
        }
      }
      keyInput.clear();
      visible = false;
      message = '';
      messageIsError = false;
    });
  }

  void _applyTemplate(AiCompatibleTemplate template) {
    if (busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      final prevHost = Uri.tryParse(url.text.trim())?.host.toLowerCase();
      final nextHost = Uri.tryParse(template.baseUrl)?.host.toLowerCase();
      if (prevHost != nextHost) {
        keyInput.clear();
        visible = false;
      }
      url.text = template.baseUrl;
      model.text = template.model;
      _compatUrl = template.baseUrl;
      _compatModel = template.model;
      supportsVision = template.supportsVision;
      message = '';
      messageIsError = false;
    });
  }

  Future<void> submit({
    bool test = false,
    bool save = false,
    bool clear = false,
  }) async {
    if (busy || owner == null) return;
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    if (original != ctrl.ai) return;
    setState(() {
      busy = true;
      message = '';
      messageIsError = false;
    });
    final token = CancelToken();
    request = token;
    try {
      if (clear) {
        await ctrl.setAiConfig(null);
      } else {
        final stored = ctrl.aiConfig;
        final canReuseStoredKey =
            stored != null &&
            stored.provider == provider &&
            (provider == AiProviderPreset.deepseekOfficial ||
                Uri.tryParse(url.text.trim())?.host.toLowerCase() ==
                    Uri.tryParse(stored.baseUrl)?.host.toLowerCase());
        final c = DeepSeekConfig(
          userId: owner!,
          provider: provider,
          baseUrl: url.text,
          model: model.text,
          apiKey: keyInput.text.isEmpty
              ? (canReuseStoredKey ? stored.apiKey : '')
              : keyInput.text,
          supportsVision:
              provider == AiProviderPreset.openaiCompatible && supportsVision,
        );
        if (test) {
          await ctrl.probeAi(c, token);
          if (!mounted || original != ctrl.ai) return;
          message = ref.read(bodyTraceControllerProvider).isDemo
              ? '本机演示配置有效'
              : '连接成功 · ${c.chatUrl} · ${c.model}';
          messageIsError = false;
        }
        if (save) await ctrl.setAiConfig(c);
      }
      if (mounted && (clear || save)) Navigator.pop(context);
    } catch (e) {
      message = e is AiError ? e.message : '配置操作失败，请重试。';
      messageIsError = true;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          request = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 仅通过 select 监听当前账号会话与 aiRevision，隔离饮食/补剂/指标等无关状态刷新
    final (userId, isAuthenticated, isDemo, _, _) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.user?.id,
          s.isAuthenticated,
          s.isDemo,
          s.aiRevision,
          s.sessionEpoch,
        ),
      ),
    );
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    if (userId != owner || !isAuthenticated || ctrl.ai != original) {
      return const SizedBox.shrink();
    }
    final stored = ctrl.aiConfig;
    final isOfficial = provider == AiProviderPreset.deepseekOfficial;
    final canReuseStoredKey =
        stored != null &&
        stored.provider == provider &&
        (isOfficial ||
            Uri.tryParse(url.text.trim())?.host.toLowerCase() ==
                Uri.tryParse(stored.baseUrl)?.host.toLowerCase());
    final reuseKeyHint = canReuseStoredKey
        ? maskApiKey(stored.apiKey)
        : (isOfficial ? '输入 sk- 开头的 DeepSeek 密钥' : '输入对应平台的 API Key');

    return PopScope(
      canPop: !busy,
      child: BodyTraceSheetFrame(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI 模型与本机 Key',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: busy ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isDemo
                  ? '演示模式使用离线示例，无需真实密钥。'
                  : isOfficial
                  ? '密钥仅加密保存在本机，退出账号时清除。饮食描述与相关食物资料将直发 DeepSeek 官方。'
                  : '密钥仅加密保存在本机，退出账号时清除。饮食描述与开启看图后的压缩餐照将直发你填写的 HTTPS 端点。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: tokens.inkSecondary,
              ),
            ),
            if (ctrl.legacyAiKey) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.coralSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '旧密钥未绑定账号，请重新配置。',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.coral,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Center(
              child: AbsorbPointer(
                absorbing: busy,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SegmentedPill<AiProviderPreset>(
                    selected: provider,
                    style: SegmentedPillStyle.darkActive,
                    onChanged: _switchProvider,
                    items: const [
                      (AiProviderPreset.deepseekOfficial, 'DeepSeek 官方'),
                      (AiProviderPreset.openaiCompatible, 'OpenAI 兼容'),
                    ],
                  ),
                ),
              ),
            ),
            if (!isOfficial) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final template in aiCompatibleTemplates)
                    BodyTraceSoftChip(
                      label: template.label,
                      selected:
                          url.text.trim() == template.baseUrl &&
                          model.text.trim() == template.model,
                      fontSize: 12,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      onTap: busy ? null : () => _applyTemplate(template),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            BodyTraceLabeledField(
              fieldKey: const ValueKey('deepseek_base_url'),
              label: isOfficial ? '官方 Base URL' : 'HTTPS Base URL',
              controller: url,
              enabled: !busy,
              hintText: isOfficial
                  ? officialDeepSeek
                  : 'https://api.openai.com/v1',
              textInputAction: TextInputAction.next,
              fontSize: 13.5,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            BodyTraceLabeledField(
              fieldKey: const ValueKey('deepseek_api_key'),
              label: 'API Key',
              controller: keyInput,
              enabled: !busy,
              obscureText: !visible,
              enableSuggestions: false,
              autocorrect: false,
              hintText: reuseKeyHint,
              textInputAction: TextInputAction.next,
              fontSize: 13.5,
              suffixIcon: IconButton(
                tooltip: visible ? '隐藏密钥' : '显示密钥',
                onPressed: busy
                    ? null
                    : () => setState(() {
                        visible = !visible;
                        if (visible &&
                            keyInput.text.isEmpty &&
                            canReuseStoredKey) {
                          keyInput.text = stored.apiKey;
                        }
                      }),
                icon: Icon(
                  visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 19,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
            const SizedBox(height: 12),
            BodyTraceLabeledField(
              fieldKey: const ValueKey('deepseek_model'),
              label: '模型名称',
              controller: model,
              enabled: !busy,
              hintText: isOfficial
                  ? defaultDeepSeekModel
                  : '如 qwen-vl-plus / gemini-2.5-flash / gpt-4o-mini',
              textInputAction: TextInputAction.done,
              fontSize: 13.5,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            if (isOfficial)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: tokens.pill,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '官方模式将强制开启联网核查营养标签（异常时自动降级），有结果按次计费，模型按 token 计费。',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'DeepSeek 官方暂不支持识图；如需「拍照自动看图估卡」，可切换上方「OpenAI 兼容」配置视觉模型。',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              )
            else
              GestureDetector(
                onTap: busy
                    ? null
                    : () => setState(() => supportsVision = !supportsVision),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.pill,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '支持拍照看图估卡（视觉）',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '开启后可将压缩餐照发给该模型识图估卡',
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.4,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch.adaptive(
                        key: const ValueKey('ai_supports_vision_switch'),
                        value: supportsVision,
                        activeTrackColor: tokens.charcoal,
                        activeThumbColor: tokens.inkOnDark,
                        inactiveTrackColor: tokens.pillMuted,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => supportsVision = v),
                      ),
                    ],
                  ),
                ),
              ),
            if (busy) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  backgroundColor: tokens.pill,
                  valueColor: AlwaysStoppedAnimation<Color>(tokens.charcoal),
                ),
              ),
            ],
            if (message.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: messageIsError ? tokens.coralSoft : tokens.sageSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: messageIsError ? tokens.coral : tokens.sage,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : () => submit(test: true, save: true),
              child: const Text('测试并保存'),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                BodyTraceSoftChip(
                  label: '测试连接',
                  onTap: busy ? null : () => submit(test: true),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                ),
                BodyTraceSoftChip(
                  label: '仅保存',
                  onTap: busy ? null : () => submit(save: true),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                ),
                if (stored != null)
                  BodyTraceSoftChip(
                    label: '清除本地密钥',
                    backgroundColor: tokens.coralSoft,
                    foregroundColor: tokens.coral,
                    onTap: busy ? null : () => submit(clear: true),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
