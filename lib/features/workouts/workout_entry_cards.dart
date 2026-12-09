import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/sticker_hero.dart';
import 'workout_widgets.dart';
import 'workouts_screen.dart';

LinearGradient _sageEntryCardGradient(BodyTraceTokens tokens) {
  final topLeft = tokens.ambientGradient(AmbientWash.sage).colors.first;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0.0, 0.45, 0.82],
    colors: [topLeft, Color.lerp(topLeft, tokens.card, 0.62)!, tokens.card],
  );
}

/// Dynamic weekly-summary strength workout entry card for `BodyScreen`.
class BodyWorkoutEntryCard extends ConsumerWidget {
  const BodyWorkoutEntryCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final scope = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (s.isAuthenticated, s.photoClearing, s.isOfflineCached, s.today),
      ),
    );
    final canLoad = scope.$1 && !scope.$2 && !scope.$3;
    final today = scope.$4;
    final dashAsync = canLoad
        ? ref.watch(workoutDashboardProvider((today, getWeekRange(today).start)))
        : null;

    var badgeLabel = '训练手账';
    var badgeTone = WorkoutTagTone.sage;
    var subtitle = '记录动作组数、容量走势与周复盘';

    if (dashAsync != null) {
      dashAsync.when(
        loading: () {
          subtitle = '同步本周训练摘要…';
        },
        error: (_, _) {
          subtitle = '记录动作组数、容量走势与周复盘';
        },
        data: (dash) {
          final current = dash.weekReview.current;
          if (current.prCount > 0) {
            badgeLabel = '✦ 新高 ×${current.prCount}';
            badgeTone = WorkoutTagTone.honey;
          } else if (dash.dayLogs.isNotEmpty) {
            badgeLabel = '今日已练';
            badgeTone = WorkoutTagTone.sage;
          }
          if (current.trainingDays > 0) {
            subtitle = current.totalVolumeKg > 0
                ? '本周已练 ${current.trainingDays} 天 · ${current.totalSets} 组 · 总容量 ${formatKg(current.totalVolumeKg)} kg'
                : '本周已练 ${current.trainingDays} 天 · ${current.exerciseCheckins} 项 · ${current.totalSets} 组';
          } else {
            subtitle = '本周待开练 · 点此记录动作组数与走势';
          }
        },
      );
    }

    return AiryCard(
      key: const ValueKey('body-workout-entry-card'),
      radius: BodyTraceTokens.miniCardRadius,
      gradient: _sageEntryCardGradient(tokens),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Row(
        children: [
          const StickerHero(
            assetPath: StickerAssets.workout,
            size: 46,
            showSparkles: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '力量训练',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    WorkoutMicroTag(
                      label: badgeLabel,
                      tone: badgeTone,
                      maxWidth: 112,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.inkSecondary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: tokens.inkMuted,
          ),
        ],
      ),
    );
  }
}

/// Lightweight strength workout summary strip below the dual mini cards on
/// `JournalScreen`, linking nutrition and strength training with minimal weight.
class JournalWorkoutStrip extends ConsumerWidget {
  const JournalWorkoutStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.isAuthenticated,
          s.photoClearing,
          s.isOfflineCached,
          s.selectedDate,
          s.today,
        ),
      ),
    );
    final isAuthenticated = scope.$1;
    final photoClearing = scope.$2;
    final isOfflineCached = scope.$3;
    final selectedDate = scope.$4;
    final today = scope.$5;
    if (!isAuthenticated ||
        photoClearing ||
        isOfflineCached ||
        BizDate.isFuture(selectedDate, referenceToday: today)) {
      return const SizedBox.shrink();
    }

    final dashAsync = ref.watch(
      workoutDashboardProvider((selectedDate, getWeekRange(selectedDate).start)),
    );
    final WorkoutDashboard? dash = dashAsync.asData?.value;
    if (dash == null) return const SizedBox.shrink();

    final hasDayLogs = dash.dayLogs.isNotEmpty;
    final weekSummary = dash.weekReview.current;
    if (!hasDayLogs && weekSummary.trainingDays == 0) {
      return const SizedBox.shrink();
    }

    final tokens = context.tokens;
    final isToday = selectedDate == today;
    final dayStats = summarizeWorkoutWeek(selectedDate, dash.dayLogs);
    final dayReps = dash.dayLogs.fold<int>(0, (n, e) => n + e.totalReps);
    final title = hasDayLogs
        ? (isToday
              ? '今日力量训练'
              : '${BizDate.displayMonthDay(selectedDate)}力量训练')
        : '力量训练';
    final detail = hasDayLogs
        ? (dayStats.totalVolumeKg > 0
              ? '${dayStats.exerciseCheckins} 动作 · ${dayStats.totalSets} 组 · ${formatKg(dayStats.totalVolumeKg)} kg'
              : '${dayStats.exerciseCheckins} 动作 · ${dayStats.totalSets} 组 · $dayReps 次')
        : '本周已练 ${weekSummary.trainingDays} 天 · ${weekSummary.totalSets} 组';

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AiryCard(
        key: const ValueKey('journal-workout-strip'),
        radius: BodyTraceTokens.miniCardRadius,
        gradient: hasDayLogs ? _sageEntryCardGradient(tokens) : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        onTap: () {
          HapticFeedback.selectionClick();
          openWorkouts(context);
        },
        child: Row(
          children: [
            StickerHero(
              assetPath: StickerAssets.workout,
              size: hasDayLogs ? 36 : 32,
              showSparkles: false,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      if (hasDayLogs && dayStats.prCount > 0) ...[
                        const SizedBox(width: 6),
                        const WorkoutMicroTag(
                          label: '✦ 新高',
                          tone: WorkoutTagTone.honey,
                          maxWidth: 88,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.inkSecondary,
                      fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: tokens.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}
