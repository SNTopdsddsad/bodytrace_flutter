import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';

String workoutError(Object error) => switch (error) {
  ApiException e => e.message,
  FormatException e => e.message,
  _ => '训练数据加载或保存失败，请重试。',
};

/// Floating stadium charcoal / coral feedback banner consistent with BodyScreen.
void showWorkoutFeedback(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final tokens = context.tokens;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        backgroundColor: isError ? tokens.coral : tokens.charcoal,
        shape: const StadiumBorder(),
        duration: const Duration(seconds: 3),
        content: Text(
          message,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: tokens.inkOnDark,
          ),
        ),
      ),
    );
}

/// Remove only this route when its owner's session (or log generation) ends.
class WorkoutRouteGuard extends ConsumerStatefulWidget {
  const WorkoutRouteGuard({super.key, required this.child, this.log = false});
  final Widget child;
  final bool log;

  @override
  ConsumerState<WorkoutRouteGuard> createState() => _GuardState();
}

class _GuardState extends ConsumerState<WorkoutRouteGuard> {
  late final int owner, generation;

  @override
  void initState() {
    super.initState();
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    owner = ctrl.sessionGeneration;
    generation = ctrl.workoutLogGeneration;
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = ref.read(bodyTraceControllerProvider.notifier);
    final valid = ref.watch(
      bodyTraceControllerProvider.select(
        (s) =>
            s.isAuthenticated &&
            owner == ctrl.sessionGeneration &&
            (!widget.log || generation == ctrl.workoutLogGeneration),
      ),
    );
    if (valid) return widget.child;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
    return const SizedBox.shrink();
  }
}

