import 'package:flutter/material.dart';

import '../../core/models/supplement_models.dart';
import '../../core/theme/bodytrace_tokens.dart';

/// Unified visual accents for the 7 supplement time slots, derived exclusively
/// from [BodyTraceTokens] so slot headers, chips, and badges share one palette.
class SupplementSlotStyle {
  const SupplementSlotStyle({
    required this.accent,
    required this.soft,
    required this.shortLabel,
    required this.icon,
  });

  final Color accent;
  final Color soft;
  final String shortLabel;
  final IconData icon;

  static SupplementSlotStyle of(SupplementSlot slot, BodyTraceTokens tokens) {
    return switch (slot) {
      SupplementSlot.morningEmpty => SupplementSlotStyle(
        accent: tokens.honey,
        soft: tokens.honeySoft,
        shortLabel: '晨起',
        icon: Icons.wb_sunny_outlined,
      ),
      SupplementSlot.breakfast => SupplementSlotStyle(
        accent: tokens.amber,
        soft: tokens.amberSoft,
        shortLabel: '早餐',
        icon: Icons.wb_twilight_rounded,
      ),
      SupplementSlot.lunch => SupplementSlotStyle(
        accent: tokens.sage,
        soft: tokens.sageSoft,
        shortLabel: '午餐',
        icon: Icons.light_mode_outlined,
      ),
      SupplementSlot.dinner => SupplementSlotStyle(
        accent: tokens.peach,
        soft: tokens.peachSoft,
        shortLabel: '晚餐',
        icon: Icons.nights_stay_outlined,
      ),
      SupplementSlot.workout => SupplementSlotStyle(
        accent: tokens.blue,
        soft: tokens.blueSoft,
        shortLabel: '训练',
        icon: Icons.bolt_rounded,
      ),
      SupplementSlot.bedtime => SupplementSlotStyle(
        accent: tokens.lavender,
        soft: tokens.lavenderSoft,
        shortLabel: '睡前',
        icon: Icons.bedtime_outlined,
      ),
      SupplementSlot.anytime => SupplementSlotStyle(
        accent: tokens.inkMuted,
        soft: tokens.pill,
        shortLabel: '随时',
        icon: Icons.schedule_rounded,
      ),
    };
  }
}
