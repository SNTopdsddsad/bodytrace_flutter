/// 1 对 1 饭搭子 Riverpod Provider 装配与窄粒度徽章切片出口。
///
/// 架构与生命周期约束：
/// - 独立域状态，严禁向 `BodyTraceState` 堆砌字段，确保 4-Tab 零无关重建；
/// - 监听 `sessionLifecycleProvider`：在登出、401、清空记录、账号注销及跨账号切换时，
///   立即清空本地状态、吊销推送/受限小组件令牌并物理擦除 App Group 搭子快照与缩略图缓存；
/// - 窄粒度监听本人今日饮食变更，实时同步桌面「方案 A · 手账双栏明信片」右侧栏。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/meal_models.dart';
import '../models/profile_models.dart';
import '../state/app_state.dart';
import 'buddy_controller.dart';
import 'buddy_native_bridge.dart';
import 'buddy_repository.dart';
import 'buddy_state.dart';

export 'buddy_controller.dart';
export 'buddy_models.dart';
export 'buddy_native_bridge.dart';
export 'buddy_repository.dart';
export 'buddy_state.dart';

/// 饭搭子仓储 Provider（复用全局已鉴权的 [BodyTraceApiClient]）。
final buddyRepositoryProvider = Provider<BuddyRepository>((ref) {
  final api = ref.read(bodyTraceControllerProvider.notifier).apiClient;
  return BuddyRepository(api);
});

/// 饭搭子时钟 Provider（便于单测确定性校验）。
final buddyClockProvider = Provider<DateTime Function()>(
  (ref) => () => DateTime.now().toUtc(),
);

/// 饭搭子控制器 Provider。
final buddyControllerProvider =
    StateNotifierProvider<BuddyController, BuddyState>((ref) {
      final repo = ref.watch(buddyRepositoryProvider);
      final nativeBridge = ref.watch(buddyNativeBridgeProvider);
      final secureStore = ref.watch(secureStoreProvider);
      final nowUtc = ref.watch(buddyClockProvider);

      final controller = BuddyController(
        repo: repo,
        nativeBridge: nativeBridge,
        secureStore: secureStore,
        nowUtc: nowUtc,
        readJournalTuple: () {
          final s = ref.read(bodyTraceControllerProvider);
          return (s.today, s.summary, s.goals, s.photoGeneration);
        },
      );

      // 1. 监听会话与清库生命周期边界。
      ref.listen<SessionLifecycleSnapshot>(sessionLifecycleProvider, (
        previous,
        next,
      ) {
        controller.onLifecycleChanged(next);
      });

      // 2. 窄粒度监听本人今日饮食汇总与餐照变更，刷新搭子小组件右栏。
      ref.listen<(String, DailySummary?, DailyGoals, int)>(
        bodyTraceControllerProvider.select(
          (s) => (s.today, s.summary, s.goals, s.photoGeneration),
        ),
        (previous, next) {
          controller.onMyJournalChanged(next);
        },
      );

      controller.bootstrap(ref.read(sessionLifecycleProvider));
      return controller;
    });

/// 供 `JournalScreen` 顶栏轻胶囊独占订阅的极窄切片 Provider。
final buddyHeaderBadgeProvider = Provider<BuddyHeaderBadgeSlice>((ref) {
  return ref.watch(
    buddyControllerProvider.select((s) {
      final d = s.dashboard;
      return BuddyHeaderBadgeSlice(
        isBound: d?.isBound == true,
        buddyName: d?.buddy?.displayName,
        buddyMealsCount: d?.buddy?.mealsCount ?? 0,
        unreadNudgeCount: d?.unreadNudgeCount ?? 0,
        needsRemindBuddy: d?.needsRemindBuddy == true,
      );
    }),
  );
});
