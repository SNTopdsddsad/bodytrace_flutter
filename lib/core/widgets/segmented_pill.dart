import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/bodytrace_tokens.dart';

enum SegmentedPillStyle {
  /// Translucent white track + matte charcoal `#1E1D1B` selected pill.
  darkActive,

  /// Muted `#EAE9E6` track + pure-white selected pill (used by 相机 | 输入).
  lightActive,
}

/// Centered segmented capsule matching `Segmented Pill` in `docs/design.md`.
class SegmentedPill<T> extends StatelessWidget {
  const SegmentedPill({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.style = SegmentedPillStyle.darkActive,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final SegmentedPillStyle style;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final trackColor = style == SegmentedPillStyle.darkActive
        ? tokens.card.withValues(alpha: 0.78)
        : tokens.pillMuted;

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
    required this.onTap,
  });

  final String label;
  final bool active;
  final SegmentedPillStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final activeBg =
        style == SegmentedPillStyle.darkActive ? tokens.charcoal : tokens.card;
    final activeFg = style == SegmentedPillStyle.darkActive
        ? tokens.inkOnDark
        : tokens.inkPrimary;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
        decoration: BoxDecoration(
          color: active ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: active && style == SegmentedPillStyle.lightActive
              ? const [
                  BoxShadow(
                    color: Color(0x14262422),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? activeFg : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}
