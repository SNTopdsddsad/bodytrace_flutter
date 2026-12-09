import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';

const workoutRestPresets = <int>[60, 90, 120, 180];

String formatRestCountdown(int seconds) {
  final clamped = seconds < 0 ? 0 : seconds;
  final mins = clamped ~/ 60;
  final secs = clamped % 60;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

@immutable
class WorkoutRestTimerState {
  const WorkoutRestTimerState({
    this.presetSeconds = 90,
    this.totalSeconds = 90,
    this.remainingSeconds = 0,
    this.running = false,
    this.finished = false,
    this.autoStartOnAddSet = true,
    this.panelVisible = false,
  });

  final int presetSeconds;
  final int totalSeconds;
  final int remainingSeconds;
  final bool running;
  final bool finished;
  final bool autoStartOnAddSet;
  final bool panelVisible;

  bool get isActive => running || remainingSeconds > 0 || finished;

  double get progress {
    if (finished) return 0;
    if (totalSeconds <= 0 || remainingSeconds <= 0) return 0;
    return (remainingSeconds / totalSeconds).clamp(0.0, 1.0);
  }

  WorkoutRestTimerState copyWith({
    int? presetSeconds,
    int? totalSeconds,
    int? remainingSeconds,
    bool? running,
    bool? finished,
    bool? autoStartOnAddSet,
    bool? panelVisible,
  }) => WorkoutRestTimerState(
    presetSeconds: presetSeconds ?? this.presetSeconds,
    totalSeconds: totalSeconds ?? this.totalSeconds,
    remainingSeconds: remainingSeconds ?? this.remainingSeconds,
    running: running ?? this.running,
    finished: finished ?? this.finished,
    autoStartOnAddSet: autoStartOnAddSet ?? this.autoStartOnAddSet,
    panelVisible: panelVisible ?? this.panelVisible,
  );
}

class WorkoutRestTimerNotifier extends StateNotifier<WorkoutRestTimerState> {
  WorkoutRestTimerNotifier({
    DateTime Function()? now,
    VoidCallback? onFinished,
  }) : _now = now ?? DateTime.now,
       _onFinished = onFinished ?? HapticFeedback.heavyImpact,
       super(const WorkoutRestTimerState());

  final DateTime Function() _now;
  final VoidCallback _onFinished;
  Timer? _timer;
  DateTime? _endAt;

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _scheduleTick() {
    _cancelTimer();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => sync());
  }

  void start([int? seconds]) {
    final target = (seconds ?? state.presetSeconds).clamp(5, 3600);
    _endAt = _now().add(Duration(seconds: target));
    state = state.copyWith(
      presetSeconds: seconds ?? state.presetSeconds,
      totalSeconds: target,
      remainingSeconds: target,
      running: true,
      finished: false,
      panelVisible: true,
    );
    _scheduleTick();
  }

  void selectPreset(int seconds, {bool startNow = true}) {
    if (startNow) {
      start(seconds);
    } else {
      state = state.copyWith(presetSeconds: seconds);
    }
  }

  void startIfAutoOnAddSet() {
    if (!state.autoStartOnAddSet) return;
    start();
  }

  void pause() {
    if (!state.running) return;
    final remaining = _computeRemaining();
    _cancelTimer();
    _endAt = null;
    if (remaining <= 0) {
      state = state.copyWith(
        remainingSeconds: 0,
        running: false,
        finished: true,
      );
      _onFinished();
      return;
    }
    state = state.copyWith(
      remainingSeconds: remaining,
      running: false,
      finished: false,
    );
  }

  void resume() {
    if (state.running) return;
    final target = state.remainingSeconds > 0
        ? state.remainingSeconds
        : state.presetSeconds;
    final total = state.remainingSeconds > 0
        ? math.max(state.totalSeconds, target)
        : target;
    _endAt = _now().add(Duration(seconds: target));
    state = state.copyWith(
      totalSeconds: total,
      remainingSeconds: target,
      running: true,
      finished: false,
      panelVisible: true,
    );
    _scheduleTick();
  }

  void togglePause() {
    if (state.running) {
      pause();
    } else {
      resume();
    }
  }

  void addSeconds([int delta = 15]) {
    if (delta <= 0) return;
    if (state.running) {
      final current = _computeRemaining();
      final next = (current + delta).clamp(1, 3600);
      _endAt = _now().add(Duration(seconds: next));
      state = state.copyWith(
        totalSeconds: math.max(state.totalSeconds, next),
        remainingSeconds: next,
        finished: false,
        panelVisible: true,
      );
      return;
    }
    if (state.finished || state.remainingSeconds == 0) {
      final next = delta.clamp(5, 3600);
      _endAt = _now().add(Duration(seconds: next));
      state = state.copyWith(
        totalSeconds: next,
        remainingSeconds: next,
        running: true,
        finished: false,
        panelVisible: true,
      );
      _scheduleTick();
      return;
    }
    final next = (state.remainingSeconds + delta).clamp(1, 3600);
    state = state.copyWith(
      totalSeconds: math.max(state.totalSeconds, next),
      remainingSeconds: next,
      finished: false,
    );
  }

  void reset({bool hidePanel = false}) {
    _cancelTimer();
    _endAt = null;
    state = state.copyWith(
      remainingSeconds: 0,
      totalSeconds: state.presetSeconds,
      running: false,
      finished: false,
      panelVisible: hidePanel ? false : state.panelVisible,
    );
  }

  void togglePanel() {
    state = state.copyWith(panelVisible: !state.panelVisible);
  }

  void setAutoStartOnAddSet(bool enabled) {
    state = state.copyWith(autoStartOnAddSet: enabled);
  }

  int _computeRemaining() {
    final end = _endAt;
    if (end == null) return state.remainingSeconds;
    final diffMs = end.difference(_now()).inMilliseconds;
    if (diffMs <= 0) return 0;
    return (diffMs / 1000).ceil();
  }

  void sync() {
    if (!state.running) return;
    final remaining = _computeRemaining();
    if (remaining <= 0) {
      _cancelTimer();
      _endAt = null;
      state = state.copyWith(
        remainingSeconds: 0,
        running: false,
        finished: true,
        panelVisible: true,
      );
      _onFinished();
      return;
    }
    if (remaining != state.remainingSeconds) {
      state = state.copyWith(remainingSeconds: remaining);
    }
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }
}

