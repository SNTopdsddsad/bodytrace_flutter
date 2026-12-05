import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';

/// Shared bottom sheet to edit a meal entry's grams with proportional snapshot
/// scaling (used by both Screen 01 long-press menu and Screen 04 detail view).
Future<double?> showMealGramsEditorSheet(
  BuildContext context,
  MealEntry entry,
) async {
  final controller = TextEditingController(
    text: NutritionMath.formatNumber(entry.grams),
  );
  final tokens = context.tokens;
  try {
    return await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        String? errorText;
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '调整份量（按当前快照等比折算）',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in const [
                        100.0,
                        150.0,
                        200.0,
                        250.0,
                        300.0,
                      ])
                        ActionChip(
                          backgroundColor: tokens.pill,
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                          label: Text('${preset.round()}g'),
                          onPressed: () {
                            controller.text = preset.round().toString();
                            if (errorText != null) {
                              setSheetState(() => errorText = null);
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setSheetState(() => errorText = null);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: '输入克数（1 - 5000）',
                      suffixText: 'g',
                      errorText: errorText,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () {
                      final parsed = double.tryParse(controller.text.trim());
                      if (parsed == null || parsed < 1 || parsed > 5000) {
                        setSheetState(() => errorText = '请输入 1–5000 之间的克数');
                        return;
                      }
                      Navigator.of(sheetCtx).pop(parsed);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.charcoal,
                      foregroundColor: tokens.inkOnDark,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('保存克数'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  } finally {
    controller.dispose();
  }
}

/// Option D · Action descriptor inside the in-place charcoal context capsule.
class MealContextAction<T> {
  const MealContextAction({
    required this.value,
    required this.label,
    required this.icon,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool destructive;
}

/// Option D · Displays a compact, borderless charcoal capsule anchored above
/// (or below, when near the top edge) the long-pressed meal row or header.
Future<T?> showMealContextPillMenu<T>({
  required BuildContext context,
  required Rect anchorRect,
  required List<MealContextAction<T>> actions,
}) {
  final tokens = context.tokens;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭快捷菜单',
    barrierColor: tokens.charcoal.withValues(alpha: 0.14),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogContext, _, _) {
      final media = MediaQuery.of(dialogContext);
      final screen = media.size;
      final topSafe = media.padding.top + 12;
      final bottomSafe = media.padding.bottom + 12;
      const estimatedHeight = 46.0;
      final placeAbove = anchorRect.top - estimatedHeight - 10 >= topSafe;
      final top = placeAbove
          ? (anchorRect.top - estimatedHeight - 10)
          : (anchorRect.bottom + 10).clamp(
              topSafe,
              screen.height - bottomSafe - estimatedHeight,
            );
      final rightInset = (screen.width - anchorRect.right).clamp(16.0, 28.0);

      return Stack(
        children: [
          Positioned(
            top: top,
            left: 16,
            right: rightInset,
            child: Align(
              alignment: Alignment.centerRight,
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: screen.width - 32),
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.charcoal,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: BodyTraceTokens.floatingDockShadow,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < actions.length; i++) ...[
                            if (i > 0)
                              Container(
                                width: 1,
                                height: 16,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                color: tokens.inkOnDark.withValues(alpha: 0.18),
                              ),
                            _ContextPillButton<T>(
                              action: actions[i],
                              onSelected: (value) =>
                                  Navigator.of(dialogContext).pop(value),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _ContextPillButton<T> extends StatelessWidget {
  const _ContextPillButton({required this.action, required this.onSelected});

  final MealContextAction<T> action;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fg = action.destructive ? tokens.coralOnDark : tokens.inkOnDark;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onSelected(action.value);
      },
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(action.icon, size: 15, color: fg),
            const SizedBox(width: 5),
            Text(
              action.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: action.destructive
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Option A · Two-stage left-swipe container inside a meal pouch card.
///
/// - Gentle swipe reveals a soft pastel coral capsule (`actionWidth`).
/// - Deep swipe past ~44% width (when [fullSwipeLabel] is set) triggers haptic
///   feedback and commits on release with zero modal confirmation.
/// - Only one tile in the list stays revealed at a time via [openSwipeKey].
class SwipeableMealActionTile extends StatefulWidget {
  const SwipeableMealActionTile({
    super.key,
    required this.swipeKey,
    required this.openSwipeKey,
    required this.actionLabel,
    required this.onTriggerAction,
    required this.child,
    this.fullSwipeLabel,
    this.actionWidth = 78,
    this.actionSemanticLabel,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.borderRadius = 14,
  });

  final String swipeKey;
  final ValueNotifier<String?> openSwipeKey;
  final String actionLabel;
  final String? fullSwipeLabel;
  final double actionWidth;
  final String? actionSemanticLabel;
  final VoidCallback onTriggerAction;
  final VoidCallback? onTap;
  final void Function(Rect anchorRect)? onLongPress;
  final bool enabled;
  final double borderRadius;
  final Widget child;

  @override
  State<SwipeableMealActionTile> createState() =>
      _SwipeableMealActionTileState();
}

class _SwipeableMealActionTileState extends State<SwipeableMealActionTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  Animation<double>? _offsetAnim;
  double _offset = 0;
  double _tileWidth = 320;
  bool _fullCommitArmed = false;

  bool get _supportsFullSwipe => widget.fullSwipeLabel != null;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_tickAnimation);
    widget.openSwipeKey.addListener(_handleOpenKeyChanged);
  }

  @override
  void didUpdateWidget(covariant SwipeableMealActionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openSwipeKey != widget.openSwipeKey) {
      oldWidget.openSwipeKey.removeListener(_handleOpenKeyChanged);
      widget.openSwipeKey.addListener(_handleOpenKeyChanged);
    }
    if (!widget.enabled && _offset != 0) {
      _animateTo(0);
    }
  }

  @override
  void dispose() {
    widget.openSwipeKey.removeListener(_handleOpenKeyChanged);
    _animController.dispose();
    super.dispose();
  }

  void _tickAnimation() {
    final anim = _offsetAnim;
    if (anim != null && mounted) {
      setState(() => _offset = anim.value);
    }
  }

  void _handleOpenKeyChanged() {
    if (widget.openSwipeKey.value != widget.swipeKey && _offset < -0.5) {
      _fullCommitArmed = false;
      _animateTo(0);
    }
  }

  void _animateTo(double target) {
    _animController.stop();
    _offsetAnim = Tween<double>(begin: _offset, end: target).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0);
  }

  double get _fullSwipeThreshold => (_tileWidth * 0.44).clamp(124.0, 210.0);

  void _handleDragStart(DragStartDetails details) {
    if (!widget.enabled) return;
    _animController.stop();
    if (widget.openSwipeKey.value != null &&
        widget.openSwipeKey.value != widget.swipeKey) {
      widget.openSwipeKey.value = null;
    }
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    final delta = details.primaryDelta ?? 0;
    final raw = _offset + delta;
    double next;
    if (raw >= 0) {
      next = 0;
    } else if (_supportsFullSwipe) {
      next = raw.clamp(-_tileWidth * 0.64, 0.0);
    } else {
      final minReveal = -widget.actionWidth;
      if (raw >= minReveal) {
        next = raw;
      } else {
        // Gentle elastic resistance beyond the revealed action button.
        next = minReveal + (raw - minReveal) * 0.22;
      }
    }

    final armed = _supportsFullSwipe && next <= -_fullSwipeThreshold;
    if (armed != _fullCommitArmed) {
      _fullCommitArmed = armed;
      if (armed) HapticFeedback.mediumImpact();
    }
    setState(() => _offset = next);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    final velocity = details.primaryVelocity ?? 0;
    final fastFullFling =
        _supportsFullSwipe &&
        velocity < -950 &&
        _offset <= -(widget.actionWidth * 0.85);
    if ((_supportsFullSwipe && _offset <= -_fullSwipeThreshold) ||
        fastFullFling) {
      if (!_fullCommitArmed) HapticFeedback.mediumImpact();
      _fullCommitArmed = false;
      if (widget.openSwipeKey.value == widget.swipeKey) {
        widget.openSwipeKey.value = null;
      }
      _animController.stop();
      widget.onTriggerAction();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _offset < -0.5) {
          _animateTo(0);
        }
      });
      return;
    }

    _fullCommitArmed = false;
    final shouldReveal =
        _offset <= -(widget.actionWidth * 0.46) ||
        (velocity < -260 && _offset < -14);
    if (shouldReveal) {
      widget.openSwipeKey.value = widget.swipeKey;
      _animateTo(-widget.actionWidth);
    } else {
      if (widget.openSwipeKey.value == widget.swipeKey) {
        widget.openSwipeKey.value = null;
      }
      _animateTo(0);
    }
  }

  void _handleDragCancel() {
    if (!widget.enabled) return;
    _fullCommitArmed = false;
    if (_offset <= -(widget.actionWidth * 0.5)) {
      widget.openSwipeKey.value = widget.swipeKey;
      _animateTo(-widget.actionWidth);
    } else {
      if (widget.openSwipeKey.value == widget.swipeKey) {
        widget.openSwipeKey.value = null;
      }
      _animateTo(0);
    }
  }

  void _handleForegroundTap() {
    if (_offset < -4) {
      if (widget.openSwipeKey.value == widget.swipeKey) {
        widget.openSwipeKey.value = null;
      }
      _animateTo(0);
      return;
    }
    if (widget.openSwipeKey.value != null) {
      widget.openSwipeKey.value = null;
      return;
    }
    widget.onTap?.call();
  }

  void _handleLongPress() {
    if (!widget.enabled || widget.onLongPress == null) return;
    if (_offset < -4) {
      _animateTo(0);
    }
    if (widget.openSwipeKey.value != null) {
      widget.openSwipeKey.value = null;
    }
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;
    final origin = renderBox.localToGlobal(Offset.zero);
    HapticFeedback.mediumImpact();
    widget.onLongPress!(origin & renderBox.size);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth.isFinite && constraints.maxWidth > 0) {
          _tileWidth = constraints.maxWidth;
        }
        final revealWidth = (-_offset).clamp(0.0, _tileWidth);
        final isRevealed = _offset < -4;
        final radius = BorderRadius.circular(widget.borderRadius);
        final foregroundContent = AbsorbPointer(
          absorbing: isRevealed,
          child: widget.child,
        );

        return ClipRRect(
          borderRadius: radius,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Transform.translate(
                offset: Offset(_offset, 0),
                child: GestureDetector(
                  behavior: isRevealed
                      ? HitTestBehavior.opaque
                      : HitTestBehavior.translucent,
                  onTap: widget.onTap == null && isRevealed
                      ? _handleForegroundTap
                      : null,
                  onHorizontalDragStart: widget.enabled
                      ? _handleDragStart
                      : null,
                  onHorizontalDragUpdate: widget.enabled
                      ? _handleDragUpdate
                      : null,
                  onHorizontalDragEnd: widget.enabled ? _handleDragEnd : null,
                  onHorizontalDragCancel: widget.enabled
                      ? _handleDragCancel
                      : null,
                  onLongPress: widget.enabled && widget.onLongPress != null
                      ? _handleLongPress
                      : null,
                  child: widget.onTap == null
                      ? foregroundContent
                      : InkWell(
                          onTap: _handleForegroundTap,
                          borderRadius: radius,
                          child: foregroundContent,
                        ),
                ),
              ),
              if (revealWidth > 2)
                Positioned(
                  right: 0,
                  top: 4,
                  bottom: 4,
                  width: revealWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Semantics(
                      button: true,
                      label: widget.actionSemanticLabel ?? widget.actionLabel,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            if (widget.openSwipeKey.value == widget.swipeKey) {
                              widget.openSwipeKey.value = null;
                            }
                            _animateTo(0);
                            widget.onTriggerAction();
                          },
                          borderRadius: radius,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: _fullCommitArmed
                                  ? tokens.coral
                                  : tokens.coralSoft,
                              borderRadius: radius,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.delete_outline_rounded,
                                    size: 15,
                                    color: _fullCommitArmed
                                        ? tokens.inkOnDark
                                        : tokens.coral,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    _fullCommitArmed
                                        ? widget.fullSwipeLabel!
                                        : widget.actionLabel,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _fullCommitArmed
                                          ? tokens.inkOnDark
                                          : tokens.coral,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Borderless sticker-journal confirmation dialog for `DELETE /api/v1/meals`.
///
/// Explicitly displays both food entry count and meal photo count from the
/// exact `MealGroup` snapshot whose `version` will be submitted.
Future<bool> showClearMealConfirmDialog({
  required BuildContext context,
  required String date,
  required String today,
  required MealGroup group,
}) async {
  final tokens = context.tokens;
  final datePrefix = date == today ? '今日' : BizDate.displayMonthDay(date);
  final entryCount = group.entries.length;
  final photoCount = group.photos.length;
  final summaryLine = switch ((entryCount > 0, photoCount > 0)) {
    (true, true) => '将同时删除 $entryCount 条食物记录和 $photoCount 张餐照，清空后无法恢复。',
    (true, false) => '将删除 $entryCount 条食物记录（当前无餐照），清空后无法恢复。',
    (false, true) => '将删除 $photoCount 张餐照（当前无食物记录），清空后无法恢复。',
    (false, false) => '当前餐次已为空，确认后不会删除任何记录。',
  };

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: tokens.card,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BodyTraceTokens.cardRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '清空$datePrefix${group.label}？',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              summaryLine,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.pill,
                    foregroundColor: tokens.inkPrimary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '取消',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.coralSoft,
                    foregroundColor: tokens.coral,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '确认清空',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return confirmed == true;
}

/// Floating charcoal undo pill displayed cleanly above the FloatingDock during
/// the single-entry delayed-delete window.
class MealDeleteUndoBar extends StatelessWidget {
  const MealDeleteUndoBar({
    super.key,
    required this.pending,
    required this.onUndo,
    required this.onDismiss,
    this.duration = const Duration(milliseconds: 4500),
  });

  final PendingMealDeletion pending;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 200) {
          onDismiss();
        }
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: BodyTraceTokens.floatingDockShadow,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Material(
              color: tokens.charcoal,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 11),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: tokens.honey,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '已删除「${pending.entry.name}」',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkOnDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            onUndo();
                          },
                          style: TextButton.styleFrom(
                            backgroundColor: tokens.inkOnDark.withValues(
                              alpha: 0.14,
                            ),
                            foregroundColor: tokens.honey,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: const StadiumBorder(),
                          ),
                          child: const Text(
                            '撤销',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 2.5,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(pending.token),
                      tween: Tween<double>(begin: 1.0, end: 0.0),
                      duration: duration,
                      builder: (_, value, _) => Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: value.clamp(0.0, 1.0),
                          child: Container(
                            color: tokens.honey.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
