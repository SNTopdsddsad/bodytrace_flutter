import 'package:flutter/material.dart';

import '../../../core/theme/bodytrace_tokens.dart';

/// 登录卡片底部的《用户协议》与《隐私政策》合规引导行。
class LoginComplianceFooter extends StatelessWidget {
  const LoginComplianceFooter({
    super.key,
    required this.onOpenTerms,
    required this.onOpenPrivacy,
  });

  final VoidCallback onOpenTerms;
  final VoidCallback onOpenPrivacy;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final mutedStyle = TextStyle(
      fontSize: 12,
      height: 1.4,
      color: tokens.inkMuted,
    );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('登录即表示阅读并同意', style: mutedStyle),
        _LegalInlineLink(
          key: const ValueKey('login-terms-link'),
          label: '《用户协议》',
          semanticLabel: '阅读用户协议',
          onTap: onOpenTerms,
        ),
        Text('与', style: mutedStyle),
        _LegalInlineLink(
          key: const ValueKey('login-privacy-link'),
          label: '《隐私政策》',
          semanticLabel: '阅读隐私政策',
          onTap: onOpenPrivacy,
        ),
      ],
    );
  }
}

class _LegalInlineLink extends StatelessWidget {
  const _LegalInlineLink({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: tokens.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
