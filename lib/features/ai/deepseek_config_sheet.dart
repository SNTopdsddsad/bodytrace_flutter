import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ai/deepseek_config.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';

Future<void> showDeepSeekConfig(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.card,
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
        }
        if (save) await ctrl.setAiConfig(c);
      }
      if (mounted && (clear || save)) Navigator.pop(context);
    } catch (e) {
      message = e is AiError ? e.message : '配置操作失败，请重试。';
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
    final state = ref.watch(bodyTraceControllerProvider),
        ctrl = ref.read(bodyTraceControllerProvider.notifier);
    if (state.user?.id != owner ||
        !state.isAuthenticated ||
        ctrl.ai != original) {
      return const SizedBox.shrink();
    }
    final stored = ctrl.aiConfig;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'DeepSeek 本机 API Key',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                state.isDemo
                    ? '演示模式使用离线示例，无需真实密钥。'
                    : '密钥加密保存在本机，退出账号时清除。饮食描述与相关食物资料将直发 DeepSeek。',
              ),
              if (ctrl.legacyAiKey) const Text('旧密钥未绑定账号，请重新配置。'),
              TextField(
                controller: url,
                enabled: !busy,
                decoration: const InputDecoration(labelText: '官方 Base URL'),
              ),
              TextField(
                controller: keyInput,
                enabled: !busy,
                obscureText: !visible,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: stored == null
                      ? '输入 API Key'
                      : maskApiKey(stored.apiKey),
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
                      visible ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
              ),
              TextField(
                controller: model,
                enabled: !busy,
                decoration: const InputDecoration(labelText: '模型名称'),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('网页搜索有结果按次计费，模型按 token 用量计费。'),
              ),
              if (busy) const LinearProgressIndicator(),
              if (message.isNotEmpty) Text(message),
              FilledButton(
                onPressed: busy ? null : () => submit(test: true, save: true),
                child: const Text('测试并保存'),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => submit(test: true),
                    child: const Text('测试连接'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => submit(save: true),
                    child: const Text('仅保存'),
                  ),
                  if (stored != null)
                    TextButton(
                      onPressed: busy ? null : () => submit(clear: true),
                      child: const Text('清除本地密钥'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