final workoutRestTimerProvider = StateNotifierProvider.autoDispose<
  WorkoutRestTimerNotifier,
  WorkoutRestTimerState
>((ref) {
  final ctrl = ref.watch(bodyTraceControllerProvider.notifier);
  ref.watch(
    bodyTraceControllerProvider.select(
      (s) => (
        s.isAuthenticated,
        s.mode,
        s.user?.id,
        s.baseUrl,
        ctrl.sessionGeneration,
      ),
    ),
  );
  return WorkoutRestTimerNotifier();
});

/// Compact top-bar timer toggle pill for `WorkoutsScreen`.
class WorkoutRestTimerTopChip extends ConsumerWidget {
  const WorkoutRestTimerTopChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final timer = ref.watch(workoutRestTimerProvider);
    final notifier = ref.read(workoutRestTimerProvider.notifier);

    if (timer.finished) {
      return _TimerChipShell(
        background: tokens.honeySoft,
        onTap: () {
          HapticFeedback.selectionClick();
          notifier.togglePanel();
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.notifications_active_outlined,
              size: 14,
              color: Color.lerp(tokens.honey, tokens.inkPrimary, 0.44),
            ),
            const SizedBox(width: 4),
            Text(
              '休息完',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color.lerp(tokens.honey, tokens.inkPrimary, 0.44),
              ),
            ),
          ],
        ),
      );
    }

    if (timer.running || timer.remainingSeconds > 0) {
      return _TimerChipShell(
        background: timer.running ? tokens.charcoal : tokens.card.withValues(alpha: 0.94),
        shadow: timer.running ? null : tokens.cardShadow,
        onTap: () {
          HapticFeedback.selectionClick();
          notifier.togglePanel();
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.timer_outlined,
              size: 14,
              color: timer.running
                  ? tokens.honeyOnCharcoal
                  : tokens.inkSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              formatRestCountdown(timer.remainingSeconds),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: timer.running ? tokens.inkOnDark : tokens.inkPrimary,
                fontFeatures: AppTheme.tabularNums,
              ),
            ),
          ],
        ),
      );
    }

    return Tooltip(
      message: '组间休息计时器',
      child: Material(
        color: timer.panelVisible
            ? tokens.charcoal
            : tokens.card.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            notifier.togglePanel();
          },
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              Icons.timer_outlined,
              size: 18,
              color: timer.panelVisible ? tokens.inkOnDark : tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _TimerChipShell extends StatelessWidget {
  const _TimerChipShell({
    required this.background,
    required this.onTap,
    required this.child,
    this.shadow,
  });

  final Color background;
  final VoidCallback onTap;
  final Widget child;
  final List<BoxShadow>? shadow;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      boxShadow: shadow,
    ),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10.5, vertical: 7),
          child: child,
        ),
      ),
    ),
  );
}

/// Floating matte charcoal rest-timer capsule pinned at bottom of `WorkoutsScreen`.
class WorkoutRestTimerFloatingBar extends ConsumerWidget {
  const WorkoutRestTimerFloatingBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final timer = ref.watch(workoutRestTimerProvider);
    final notifier = ref.read(workoutRestTimerProvider.notifier);

    if (!timer.panelVisible) return const SizedBox.shrink();

