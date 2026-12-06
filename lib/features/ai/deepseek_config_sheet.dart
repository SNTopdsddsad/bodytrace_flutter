import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/deepseek_config.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';

Future<void> showDeepSeekConfig(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ConfigSheet(),
    );

class _ConfigSheet extends ConsumerStatefulWidget {
  const _ConfigSheet();

  @override
  ConsumerState<_ConfigSheet> createState() => _ConfigState();
}

class _ConfigState extends ConsumerState<_ConfigSheet> {
  late final TextEditingController url, model, keyInput;
  late final String? owner;
  late final AiConversation original;
  CancelToken? request;
  String message = '';
  bool messageIsError = false;
  bool visible = false, busy = false;

  @override
  void initState() {
    super.initState();
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    original = ctrl.ai;
    owner = ref.read(bodyTraceControllerProvider).user?.id;
    url = TextEditingController(
      text: ctrl.aiConfig?.baseUrl ?? officialDeepSeek,
    );
    model = TextEditingController(
      text: ctrl.aiConfig?.model ?? defaultDeepSeekModel,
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
        final c = DeepSeekConfig(
          userId: owner!,
          baseUrl: url.text,
          model: model.text,
          apiKey: keyInput.text.isEmpty
              ? ctrl.aiConfig?.apiKey ?? ''
              : keyInput.text,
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
    final state = ref.watch(bodyTraceControllerProvider);
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    if (state.user?.id != owner ||
        !state.isAuthenticated ||
        ctrl.ai != original) {
      return const SizedBox.shrink();
    }
    final stored = ctrl.aiConfig;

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
                    'DeepSeek 本机 API Key',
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
            state.isDemo
                ? '演示模式使用离线示例，无需真实密钥。'
                : '密钥仅加密保存在本机，退出账号时清除。饮食描述与相关食物资料将直发 DeepSeek 官方。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.55,
              color: tokens.inkSecondary,
            ),
          ),
          if (ctrl.legacyAiKey) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
          const SizedBox(height: 16),
          BodyTraceLabeledField(
            fieldKey: const ValueKey('deepseek_base_url'),
            label: '官方 Base URL',
            controller: url,
            enabled: !busy,
            hintText: officialDeepSeek,
            textInputAction: TextInputAction.next,
            fontSize: 13.5,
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
            hintText: stored == null
                ? '输入 sk- 开头的密钥'
                : maskApiKey(stored.apiKey),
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
                          stored != null) {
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
            hintText: defaultDeepSeekModel,
            textInputAction: TextInputAction.done,
            fontSize: 13.5,
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '网页搜索有结果按次计费，模型按 token 用量计费。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: tokens.inkMuted,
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