Future<bool> confirmWorkout(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) {
        final tokens = c.tokens;
        return AlertDialog(
          backgroundColor: tokens.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BodyTraceTokens.cardRadius),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
          content: Text(
            message,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: tokens.inkSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              style: TextButton.styleFrom(foregroundColor: tokens.inkSecondary),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              style: TextButton.styleFrom(foregroundColor: tokens.coral),
              child: Text(
                action,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    ) ??
    false;

/// Circular translucent white back button matching v2 Sticker Journal.
class WorkoutBackButton extends StatelessWidget {
  const WorkoutBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: '返回',
      child: Material(
        color: tokens.card.withValues(alpha: 0.84),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            if (onPressed != null) {
              onPressed!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              Icons.chevron_left_rounded,
              size: 24,
              color: tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact fixed-height top bar capsule matching `SupplementsScreen._TopActionPill`
/// so switching tabs never causes vertical layout shift.
class WorkoutTopActionPill extends StatelessWidget {
  const WorkoutTopActionPill({
    super.key,
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final enabled = onTap != null;
    final bg = !enabled
        ? tokens.pillMuted
        : filled
        ? tokens.charcoal
        : tokens.card.withValues(alpha: 0.94);
    final fg = !enabled
        ? tokens.inkMuted
        : filled
        ? tokens.inkOnDark
        : tokens.inkPrimary;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        boxShadow: filled || !enabled ? null : BodyTraceTokens.airyCardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: filled ? FontWeight.w600 : FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Subtle 12pt top pastel dissolve so scrolling cards never clip flat under top chrome.
class WorkoutTopFadeOverlay extends StatelessWidget {
  const WorkoutTopFadeOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final topColor = context.tokens
        .ambientGradient(AmbientWash.sage)
        .colors
        .first;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: 12,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [topColor, topColor.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Gentle editorial section header above cards.
class WorkoutSectionHeader extends StatelessWidget {
  const WorkoutSectionHeader({
    super.key,
    required this.title,
    this.meta,
    this.trailing,
  });

  final String title;
  final String? meta;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.inkSecondary,
            ),
          ),
          const Spacer(),
          if (trailing != null)
            trailing!
          else if (meta != null)
            Text(
              meta!,
              style: TextStyle(
                fontSize: 11.5,
                color: tokens.inkMuted,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
        ],
      ),
    );
  }
}

enum WorkoutTagTone { pill, sage, honey, coral }

/// Borderless micro pill tag for PR badges, deltas, and equipment notes.
class WorkoutMicroTag extends StatelessWidget {
  const WorkoutMicroTag({
    super.key,
    required this.label,
    this.tone = WorkoutTagTone.pill,
    this.maxWidth = 180,
  });

  final String label;
  final WorkoutTagTone tone;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (Color bg, Color fg) = switch (tone) {
      WorkoutTagTone.pill => (tokens.pill, tokens.inkSecondary),
      WorkoutTagTone.sage => (tokens.sageSoft, tokens.sage),
      WorkoutTagTone.honey => (
        tokens.honeySoft,
        Color.lerp(tokens.honey, tokens.inkPrimary, 0.42)!,
      ),
      WorkoutTagTone.coral => (tokens.coralSoft, tokens.coral),
    };
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: tone == WorkoutTagTone.pill
              ? FontWeight.w500
              : FontWeight.w600,
          color: fg,
          fontFeatures: AppTheme.tabularNums,
        ),
      ),
    );
    if (maxWidth == null) return pill;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: pill,
    );
  }
}

/// Adaptive-height v2 bottom-sheet frame with drag handle, close button,
/// keyboard avoidance, and always-reachable primary CTA button.
class WorkoutSheetFrame extends StatelessWidget {
  const WorkoutSheetFrame({
    super.key,
    required this.title,
    required this.fields,
    required this.save,
    required this.label,
    this.subtitle,
    this.error,
  });

  final String title;
  final String? subtitle;
  final String label;
  final List<Widget> fields;
  final String? error;
  final VoidCallback? save;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final screenH = MediaQuery.sizeOf(context).height;
    final topPad = MediaQuery.paddingOf(context).top;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final available = math.max(160.0, screenH - topPad - keyboard);
    final maxSheetH = math.min(available * 0.90, screenH * 0.88);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetH),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: tokens.pillMuted,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.inkMuted,
                                  fontFeatures: AppTheme.tabularNums,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      BodyTraceSheetCloseButton(
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: fields,
                      ),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.coralSoft,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        error!,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: tokens.coral,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(onPressed: save, child: Text(label)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stat cell data for borderless open-air workout KPI rows.
class WorkoutStatItem {
  const WorkoutStatItem({
    required this.label,
    required this.value,
    this.suffix,
    this.change,
    this.changeSign = 0,
  });

  final String label;
  final String value;
  final String? suffix;
  final String? change;

  /// `> 0` renders sage encouragement, `< 0` renders soft peach, `0` muted grey.
  final int changeSign;
}

class WorkoutStats extends StatelessWidget {
  const WorkoutStats(
    this.stats, {
    super.key,
    this.align = CrossAxisAlignment.center,
    this.valueFontSize = 17,
  });

  final List<WorkoutStatItem> stats;
  final CrossAxisAlignment align;
  final double valueFontSize;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textAlign = switch (align) {
      CrossAxisAlignment.start => TextAlign.left,
      CrossAxisAlignment.end => TextAlign.right,
      _ => TextAlign.center,
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in stats)
          Expanded(
            child: Column(
              crossAxisAlignment: align,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: align == CrossAxisAlignment.start
                      ? Alignment.centerLeft
                      : Alignment.center,
                  child: Text.rich(
                    TextSpan(
                      text: item.value,
                      style: TextStyle(
                        fontSize: valueFontSize,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                      children: [
                        if (item.suffix != null)
                          TextSpan(
                            text: item.suffix,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: tokens.inkMuted,
                            ),
                          ),
                      ],
                    ),
                    textAlign: textAlign,
                  ),
                ),
                if (item.change != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.change!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: textAlign,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: item.changeSign != 0
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: item.changeSign > 0
                          ? tokens.sage
                          : item.changeSign < 0
                          ? tokens.peach
                          : tokens.inkMuted,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Proposal A card aesthetic (set chips + clean single-line summary + hairline footer)
/// combined with Proposal B's gym-ready `+ 加一组` quick-append action.
class WorkoutEntryCard extends StatelessWidget {
  const WorkoutEntryCard(
    this.entry, {
    super.key,
    required this.edit,
    required this.remove,
    this.quickAddSet,
    this.detail,
    this.showExerciseTitle = true,
  });

  final WorkoutLogEntry entry;
  final VoidCallback? edit;
  final VoidCallback? remove;
  final VoidCallback? quickAddSet;
  final VoidCallback? detail;

  /// When `false` (used on `WorkoutExerciseDetailScreen`), renders the formatted
  /// business date as the heading so the exercise name is never repeated.
  final bool showExerciseTitle;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final c = e.comparison;
    final tokens = context.tokens;

    final isBodyweight = isPureBodyweightEntry(e);
    final String deltaLabel;
    final WorkoutTagTone deltaTone;
    if (c.isFirstRecord) {
      deltaLabel = '首次基准';
      deltaTone = WorkoutTagTone.pill;
    } else if (isBodyweight) {
      final rd = c.repsDelta ?? 0;
      if (rd > 0) {
        deltaLabel = '↑ +$rd 次';
        deltaTone = WorkoutTagTone.sage;
      } else if (rd < 0) {
        deltaLabel = '$rd 次';
        deltaTone = WorkoutTagTone.pill;
      } else {
        deltaLabel = '次数持平';
        deltaTone = WorkoutTagTone.pill;
      }
    } else {
      final vd = c.volumeDeltaKg ?? 0;
      final pct = c.volumeDeltaPct;
      final pctPart = pct == null
          ? ''
          : ' (${pct > 0 ? '+' : ''}${formatKg(pct)}%)';
      if (vd > 0) {
        deltaLabel = '↑ ${formatSignedKg(vd)}$pctPart';
        deltaTone = WorkoutTagTone.sage;
      } else if (vd < 0) {
        deltaLabel = '${formatSignedKg(vd)}$pctPart';
        deltaTone = WorkoutTagTone.pill;
      } else {
        deltaLabel = '容量持平';
        deltaTone = WorkoutTagTone.pill;
      }
    }

    final headingText = showExerciseTitle
        ? e.exerciseName
        : BizDate.displayHeader(e.date);

    return AiryCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: detail,
                  behavior: HitTestBehavior.opaque,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        headingText,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                          letterSpacing: -0.15,
                          fontFeatures: showExerciseTitle
                              ? null
                              : AppTheme.tabularNums,
                        ),
                      ),
                      if (e.exerciseId == null)
                        const WorkoutMicroTag(label: '已删快照')
                      else if (e.exerciseArchived)
                        const WorkoutMicroTag(label: '已归档'),
                      if (c.isVolumePr)
                        const WorkoutMicroTag(
                          label: '✦ 容量新高',
                          tone: WorkoutTagTone.honey,
                        ),
                      if (c.isMaxWeightPr)
                        const WorkoutMicroTag(
                          label: '重量新高',
                          tone: WorkoutTagTone.sage,
                        ),
                    ],
                  ),
                ),
              ),
              if (detail != null)
                Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      detail!();
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '走势',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkSecondary,
                            ),
                          ),
                          const SizedBox(width: 1),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: tokens.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (_) {
              const collapseThreshold = 10;
              const previewCount = 8;
              final collapsed = e.sets.length > collapseThreshold;
              final visibleSets = collapsed
                  ? e.sets.take(previewCount)
                  : e.sets;
              final hiddenCount = e.sets.length - previewCount;
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in visibleSets)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9.5,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text.rich(
                        TextSpan(
                          text: isBodyweightSet(s)
                              ? '自重'
                              : formatKg(s.weightKg),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                          children: [
                            TextSpan(
                              text: ' × ',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w400,
                                color: tokens.inkMuted,
                              ),
                            ),
                            TextSpan(text: '${s.reps}'),
                          ],
                        ),
                      ),
                    ),
                  if (collapsed)
                    GestureDetector(
                      onTap: edit,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9.5,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.pill,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '+$hiddenCount 组',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkSecondary,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (e.note != null && e.note!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              e.note!,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: tokens.inkSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text.rich(
                TextSpan(
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                  children: isBodyweight
                      ? [
                          const TextSpan(text: '自重 · 共 '),
                          TextSpan(
                            text: '${e.totalReps} 次',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          const TextSpan(text: ' · 单组最高 '),
                          TextSpan(
                            text: '${maxSetReps(e.sets)} 次',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ]
                      : [
                          const TextSpan(text: '容量 '),
                          TextSpan(
                            text: '${formatKg(e.totalVolumeKg)} kg',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          const TextSpan(text: ' · 最大 '),
                          TextSpan(
                            text: '${formatKg(e.maxWeightKg)} kg',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ],
                ),
              ),
              WorkoutMicroTag(label: deltaLabel, tone: deltaTone),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 8),
          Row(
            children: [
              if (quickAddSet != null) ...[
                BodyTraceSoftChip(
                  label: '+ 加一组',
                  onTap: quickAddSet,
                  backgroundColor: tokens.sageSoft,
                  foregroundColor: tokens.sage,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5.5,
                  ),
                  fontSize: 12,
                ),
                const SizedBox(width: 7),
              ],
              BodyTraceSoftChip(
                label: '编辑',
                onTap: edit,
                backgroundColor: tokens.pill,
                foregroundColor: tokens.inkPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5.5,
                ),
                fontSize: 12,
              ),
              const Spacer(),
              Tooltip(
                message: '撤销打卡',
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: remove == null
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            remove!();
                          },
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 15,
                            color: remove == null
                                ? tokens.inkMuted
                                : tokens.coral,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '撤销',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: remove == null
                                  ? tokens.inkMuted
                                  : tokens.coral,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> undoWorkout(
  BuildContext context,
  BodyTraceController ctrl,
  WorkoutLogEntry e,
) async {
  final epoch = ctrl.sessionGeneration;
  final generation = ctrl.workoutLogGeneration;
  if (!await confirmWorkout(
    context,
    '撤销打卡？',
    '${BizDate.displayHeader(e.date)}的「${e.exerciseName}」将从训练历史中移除。',
    '撤销打卡',
  )) {
    return;
  }
  if (!context.mounted ||
      ctrl.sessionGeneration != epoch ||
      ctrl.workoutLogGeneration != generation) {
    return;
  }
  try {
    await ctrl.deleteWorkoutLog(e);
    if (context.mounted) {
      showWorkoutFeedback(context, '已撤销「${e.exerciseName}」打卡');
    }
  } catch (error) {
    if (context.mounted) {
      showWorkoutFeedback(context, workoutError(error), isError: true);
    }
  }
}
