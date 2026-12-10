import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/buddy/buddy_provider.dart';
import '../../core/health/health_sync_provider.dart';
import '../../core/media/meal_gallery.dart';
import '../../core/models/measurement_models.dart';
import '../../core/notifications/supplement_reminder_models.dart';
import '../../core/notifications/supplement_reminder_provider.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/floating_dock.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets_bridge/widget_sync_provider.dart';
import '../body/body_screen.dart';
import '../buddy/buddy_space_screen.dart';
import '../capture/quick_capture_screen.dart';
import '../journal/journal_screen.dart';
import '../profile/profile_screen.dart';
import '../supplements/supplements_screen.dart';

/// 应用 4-Tab 根容器：承载顶部动态粉彩氛围晕染、离线缓存提示、半透明悬浮 `FloatingDock` 与小组件深链路由。
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  AppTab _currentTab = AppTab.journal;
  MeasurementKind _activeBodyKind = MeasurementKind.weight;
  RecoveredMealGallery? _recovered;
  bool _openingGallery = false;
  bool _openingDeepLinkCapture = false;
  bool _openingDeepLinkBuddy = false;
  int _buddyRouteToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _recoverGallery();
      _consumeReminderTapIfAny();
      _consumeWidgetDeepLinkIfAny();
      _consumeAccountRestoredNoticeIfAny();
    });
  }

  /// 消费桌面与锁屏小组件触发的 `bodytrace://` 深链跳转请求。
  void _consumeWidgetDeepLinkIfAny() {
    if (!mounted) return;
    final target = ref
        .read(widgetSyncControllerProvider.notifier)
        .consumePendingDeepLink();
    if (target == null || !mounted) return;

    if (target == WidgetDeepLinkTarget.capture) {
      // 防重入保护：连续点击桌面「+ 拍记」小组件时禁止重复叠加拍记弹窗。
      if (_openingDeepLinkCapture) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.popUntil((route) => route.isFirst);
      }
      unawaited(_openQuickCapture());
      return;
    }

    if (target == WidgetDeepLinkTarget.buddy) {
      final inviteCode = ref
          .read(widgetSyncControllerProvider.notifier)
          .consumePendingBuddyInviteCode();
      if (_openingDeepLinkBuddy && inviteCode == null) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.popUntil((route) => route.isFirst);
      }
      _openingDeepLinkBuddy = true;
      final routeToken = ++_buddyRouteToken;
      unawaited(
        navigator
            .push(
              MaterialPageRoute<void>(
                builder: (_) => BuddySpaceScreen(initialInviteCode: inviteCode),
              ),
            )
            .whenComplete(() {
              if (_buddyRouteToken == routeToken) {
                _openingDeepLinkBuddy = false;
              }
            }),
      );
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
    final nextTab = switch (target) {
      WidgetDeepLinkTarget.journal => AppTab.journal,
      WidgetDeepLinkTarget.supplements => AppTab.supplements,
      WidgetDeepLinkTarget.body => AppTab.body,
      WidgetDeepLinkTarget.capture || WidgetDeepLinkTarget.buddy => _currentTab,
    };
    if (_currentTab != nextTab) {
      setState(() => _currentTab = nextTab);
    }
  }

  void _consumeAccountRestoredNoticeIfAny() {
    if (!mounted) return;
    final notice = ref
        .read(bodyTraceControllerProvider.notifier)
        .consumeAccountRestoredNotice();
    if (notice == null || !mounted) return;
    showBodyTraceToast(context, notice);
  }

  void _consumeReminderTapIfAny() {
    final event = ref
        .read(supplementReminderControllerProvider.notifier)
        .consumePendingTap();
    if (event == null || !mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
    if (_currentTab != AppTab.supplements) {
      setState(() => _currentTab = AppTab.supplements);
    }
    final bodyState = ref.read(bodyTraceControllerProvider);
    if (bodyState.selectedDate != bodyState.today) {
      unawaited(
        ref
            .read(bodyTraceControllerProvider.notifier)
            .selectDate(bodyState.today),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        ref.read(bodyTraceControllerProvider.notifier).syncTodayIfChanged(
          followToday: () => mounted && ModalRoute.of(context)?.isCurrent == true,
        ),
      );
      unawaited(
        ref
            .read(supplementReminderControllerProvider.notifier)
            .refreshOnResume(ref.read(bodyTraceControllerProvider)),
      );
      // 切回前台时静默增量同步 Apple 健康最新步数与运动消耗（内置防抖且未关联时为空操作）。
      unawaited(ref.read(healthSyncControllerProvider.notifier).refreshOnResume());
      // 切回前台时节流静默刷新饭搭子看板与首页顶栏徽章（兜底未配置 .p8 或桌面直接操作后的回读）。
      unawaited(ref.read(buddyControllerProvider.notifier).refreshOnResume());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      final ctrl = ref.read(bodyTraceControllerProvider.notifier);
      unawaited(ctrl.flushPendingMealDeletion());
      unawaited(ctrl.flushPendingMeasurementDeletion());
    }
  }

  Future<void> _recoverGallery() async {
    final state = ref.read(bodyTraceControllerProvider);
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    final owner = controller.photoOwner;
    if (owner == null) return;
    try {
      final gallery = await ref
          .read(mealGalleryProvider)
          .recover(owner, state.today);
      if (gallery == null) return;
      if (!mounted ||
          ref.read(bodyTraceControllerProvider).photoGeneration !=
              state.photoGeneration) {
        await releasePhotoSources(gallery.takeFiles());
        return;
      }
      setState(() => _recovered = gallery);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法恢复上次选图，请重新选择。')));
      }
    }
  }

  void _discardRecovery() {
    final gallery = _recovered;
    if (gallery == null) return;
    setState(() => _recovered = null);
    unawaited(releasePhotoSources(gallery.takeFiles()));
  }

  Future<void> _openRecovered(RecoveredMealGallery gallery) async {
    if (_openingGallery) return;
    setState(() => _openingGallery = true);
    try {
      final controller = ref.read(bodyTraceControllerProvider.notifier);
      if (ref.read(bodyTraceControllerProvider).summary?.date != gallery.date) {
        await controller.selectDate(gallery.date);
      }
      if (!mounted || !identical(_recovered, gallery)) return;
      final state = ref.read(bodyTraceControllerProvider);
      final capacity = state.remainingPhotoCapacity(
        gallery.date,
        gallery.mealType,
      );
      final unavailable =
          state.selectedDate != gallery.date ||
          state.summary?.date != gallery.date;
      final pending = state.pendingPhotosFor(gallery.date, gallery.mealType);
      if (unavailable || capacity == 0 || pending.isNotEmpty) {
        final message = unavailable
            ? '餐次尚未加载，可稍后继续。'
            : pending.isNotEmpty
            ? '请先处理该餐次的待核对照片。'
            : '该餐次已满，可先删除餐照再继续。';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      setState(() {
        _recovered = null;
        _currentTab = AppTab.journal;
      });
      try {
        await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => QuickCaptureScreen(
              initialMealType: gallery.mealType,
              recoveredGallery: gallery,
            ),
          ),
        );
      } finally {
        await releasePhotoSources(gallery.takeFiles());
      }
    } finally {
      if (mounted) setState(() => _openingGallery = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final gallery = _recovered;
    if (gallery != null) unawaited(releasePhotoSources(gallery.takeFiles()));
    super.dispose();
  }

  AmbientWash get _activeWash => switch (_currentTab) {
    AppTab.journal => AmbientWash.green,
    AppTab.supplements => AmbientWash.yellow,
    AppTab.body => _activeBodyKind.wash,
    AppTab.profile => AmbientWash.lavender,
  };

  /// 打开极速拍记 / AI 补记全屏弹窗（带防重入锁，避免小组件深链与底部按钮重复叠加模态路由）。
  Future<void> _openQuickCapture() async {
    if (_openingDeepLinkCapture) return;
    _openingDeepLinkCapture = true;
    try {
      final logged = await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          fullscreenDialog: true,
          builder: (_) => const QuickCaptureScreen(),
        ),
      );
      if (logged == true && mounted) setState(() => _currentTab = AppTab.journal);
    } finally {
      _openingDeepLinkCapture = false;
    }
  }

  void _showOfflineFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final tokens = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final dockOffset = (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(20, 0, 20, dockOffset),
          backgroundColor: isError ? tokens.coral : tokens.charcoal,
          shape: const StadiumBorder(),
          duration: const Duration(seconds: 3),
          content: Text(
            message,
            style: TextStyle(fontSize: 13, color: tokens.inkOnDark),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      bodyTraceControllerProvider.select((s) => s.photoGeneration),
      (_, _) => _discardRecovery(),
    );
    ref.listen<OfflineNotice?>(
      bodyTraceControllerProvider.select((s) => s.offlineNotice),
      (prev, next) {
        if (next != null && next.id != prev?.id) {
          _showOfflineFeedback(next.message, isError: next.isError);
        }
      },
    );
    ref.listen<String?>(
      bodyTraceControllerProvider.select((s) => s.accountRestoredNotice),
      (prev, next) {
        if (next != null && next.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _consumeAccountRestoredNoticeIfAny();
          });
        }
      },
    );
    ref.listen<SupplementReminderTapEvent?>(
      supplementReminderControllerProvider.select((s) => s.pendingTap),
      (prev, next) {
        if (next != null && next.id != prev?.id) {
          _consumeReminderTapIfAny();
        }
      },
    );
    ref.listen<WidgetDeepLinkTarget?>(
      widgetSyncControllerProvider.select((s) => s.pendingDeepLink),
      (prev, next) {
        if (next != null) {
          _consumeWidgetDeepLinkIfAny();
        }
      },
    );
    final offlineStatus = ref.watch(
      bodyTraceControllerProvider.select((s) => (s.isOfflineCached, s.busy)),
    );
    final isOfflineCached = offlineStatus.$1;
    final isBusy = offlineStatus.$2;
    final gallery = _recovered;
    return AmbientScaffold(
      wash: _activeWash,
      safeBottom: false,
      bottomOverlay: FloatingDock(
        currentTab: _currentTab,
        onTabSelected: (tab) => setState(() => _currentTab = tab),
        onCapturePressed: _openQuickCapture,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: isOfflineCached
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                        child: _OfflineCacheBanner(
                          reconnecting: isBusy,
                          onRetry: () {
                            HapticFeedback.lightImpact();
                            unawaited(
                              ref
                                  .read(bodyTraceControllerProvider.notifier)
                                  .reconnectSession(),
                            );
                          },
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (gallery != null)
                AiryCard(
                  child: Column(
                    children: [
                      Text(
                        '已找回 ${gallery.count} 张选图 · ${gallery.date} ${gallery.mealType.label}',
                      ),
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: _openingGallery
                                ? null
                                : _discardRecovery,
                            child: const Text('放弃选图'),
                          ),
                          TextButton(
                            onPressed: _openingGallery
                                ? null
                                : () => _openRecovered(gallery),
                            child: const Text('继续预览'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: IndexedStack(
                  index: _currentTab.index,
                  children: [
                    JournalScreen(
                      onOpenCapture: _openQuickCapture,
                    ),
                    const SupplementsScreen(),
                    BodyScreen(
                      selectedKind: _activeBodyKind,
                      onKindChanged: (kind) =>
                          setState(() => _activeBodyKind = kind),
                    ),
                    ProfileScreen(
                      onOpenBody: () =>
                          setState(() => _currentTab = AppTab.body),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfflineCacheBanner extends StatelessWidget {
  const _OfflineCacheBanner({
    required this.reconnecting,
    required this.onRetry,
  });

  final bool reconnecting;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      key: const Key('offline-cache-banner'),
      decoration: BoxDecoration(
        color: tokens.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(999),
        boxShadow: tokens.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: tokens.honey,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '当前离线，展示上次同步内容',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: reconnecting
                  ? tokens.pill
                  : tokens.charcoal,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                onTap: reconnecting ? null : onRetry,
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Text(
                    reconnecting ? '重连中...' : '重试连接',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: reconnecting
                          ? tokens.inkMuted
                          : tokens.inkOnDark,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
