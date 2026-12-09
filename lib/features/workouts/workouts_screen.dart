import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/workout_helper.dart';
import '../../core/models/workout_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/segmented_pill.dart';
import 'widgets/workout_day_section.dart';
import 'widgets/workout_week_and_library_sections.dart';
import 'workout_exercise_detail_screen.dart';
import 'workout_exercise_editor_sheet.dart';
import 'workout_rest_timer.dart';
import 'workout_widgets.dart';

export 'widgets/workout_day_section.dart' show WorkoutDaySection;
export 'widgets/workout_shared_cells.dart'
    show
        WorkoutDateCell,
        WorkoutLogEntryListTile,
        WorkoutPendingExerciseRow,
        WorkoutTemplateChips;
export 'widgets/workout_week_and_library_sections.dart'
    show
        WorkoutLibraryExerciseRow,
        WorkoutLibrarySection,
        WorkoutWeekSection;

/// 打开力量训练主页面并挂载会话路由守卫。
Future<void> openWorkouts(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => const WorkoutRouteGuard(child: WorkoutsScreen()),
  ),
);

/// 力量训练主页面顶部分段视图枚举。
enum WorkoutScreenTab { day, week, exercises }

/// 力量训练主页面容器。
///
/// 负责「今日打卡 / 周复盘 / 动作库」三视图编排、业务日期与所属周同步、动作顺序乐观重排、
/// 下拉刷新以及组间休息倒计时浮栏挂载，具体业务分区渲染拆分至 `widgets/`。
class WorkoutsScreen extends ConsumerStatefulWidget {
  const WorkoutsScreen({super.key});

  @override
  ConsumerState<WorkoutsScreen> createState() => _WorkoutsScreenState();
}

class _WorkoutsScreenState extends ConsumerState<WorkoutsScreen> {
  WorkoutScreenTab _view = WorkoutScreenTab.day;
  WorkoutSplitFilter _splitFilter = WorkoutSplitFilter.all;
  late String _date;
  late String _week;
  bool _sortMode = false;
  List<WorkoutExercise>? _optimisticOrder;

  BodyTraceController get _ctrl =>
      ref.read(bodyTraceControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _date = ref.read(bodyTraceControllerProvider).selectedDate;
    _week = getWeekRange(_date).start;
  }

  /// 切换到指定业务日期并回到「今日打卡」视图。
  void _openDay(String nextDate) {
    HapticFeedback.selectionClick();
    setState(() {
      _date = nextDate;
      _week = getWeekRange(nextDate).start;
      _view = WorkoutScreenTab.day;
    });
  }

