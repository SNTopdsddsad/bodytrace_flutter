import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/bodytrace_tokens.dart';

/// Borderless open-air stat cell (`v2 / Open-Air Stat Cell`).
class OpenAirStat extends StatelessWidget {
  const OpenAirStat({
    super.key,
    required this.label,
    required this.value,
    this.align = CrossAxisAlignment.start,
    this.valueColor,
  });

  final String label;
  final String value;
  final CrossAxisAlignment align;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            height: 1.35,
            fontWeight: FontWeight.w400,
            color: tokens.inkMuted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: valueColor ?? tokens.inkPrimary,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
      ],
    );
  }
}

/// Pure-white gentle `tips` card matching `docs/design.md` §4.
class TipsCard extends StatelessWidget {
  const TipsCard({
    super.key,
    required this.body,
    this.title = 'tips',
  });

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(BodyTraceTokens.tipsRadius),
        boxShadow: BodyTraceTokens.airyCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.65,
              color: tokens.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
