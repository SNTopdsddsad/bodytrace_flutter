import 'dart:io' show Platform;

import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_models.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_planner.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_provider.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_service.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/profile/profile_settings_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Step 09 · iOS 真机补剂双模式本地推送与清场实测', (tester) async {
    expect(!kIsWeb && Platform.isIOS, isTrue, reason: '本用例需在 iOS 真机运行');
    binding.reportData = <String, dynamic>{};

    // Use the REAL IosLocalNotificationGateway backed by UNUserNotificationCenter.
    final gateway = IosLocalNotificationGateway();
    expect(gateway.isSupported, isTrue);

    final bodyCtrl = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      autoBootstrap: false,
    )..enterDemoMode();

    final container = ProviderContainer(
      overrides: [
        bodyTraceControllerProvider.overrideWith((_) => bodyCtrl),
        localNotificationGatewayProvider.overrideWithValue(gateway),
        reminderAppPreferencesProvider.overrideWithValue(AppPreferences(null)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          debugShowCheckedModeBanner: false,
          home: const AppShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final reminderCtrl = container.read(
      supplementReminderControllerProvider.notifier,
    );
    await reminderCtrl.flushQueueForTest();

    // 1. Switch to Supplements tab and open reminder sheet.
    await tester.tap(find.text('补剂'));
    await tester.pumpAndSettle();
    expect(find.text('每日补剂'), findsOneWidget);

    final reminderPill = find.byKey(const ValueKey('supplements-reminder-pill'));
    expect(reminderPill, findsOneWidget);
    await tester.tap(reminderPill);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('supplement-reminder-evening-panel')),
      findsOneWidget,
    );

    // 2. Toggle master switch ON -> requests real iOS notification permission
    // if not yet authorized.
    await tester.tap(
      find.byKey(const ValueKey('supplement-reminder-master-switch')),
    );
    await tester.pumpAndSettle();
    await reminderCtrl.flushQueueForTest();
    await tester.pumpAndSettle();

    final afterEnable = container.read(supplementReminderControllerProvider);
    binding.reportData!['permissionStatus'] = afterEnable.permissionStatus.name;
    expect(
      afterEnable.permissionStatus,
      ReminderPermissionStatus.granted,
      reason: '请在 iPhone 上允许 BodyTrace 通知权限（或前往系统设置开启通知）后重试。',
    );
    expect(afterEnable.preferences.masterEnabled, isTrue);

    // 3. Verify real UNUserNotificationCenter pending IDs for evening digest mode.
    final eveningPending = await gateway.pendingIds();
    final eveningManaged = eveningPending
        .where(SupplementReminderIds.isManagedScheduleId)
        .toSet();
    binding.reportData!['eveningPendingCount'] = eveningManaged.length;
    expect(
      eveningManaged,
      isNotEmpty,
      reason: '晚间统一提醒开启后，iOS 待触发队列应包含晚间提醒 ID',
    );
    expect(eveningManaged.length, lessThanOrEqualTo(8));
    expect(
      eveningManaged.every((id) => id >= 9180 && id <= 9187),
      isTrue,
      reason: '晚间统一模式仅应注册 9180..9187 区间 ID，实际: $eveningManaged',
    );

    // 4. Open 24h Cupertino time picker sheet & confirm cleanly (no overflow).
    await tester.tap(
      find.byKey(const ValueKey('supplement-reminder-evening-time')),
    );
    await tester.pumpAndSettle();
    expect(find.text('确认时间'), findsOneWidget);
    await tester.tap(find.text('确认时间'));
    await tester.pumpAndSettle();

    // 5. Tap "1 分钟测试" and verify ID 9199 is registered in real iOS center.
    final testBtn = find.byKey(const ValueKey('supplement-reminder-test-btn'));
    await tester.ensureVisible(testBtn);
    await tester.tap(testBtn);
    await tester.pumpAndSettle();
    await reminderCtrl.flushQueueForTest();

    expect(find.textContaining('已安排 1 分钟后测试提醒'), findsOneWidget);
    final pendingAfterTest = await gateway.pendingIds();
    expect(
      pendingAfterTest.contains(SupplementReminderIds.testNotification),
      isTrue,
      reason: 'iOS 待触发队列应包含测试提醒 ID 9199，实际: $pendingAfterTest',
    );

    // 6. Switch to "按昼夜时段" and verify OS queue swaps from 918x to slot IDs.
    await tester.tap(find.text('按昼夜时段'));
    await tester.pumpAndSettle();
    await reminderCtrl.flushQueueForTest();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('supplement-reminder-byslot-panel')),
      findsOneWidget,
    );
    final bySlotPending = await gateway.pendingIds();
    final bySlotManaged = bySlotPending
        .where(SupplementReminderIds.isManagedScheduleId)
        .toSet();
    binding.reportData!['bySlotPendingCount'] = bySlotManaged.length;
    expect(bySlotManaged, isNotEmpty);
    expect(bySlotManaged.length, lessThan(64));
    expect(
      bySlotManaged.any((id) => id >= 9180 && id <= 9187),
      isFalse,
      reason: '切至按昼夜时段后应撤销旧的晚间汇总 ID，实际: $bySlotManaged',
    );
    expect(
      bySlotPending.contains(SupplementReminderIds.testNotification),
      isTrue,
      reason: '切换模式不应误删已安排的 1 分钟测试提醒',
    );

    // 7. Close sheet and verify ProfileSettingsScreen tile reflects active state.
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          debugShowCheckedModeBanner: false,
          home: const ProfileSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('补剂昼夜提醒'), findsOneWidget);
    expect(find.text('已开启'), findsOneWidget);

    // 8. Pause all supplements -> all managed IDs must be cleared from iOS center.
    for (final item in List<SupplementItem>.of(
      bodyCtrl.state.supplements!.supplements,
    )) {
      await bodyCtrl.setSupplementPaused(item, true);
    }
    await reminderCtrl.flushQueueForTest();
    final afterPauseManaged = (await gateway.pendingIds())
        .where(SupplementReminderIds.isManagedScheduleId)
        .toSet();
    expect(
      afterPauseManaged,
      isEmpty,
      reason: '暂停全部补剂后，所有常规提醒应从 iOS 队列清除，实际: $afterPauseManaged',
    );

    // 9. Sign out -> ALL pending notifications (including 9199 test) must be cleared.
    await bodyCtrl.signOut();
    await reminderCtrl.flushQueueForTest();
    final afterSignOut = await gateway.pendingIds();
    binding.reportData!['afterSignOutPendingCount'] = afterSignOut.length;
    expect(
      afterSignOut,
      isEmpty,
      reason: '退出账号后应彻底清空全部本地通知，实际残留: $afterSignOut',
    );
  });
}