    final accentColor = timer.finished
        ? tokens.honeyOnCharcoal
        : tokens.sageOnCharcoal;
    final displayText = timer.finished
        ? '休息结束'
        : timer.remainingSeconds > 0
        ? formatRestCountdown(timer.remainingSeconds)
        : formatRestCountdown(timer.presetSeconds);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.charcoal,
        borderRadius: BorderRadius.circular(24),
        boxShadow: tokens.dockShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CustomPaint(
                    painter: _MiniTimerRingPainter(
                      progress: timer.isActive ? timer.progress : 1,
                      trackColor: tokens.inkOnDark.withValues(alpha: 0.16),
                      activeColor: accentColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timer.finished
                            ? '可以开始下一组'
                            : timer.running
                            ? '组间休息中'
                            : timer.remainingSeconds > 0
                            ? '计时已暂停'
                            : '组间休息计时',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: timer.finished
                              ? tokens.honeyOnCharcoal
                              : tokens.inkOnDark.withValues(alpha: 0.66),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          displayText,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: timer.finished
                                ? tokens.honeyOnCharcoal
                                : tokens.inkOnDark,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                _DarkMiniAction(
                  label: timer.running
                      ? '暂停'
                      : timer.remainingSeconds > 0
                      ? '继续'
                      : '开始',
                  emphasize: true,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    if (timer.running || timer.remainingSeconds > 0) {
                      notifier.togglePause();
                    } else {
                      notifier.start();
                    }
                  },
                ),
                const SizedBox(width: 5),
                _DarkMiniAction(
                  label: '+15s',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    notifier.addSeconds(15);
                  },
                ),
                const SizedBox(width: 2),
                Tooltip(
                  message: '重置计时',
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: timer.isActive
                        ? () {
                            HapticFeedback.selectionClick();
                            notifier.reset();
                          }
                        : null,
                    icon: Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: timer.isActive
                          ? tokens.inkOnDark.withValues(alpha: 0.84)
                          : tokens.inkOnDark.withValues(alpha: 0.28),
                    ),
                  ),
                ),
                Tooltip(
                  message: '收起计时器',
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      notifier.togglePanel();
                    },
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 19,
                      color: tokens.inkOnDark.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                for (final (i, sec) in workoutRestPresets.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: _DarkPresetPill(
                      label: '${sec}s',
                      selected: timer.presetSeconds == sec,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        notifier.selectPreset(sec, startNow: true);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact inline rest-timer strip inside `WorkoutSetEditorSheet`.
class WorkoutRestTimerInlineBar extends ConsumerWidget {
  const WorkoutRestTimerInlineBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final timer = ref.watch(workoutRestTimerProvider);
    final notifier = ref.read(workoutRestTimerProvider.notifier);

    if (timer.isActive) {
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        decoration: BoxDecoration(
          color: tokens.charcoal,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(
              timer.finished
                  ? Icons.notifications_active_outlined
                  : Icons.timer_outlined,
              size: 15,
              color: timer.finished
                  ? tokens.honeyOnCharcoal
                  : tokens.sageOnCharcoal,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  timer.finished
                      ? '休息结束'
                      : '休息 ${formatRestCountdown(timer.remainingSeconds)}',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: timer.finished
                        ? tokens.honeyOnCharcoal
                        : tokens.inkOnDark,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _DarkMiniAction(
              label: timer.running
                  ? '暂停'
                  : timer.finished
                  ? '再来'
                  : '继续',
              emphasize: true,
              onTap: () {
                HapticFeedback.selectionClick();
                if (timer.finished) {
                  notifier.start();
                } else {
                  notifier.togglePause();
                }
              },
            ),
            const SizedBox(width: 4),
            _DarkMiniAction(
              label: '+15s',
              onTap: () {
                HapticFeedback.selectionClick();
                notifier.addSeconds(15);
              },
            ),
            const SizedBox(width: 4),
            _DarkMiniAction(
              label: '重置',
              onTap: () {
                HapticFeedback.selectionClick();
                notifier.reset();
              },
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, size: 14, color: tokens.inkMuted),
          const SizedBox(width: 4),
          Text(
            '组间',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tokens.inkMuted,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, sec) in workoutRestPresets.indexed) ...[
                    if (i > 0) const SizedBox(width: 5),
                    _LightPresetPill(
                      label: '${sec}s',
                      selected: timer.presetSeconds == sec,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        notifier.selectPreset(sec, startNow: true);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              notifier.setAutoStartOnAddSet(!timer.autoStartOnAddSet);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
              decoration: BoxDecoration(
                color: timer.autoStartOnAddSet ? tokens.sageSoft : tokens.pill,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                timer.autoStartOnAddSet ? '加组自动' : '手动计时',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: timer.autoStartOnAddSet
                      ? tokens.sage
                      : tokens.inkMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DarkMiniAction extends StatelessWidget {
  const _DarkMiniAction({
    required this.label,
    required this.onTap,
    this.emphasize = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: emphasize
          ? tokens.inkOnDark
          : tokens.inkOnDark.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: emphasize ? tokens.charcoal : tokens.inkOnDark,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ),
      ),
    );
  }
}

class _DarkPresetPill extends StatelessWidget {
  const _DarkPresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: selected
          ? tokens.inkOnDark.withValues(alpha: 0.22)
          : tokens.inkOnDark.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? tokens.inkOnDark
                      : tokens.inkOnDark.withValues(alpha: 0.72),
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LightPresetPill extends StatelessWidget {
  const _LightPresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: selected ? tokens.charcoal : tokens.card,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4.5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: selected ? tokens.inkOnDark : tokens.inkPrimary,
              fontFeatures: AppTheme.tabularNums,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniTimerRingPainter extends CustomPainter {
  const _MiniTimerRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * progress.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniTimerRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}
