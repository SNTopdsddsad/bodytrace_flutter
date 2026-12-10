import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/legal/legal_documents.dart';
import '../../core/network/api_client.dart';
import '../../core/network/debug_log_store.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/debug_log_sheet.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import '../legal/legal_document_screen.dart';
import '../onboarding/onboarding_screen.dart';
import 'widgets/login_compliance_footer.dart';

enum _LoginTab { phone, email }

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  _LoginTab _tab = _LoginTab.phone;
  final _phoneCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _serverCtrl = TextEditingController();

  bool _showServerInput = false;
  bool _sendingOtp = false;
  int _cooldownSeconds = 0;
  Timer? _timer;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _serverCtrl.text = ref.read(bodyTraceControllerProvider).baseUrl;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _serverCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final phone = _phoneCtrl.text.trim();
    if (phone.isEmpty) {
      setState(() => _localError = '请先输入中国大陆手机号。');
      return;
    }
    setState(() {
      _sendingOtp = true;
      _localError = null;
    });
    try {
      await _syncServerUrl();
      await ref.read(bodyTraceControllerProvider.notifier).sendPhoneOtp(phone);
      if (!mounted) return;
      _startCooldown(60);
      showBodyTraceToast(
        context,
        '验证码已发送，请查收短信。',
        aboveDock: false,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.retryAfterSeconds != null && error.retryAfterSeconds! > 0) {
        _startCooldown(error.retryAfterSeconds!);
      }
      setState(() => _localError = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _localError = formatUserError(
          error,
          fallback: '验证码发送失败，请稍后重试。',
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingOtp = false);
    }
  }

  void _startCooldown(int seconds) {
    _timer?.cancel();
    setState(() => _cooldownSeconds = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _cooldownSeconds <= 1) {
        timer.cancel();
        if (mounted) setState(() => _cooldownSeconds = 0);
        return;
      }
      setState(() => _cooldownSeconds--);
    });
  }

  Future<void> _submit() async {
    setState(() => _localError = null);
    try {
      await _syncServerUrl();
      if (!mounted) return;
      final notifier = ref.read(bodyTraceControllerProvider.notifier);
      if (_tab == _LoginTab.phone) {
        final phone = _phoneCtrl.text.trim();
        final code = _otpCtrl.text.trim();
        if (phone.isEmpty || code.isEmpty) {
          setState(() => _localError = '请填写手机号与验证码。');
          return;
        }
        await notifier.signInWithPhoneOtp(phone: phone, code: code);
      } else {
        final email = _emailCtrl.text.trim();
        final password = _passwordCtrl.text;
        if (email.isEmpty || password.isEmpty) {
          setState(() => _localError = '请填写邮箱与密码。');
          return;
        }
        await notifier.signInWithEmail(email: email, password: password);
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _localError = error.message);
    } catch (error) {
      if (mounted) {
        setState(
          () => _localError = formatUserError(
            error,
            fallback: '登录失败，请检查网络或服务端配置。',
          ),
        );
      }
    }
  }

  Future<void> _retrySavedSession() async {
    HapticFeedback.lightImpact();
    setState(() => _localError = null);
    try {
      await _syncServerUrl();
      if (!mounted) return;
      await ref.read(bodyTraceControllerProvider.notifier).reconnectSession();
    } on ApiException catch (error) {
      if (mounted) setState(() => _localError = error.message);
    } catch (error) {
      if (mounted) {
        setState(
          () => _localError = formatUserError(
            error,
            fallback: '连接失败，请检查网络后重试。',
          ),
        );
      }
    }
  }

  Future<void> _restoreDefaultServer() async {
    _serverCtrl.text = AppConfig.defaultBaseUrl();
    try {
      await _syncServerUrl();
      if (mounted) setState(() => _localError = null);
    } catch (error) {
      if (mounted) {
        setState(
          () => _localError = formatUserError(
            error,
            fallback: '恢复默认服务端失败，请重试。',
          ),
        );
      }
    }
  }

  Future<void> _syncServerUrl() async {
    final trimmed = _serverCtrl.text.trim();
    final current = ref.read(bodyTraceControllerProvider).baseUrl;
    if (trimmed.isNotEmpty && AppConfig.normalizeBaseUrl(trimmed) != current) {
      await ref.read(bodyTraceControllerProvider.notifier).updateBaseUrl(trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final errorText = _localError ?? (state.hasSavedSession ? null : state.errorMessage);

    return AmbientScaffold(
      wash: AmbientWash.green,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            child: Column(
              children: [
                const SizedBox(height: 12),
                StickerHero(
                  assetPath: StickerAssets.bun,
                  size: 112,
                  sparkleColor: tokens.sage.withValues(alpha: 0.56),
                ),
                const SizedBox(height: 10),
                Text(
                  'BodyTrace',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '把每日食光、补剂与身体变化装进轻盈口袋',
                  style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
                ),
                const SizedBox(height: 22),
                if (state.hasSavedSession) ...[
                  AiryCard(
                    key: const Key('saved-session-reconnect-card'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tokens.honeySoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.cloud_off_rounded,
                                size: 18,
                                color: tokens.peach,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '检测到上次登录会话',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    state.errorMessage ??
                                        '恢复网络后可直接重试连接，无需重新收短信',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tokens.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: state.busy ? null : _retrySavedSession,
                          style: FilledButton.styleFrom(
                            backgroundColor: tokens.charcoal,
                            foregroundColor: tokens.inkOnDark,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: Text(
                            state.busy ? '正在重试连接...' : '点击重试连接',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                SegmentedPill<_LoginTab>(
                  selected: _tab,
                  onChanged: (next) => setState(() {
                    _tab = next;
                    _localError = null;
                  }),
                  items: const [
                    (_LoginTab.phone, '手机号登录'),
                    (_LoginTab.email, '邮箱登录'),
                  ],
                ),
                const SizedBox(height: 16),
                AiryCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_tab == _LoginTab.phone) ...[
                        TextField(
                          controller: _phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            hintText: '输入 11 位手机号（支持 +86）',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _otpCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  hintText: '短信验证码',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            TextButton(
                              onPressed: (_sendingOtp || _cooldownSeconds > 0)
                                  ? null
                                  : _sendOtp,
                              style: TextButton.styleFrom(
                                backgroundColor: tokens.pill,
                                foregroundColor: tokens.inkPrimary,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: Text(
                                _cooldownSeconds > 0
                                    ? '${_cooldownSeconds}s'
                                    : (_sendingOtp ? '发送中' : '获取验证码'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        TextField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(hintText: '邮箱地址'),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _passwordCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(hintText: '登录密码'),
                        ),
                      ],
                      if (errorText != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          errorText,
                          style: TextStyle(fontSize: 12.5, color: tokens.coral),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: state.busy ? null : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.charcoal,
                          foregroundColor: tokens.inkOnDark,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: Text(
                          state.busy ? '正在连接...' : '登录 BodyTrace',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      LoginComplianceFooter(
                        onOpenTerms: () =>
                            openLegalDocument(context, LegalDocType.terms),
                        onOpenPrivacy: () =>
                            openLegalDocument(context, LegalDocType.privacy),
                      ),
                      if (kDebugMode) ...[
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(
                              () => _showServerInput = !_showServerInput,
                            );
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: tokens.inkMuted,
                          ),
                          child: Text(
                            _showServerInput
                                ? '收起服务端地址'
                                : '服务端地址：${state.baseUrl}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (_showServerInput) ...[
                          TextField(
                            controller: _serverCtrl,
                            keyboardType: TextInputType.url,
                            decoration: const InputDecoration(
                              hintText: '例如 https://www.aigcwe.com',
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '默认连接线上地址，本地联调可改为 http://127.0.0.1:3000',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _restoreDefaultServer,
                                child: const Text(
                                  '恢复默认服务端',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ] else if (state.baseUrl != AppConfig.defaultBaseUrl())
                        TextButton(
                          onPressed: state.busy ? null : _restoreDefaultServer,
                          child: const Text('恢复默认服务端'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        ref
                            .read(bodyTraceControllerProvider.notifier)
                            .enterDemoMode();
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: tokens.card.withValues(alpha: 0.9),
                        foregroundColor: tokens.inkPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                      label: const Text(
                        '先用贴纸演示数据逛逛',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('login-replay-onboarding-button'),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).push(
                          PageRouteBuilder<void>(
                            pageBuilder: (_, _, _) =>
                                const OnboardingScreen(isReplay: true),
                            transitionsBuilder: (_, anim, _, child) =>
                                FadeTransition(opacity: anim, child: child),
                          ),
                        );
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: tokens.card.withValues(alpha: 0.68),
                        foregroundColor: tokens.inkSecondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      icon: const Icon(Icons.collections_bookmark_outlined, size: 15),
                      label: const Text(
                        '初见指南',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 10),
                  ListenableBuilder(
                    listenable: DebugLogStore.instance,
                    builder: (ctx, _) {
                      final count = DebugLogStore.instance.entries.length;
                      return TextButton.icon(
                        onPressed: () => showDebugLogSheet(ctx),
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.inkSecondary,
                        ),
                        icon: const Icon(Icons.bug_report_outlined, size: 16),
                        label: Text(
                          '查看接口调试日志（$count）',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
