import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/bodytrace_tokens.dart';

enum SegmentedPillStyle {
  /// Translucent white track + matte charcoal `#1E1D1B` selected pill.
  darkActive,

  /// Muted `#EAE9E6` track + pure-white selected pill (used by 相机 | 输入).
  lightActive,

  /// Soft warm-grey `#F3F1ED` track + matte charcoal selected pill, visible on
  /// pure-white cards and bottom sheets where translucent white would disappear.
  onCard,
}

/// Centered segmented capsule matching `Segmented Pill` in `docs/design.md`.
class SegmentedPill<T> extends StatelessWidget {
  const SegmentedPill({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.style = SegmentedPillStyle.darkActive,
    this.compact = false,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final SegmentedPillStyle style;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final trackColor = switch (style) {
      SegmentedPillStyle.darkActive => tokens.card.withValues(
        alpha: tokens.isDark ? 0.86 : 0.78,
      ),
      SegmentedPillStyle.lightActive => tokens.card.withValues(
        alpha: tokens.isDark ? 0.78 : 0.66,
      ),
      SegmentedPillStyle.onCard => tokens.pill,
    };

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, label) in items)
            _SegmentItem(
              label: label,
              active: value == selected,
              style: style,
              compact: compact,
              onTap: () {
                if (value != selected) {
                  HapticFeedback.selectionClick();
                  onChanged(value);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _SegmentItem extends StatelessWidget {
  const _SegmentItem({
    required this.label,
    required this.active,
    required this.style,
    required this.compact,
    required this.onTap,
  });

  final String label;
  final bool active;
  final SegmentedPillStyle style;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final darkPill = style != SegmentedPillStyle.lightActive;
    final activeBg = darkPill ? tokens.charcoal : tokens.elevatedPill;
    final activeFg = darkPill ? tokens.inkOnDark : tokens.inkPrimary;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 15,
          vertical: compact ? 5.5 : 7,
        ),
        decoration: BoxDecoration(
          color: active ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: active && style == SegmentedPillStyle.lightActive
              ? tokens.pillShadow
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: compact ? 11.5 : 12.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? activeFg : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}
