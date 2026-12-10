import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/features/auth/login_screen.dart';
import 'package:bodytrace_flutter/features/onboarding/onboarding_screen.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('enters demo mode and navigates all sticker-journal flows', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith(
            (_) => BodyTraceController(
              secureStore: MemoryKeyValueStore(),
              stickerCache: StickerCacheStore.memory(),
              snapshotCache: LocalSnapshotCache.memory(),
            ),
          ),
        ],
        child: const BodyTraceApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 0. Fresh install shows the interactive 4-page onboarding first.
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('把每一天贴进生活口袋'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-skip-button')));
    await tester.pumpAndSettle();

    // 1. Login screen renders cleanly with demo preview entry.
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('BodyTrace'), findsOneWidget);
    expect(find.text('先用贴纸演示数据逛逛'), findsOneWidget);

    await tester.tap(find.text('先用贴纸演示数据逛逛'));
    await tester.pumpAndSettle();

    // 2. Journal screen renders today's pocket and food stickers.
    expect(find.text('今日食光'), findsNothing);
    expect(find.byKey(const ValueKey('journal-date-picker-trigger')), findsOneWidget);
    expect(find.text('饮食'), findsOneWidget);
    expect(find.text('鲜肉生煎包'), findsOneWidget);
    expect(find.text('最新体重'), findsNothing);

    // 3. Open meal sticker detail (Screen 04) and return.
    await tester.tap(find.text('鲜肉生煎包'));
    await tester.pumpAndSettle();
    expect(find.text('tips'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // 4. Switch across FloatingDock tabs: 补剂 -> 身体 -> 我的.
    await tester.tap(find.text('补剂'));
    await tester.pumpAndSettle();
    expect(find.text('每日补剂'), findsWidgets);

    await tester.tap(find.text('身体'));
    await tester.pumpAndSettle();
    expect(find.text('身体变化'), findsOneWidget);

    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.text('每日热量目标'), findsOneWidget);

    // A save confirmation stays above the dock while the next capture opens.
    ScaffoldMessenger.of(
      tester.element(find.text('每日热量目标')),
    ).showSnackBar(const SnackBar(content: Text('餐食已保存')));
    await tester.pumpAndSettle();
    final capture = find.byIcon(Icons.add_rounded).last;
    expect(find.text('餐食已保存'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThan(tester.getTopLeft(capture).dy),
    );
    expect(capture.hitTestable(), findsOneWidget);
    await tester.tap(capture);
    await tester.pumpAndSettle();
    expect(find.text('相机'), findsOneWidget);
    expect(find.text('输入'), findsOneWidget);
    await tester.tap(find.text('输入'));
    await tester.pumpAndSettle();
    expect(find.text('发送估算'), findsOneWidget);
    expect(find.text('手动记一笔'), findsOneWidget);
    expect(find.text('复用历史'), findsOneWidget);
    await tester.tap(find.byTooltip('午餐'));
    await tester.pumpAndSettle();
    expect(find.text('记一顿午餐'), findsOneWidget);
    await tester.tap(find.textContaining('全部 ('));
    await tester.pumpAndSettle();
    expect(find.text('管理'), findsOneWidget);

    final scope = ProviderScope.containerOf(
      tester.element(find.byType(BodyTraceApp)),
      listen: false,
    );
    await scope.read(bodyTraceControllerProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.text('先用贴纸演示数据逛逛'), findsOneWidget);
    expect(find.text('相机'), findsNothing);
  });
}