  /// 进入单个动作的进步曲线与历史训练详情页。
  void _openDetail(String exerciseId) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => WorkoutRouteGuard(
        child: WorkoutExerciseDetailScreen(id: exerciseId),
      ),
    ),
  );

  /// 统一捕获训练操作异常并以柔和错误条反馈。
  Future<void> _runAction(Future<void> Function() run) async {
    try {
      await run();
    } catch (e) {
      if (mounted) {
        showWorkoutFeedback(context, workoutError(e), isError: true);
      }
    }
  }

  /// 执行常练动作乐观重排：等待新列表刷新完成后再清除乐观副本，防止页面闪白。
  Future<void> _moveExercise(
    List<WorkoutExercise> items,
    int index,
    int offset,
  ) async {
    HapticFeedback.selectionClick();
    final next = [...items];
    next.insert(index + offset, next.removeAt(index));
    setState(() => _optimisticOrder = next);
    try {
      await _ctrl.reorderWorkoutExercises(next.map((e) => e.id).toList());
      await ref.read(workoutExercisesProvider.future);
    } catch (e) {
      if (mounted) {
        showWorkoutFeedback(context, workoutError(e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _optimisticOrder = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 精细化 select 监听训练写入忙碌态、今日日期与本地训练草稿修订号，确保放弃待核对草稿后立即刷新
    final (busy, today, _) = ref.watch(
      bodyTraceControllerProvider.select(
        (s) => (
          s.workoutWriteBusy || s.photoClearing,
          s.today,
          s.workoutDraftRevision,
        ),
      ),
    );
    final timerVisible = ref.watch(
      workoutRestTimerProvider.select((s) => s.panelVisible),
    );
    final provider = workoutDashboardProvider((_date, _week));
    final manage = _view == WorkoutScreenTab.exercises;

    Widget buildRetryCard(Object error, VoidCallback reload) => AiryCard(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: TextButton(
          onPressed: reload,
          child: Text('${workoutError(error)} 点击重试'),
        ),
      ),
    );

    return AmbientScaffold(
      wash: AmbientWash.sage,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BodyTraceTokens.pagePaddingH,
              8,
              BodyTraceTokens.pagePaddingH,
              8,
            ),
            child: Column(
              children: [
                // 固定最小行高单行顶栏：切换分段时不产生布局抖动，同时兼容大字号缩放
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      const WorkoutBackButton(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '力量训练',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const WorkoutRestTimerTopChip(),
                      const SizedBox(width: 6),
                      if (manage)
                        WorkoutTopActionPill(
                          label: '+ 新建动作',
                          filled: true,
                          onTap: busy
                              ? null
                              : () => showWorkoutExerciseEditor(context),
                        )
                      else if (_view == WorkoutScreenTab.day && _date != today)
                        WorkoutTopActionPill(
                          label: '回今天',
                          filled: false,
                          onTap: () => _openDay(today),
                        )
                      else if (_view == WorkoutScreenTab.day)
                        WorkoutTopActionPill(
                          label: '+ 动作',
                          filled: false,
                          onTap: busy
                              ? null
                              : () => showWorkoutExerciseEditor(context),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: SegmentedPill<WorkoutScreenTab>(
                    selected: _view,
                    items: const [
                      (WorkoutScreenTab.day, '今日打卡'),
                      (WorkoutScreenTab.week, '周复盘'),
                      (WorkoutScreenTab.exercises, '动作库'),
                    ],
                    onChanged: (nextView) => setState(() {
                      _view = nextView;
                      if (nextView != WorkoutScreenTab.exercises) {
                        _sortMode = false;
                      }
                    }),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                RefreshIndicator(
                  color: tokens.charcoal,
                  onRefresh: () => _runAction(() async {
                    if (manage) {
                      ref.invalidate(workoutExercisesProvider);
                      await ref.read(workoutExercisesProvider.future);
                    } else {
                      ref.invalidate(provider);
                      await ref.read(provider.future);
                    }
                  }),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      BodyTraceTokens.pagePaddingH,
                      6,
                      BodyTraceTokens.pagePaddingH,
                      timerVisible ? 124 : 40,
                    ),
                    children: [
                      if (manage)
                        ref
                            .watch(workoutExercisesProvider)
                            .when(
                              skipLoadingOnReload: _optimisticOrder != null,
                              skipLoadingOnRefresh: false,
                              loading: () => const Padding(
                                padding: EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                              error: (e, _) => buildRetryCard(
                                e,
                                () => ref.invalidate(workoutExercisesProvider),
                              ),
                              data: (exercises) => WorkoutLibrarySection(
                                allExercises: exercises,
                                optimisticOrder: _optimisticOrder,
                                sortMode: _sortMode,
                                busy: busy,
                                onToggleSortMode: () =>
                                    setState(() => _sortMode = !_sortMode),
                                onExitSortMode: () {
                                  if (mounted && _sortMode) {
                                    setState(() => _sortMode = false);
                                  }
                                },
                                onOpenDetail: _openDetail,
                                onSetArchived: (id, archived) => _runAction(
                                  () => _ctrl.setWorkoutArchived(id, archived),
                                ),
                                onMoveExercise: _moveExercise,
                              ),
                            )
                      else
                        ref
                            .watch(provider)
                            .when(
                              skipLoadingOnRefresh: false,
                              skipLoadingOnReload: false,
                              loading: () => const Padding(
                                padding: EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                              error: (e, _) => buildRetryCard(
                                e,
                                () => ref.invalidate(provider),
                              ),
                              data: (dash) => _view == WorkoutScreenTab.day
                                  ? WorkoutDaySection(
                                      date: _date,
                                      dashboard: dash,
                                      busy: busy,
                                      splitFilter: _splitFilter,
                                      onSelectDate: _openDay,
                                      onSplitFilterChanged: (next) =>
                                          setState(() => _splitFilter = next),
                                      onOpenExercisesTab: () => setState(
                                        () => _view = WorkoutScreenTab.exercises,
                                      ),
                                      onOpenDetail: _openDetail,
                                    )
                                  : WorkoutWeekSection(
                                      selectedDate: _date,
                                      dashboard: dash,
                                      busy: busy,
                                      controller: _ctrl,
                                      onShiftWeek: (nextWeek) =>
                                          setState(() => _week = nextWeek),
                                      onSelectDate: _openDay,
                                      onOpenDetail: _openDetail,
                                    ),
                            ),
                    ],
                  ),
                ),
                const WorkoutTopFadeOverlay(),
                if (timerVisible)
                  const Positioned(
                    left: BodyTraceTokens.pagePaddingH,
                    right: BodyTraceTokens.pagePaddingH,
                    bottom: 12,
                    child: WorkoutRestTimerFloatingBar(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
