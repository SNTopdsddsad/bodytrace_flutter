import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_models.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_planner.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_provider.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_service.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/profile/profile_settings_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/supplements/supplements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeNotificationGateway implements LocalNotificationGateway {
  _FakeNotificationGateway({
    this.supported = true,
    this.grantOnRequest = true,
    this.initialPermission = ReminderPermissionStatus.unknown,
    this.launchPayload,
  }) : currentPermission = initialPermission;

  final bool supported;
  bool grantOnRequest;
  final ReminderPermissionStatus initialPermission;
  ReminderPermissionStatus currentPermission;
  String? launchPayload;

  int initializeCalls = 0;
  int requestPermissionCalls = 0;
  int openSettingsCalls = 0;
  int cancelAllCalls = 0;
  final List<int> cancelledIds = <int>[];
  final Map<int, ScheduledSupplementNotification> scheduled =
      <int, ScheduledSupplementNotification>{};

  void Function(String? payload)? _onTap;

  @override
  bool get isSupported => supported;

  @override
  Future<void> initialize({
    required void Function(String? payload) onNotificationTap,
  }) async {
    initializeCalls++;
    _onTap = onNotificationTap;
  }

  void simulateTap(String payload) {
    _onTap?.call(payload);
  }

  @override
  Future<String?> getLaunchPayload() async => launchPayload;

  @override
  Future<ReminderPermissionStatus> checkPermission({
    required bool previouslyPrompted,
  }) async {
    if (!supported) return ReminderPermissionStatus.unsupported;
    if (currentPermission == ReminderPermissionStatus.granted) {
      return ReminderPermissionStatus.granted;
    }
    if (currentPermission == ReminderPermissionStatus.denied ||
        previouslyPrompted) {
      return ReminderPermissionStatus.denied;
    }
    return ReminderPermissionStatus.unknown;
  }

  @override
  Future<bool> requestPermission() async {
    requestPermissionCalls++;
    if (!supported) return false;
    if (grantOnRequest) {
      currentPermission = ReminderPermissionStatus.granted;
      return true;
    }
    currentPermission = ReminderPermissionStatus.denied;
    return false;
  }

  @override
  Future<bool> openSystemSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<Set<int>> pendingIds() async => Set<int>.of(scheduled.keys);

  @override
  Future<void> schedule(ScheduledSupplementNotification notification) async {
    scheduled[notification.id] = notification;
  }

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
    scheduled.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }
}

class _StubLiveApi extends BodyTraceApiClient {
  _StubLiveApi({required this.userId, required this.supplements})
    : super(baseUrl: 'https://api.example.test');

  String userId;
  List<Map<String, dynamic>> supplements;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': userId, 'name': '测试用户'},
      };
    }
    if (path == '/api/v1/goals') return {'goals': <String, dynamic>{}};
    if (path == '/api/v1/profile') return {'profile': <String, dynamic>{}};
    if (path == '/api/v1/supplements') {
      final date = queryParameters?['date'] ?? BizDate.today();
      return {
        'date': date,
        'today': BizDate.today(),
        'supplements': supplements,
        'intakes': <dynamic>[],
        'windowIntakes': <dynamic>[],
        'recentDays': <dynamic>[],
      };
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    return <String, dynamic>{};
  }
}

void main() {
  // 2026-12-08 is Tuesday (weekdayMonday0 == 1).
  const tuesdayYmd = '2026-12-08';
  // 2026-12-08 10:00 Asia/Shanghai == 2026-12-08 02:00 UTC.
  final tuesday1000Utc = DateTime.utc(2026, 12, 8, 2, 0);
  // 2026-12-08 21:30 Asia/Shanghai == 2026-12-08 13:30 UTC.
  final tuesday2130Utc = DateTime.utc(2026, 12, 8, 13, 30);

  const fishOilDailyLunch = SupplementItem(
    id: 'fish-oil',
    name: '深海鱼油',
    defaultQuantity: 2,
    unit: '粒',
    mode: SupplementMode.scheduled,
    status: 'active',
    schedule: [SupplementScheduleItem(slot: SupplementSlot.lunch, quantity: 2)],
  );

  const magMonTueBedtime = SupplementItem(
    id: 'magnesium',
    name: '甘氨酸镁',
    defaultQuantity: 2,
    unit: '粒',
    mode: SupplementMode.scheduled,
    status: 'active',
    schedule: [
      SupplementScheduleItem(slot: SupplementSlot.bedtime, quantity: 2),
    ],
    weekdays: [0, 1], // Mon & Tue
  );

  const pausedVitamin = SupplementItem(
    id: 'paused-vd',
    name: '维生素 D3',
    defaultQuantity: 1,
    unit: '粒',
    mode: SupplementMode.scheduled,
    status: 'paused',
    schedule: [
      SupplementScheduleItem(slot: SupplementSlot.breakfast, quantity: 1),
    ],
  );

  const asNeededVc = SupplementItem(
    id: 'as-needed-vc',
    name: '维生素 C',
    defaultQuantity: 1,
    unit: '片',
    mode: SupplementMode.asNeeded,
    status: 'active',
    schedule: [],
  );

  const workoutCreatine = SupplementItem(
    id: 'creatine',
    name: '一水肌酸',
    defaultQuantity: 1,
    unit: '勺',
    mode: SupplementMode.scheduled,
    status: 'active',
    schedule: [
      SupplementScheduleItem(slot: SupplementSlot.workout, quantity: 1),
    ],
  );

  group('SupplementReminderPreferences & Planner', () {
    test('defaults to master off, evening digest 21:00, and gentle slot times', () {
      final prefs = SupplementReminderPreferences.defaults();
      expect(prefs.masterEnabled, isFalse);
      expect(prefs.mode, SupplementReminderMode.eveningDigest);
      expect(prefs.eveningTime, const ReminderTimeOfDay(hour: 21, minute: 0));
      expect(prefs.bySlotInitialized, isFalse);
      expect(prefs.enabledSlotCount, 0);
      expect(
        prefs.configFor(SupplementSlot.morningEmpty).time.formatted,
        '07:30',
      );
      expect(prefs.configFor(SupplementSlot.breakfast).time.formatted, '08:30');
      expect(prefs.configFor(SupplementSlot.lunch).time.formatted, '12:30');
      expect(prefs.configFor(SupplementSlot.dinner).time.formatted, '18:30');
      expect(prefs.configFor(SupplementSlot.workout).time.formatted, '17:30');
      expect(prefs.configFor(SupplementSlot.bedtime).time.formatted, '22:30');
      expect(prefs.configFor(SupplementSlot.anytime).time.formatted, '15:00');

      final roundTripped = SupplementReminderPreferences.fromJsonString(
        prefs.copyWith(masterEnabled: true).toJsonString(),
      );
      expect(roundTripped.masterEnabled, isTrue);
      expect(roundTripped.mode, SupplementReminderMode.eveningDigest);
      expect(
        SupplementReminderPreferences.fromJsonString('{broken json'),
        SupplementReminderPreferences.defaults(),
      );
    });

    test('seedBySlotIfNeeded enables only active routine slots and skips workout/paused/asNeeded', () {
      final prefs = SupplementReminderPreferences.defaults();
      final seeded = prefs.seedBySlotIfNeeded([
        fishOilDailyLunch,
        magMonTueBedtime,
        pausedVitamin,
        asNeededVc,
        workoutCreatine,
      ]);
      expect(seeded.bySlotInitialized, isTrue);
      expect(seeded.configFor(SupplementSlot.lunch).enabled, isTrue);
      expect(seeded.configFor(SupplementSlot.bedtime).enabled, isTrue);
      expect(seeded.configFor(SupplementSlot.breakfast).enabled, isFalse);
      expect(seeded.configFor(SupplementSlot.workout).enabled, isFalse);
      expect(seeded.configFor(SupplementSlot.morningEmpty).enabled, isFalse);
      expect(seeded.configFor(SupplementSlot.dinner).enabled, isFalse);
      expect(seeded.configFor(SupplementSlot.anytime).enabled, isFalse);
    });

    test('evening digest schedules max 1 per planned day and stays silent tonight when all done', () {
      final prefs = SupplementReminderPreferences.defaults().copyWith(
        masterEnabled: true,
        mode: SupplementReminderMode.eveningDigest,
      );

      // Nothing checked in yet on Tuesday 10:00 -> 7 weekly notifications (fish oil is daily).
      final initial = SupplementReminderPlanner.buildPlan(
        preferences: prefs,
        supplements: const [fishOilDailyLunch, magMonTueBedtime, pausedVitamin, asNeededVc],
        todayIntakes: const [],
        todayYmd: tuesdayYmd,
        nowUtc: tuesday1000Utc,
      );
      expect(initial.length, 7);
      final tuesdayInitial = initial.firstWhere(
        (n) => n.id == SupplementReminderIds.eveningWeekly(1),
      );
      expect(tuesdayInitial.day, 8);
      expect(tuesdayInitial.hour, 21);
      expect(tuesdayInitial.minute, 0);
      expect(tuesdayInitial.repeatsWeekly, isTrue);
      expect(tuesdayInitial.body, contains('2 项待打卡'));

      // Partial completion on Tuesday (fish oil done, magnesium still pending):
      // Tonight gets a single one-shot (9187) mentioning ONLY magnesium,
      // while next Tuesday (9181) becomes a one-shot on Dec 15 (no duplicate tonight!).
      final partial = SupplementReminderPlanner.buildPlan(
        preferences: prefs,
        supplements: const [fishOilDailyLunch, magMonTueBedtime],
        todayIntakes: const [
          SupplementIntake(
            id: 'i1',
            supplementId: 'fish-oil',
            date: tuesdayYmd,
            slot: SupplementSlot.lunch,
            name: '深海鱼油',
            quantity: 2,
            unit: '粒',
            version: 1,
          ),
        ],
        todayYmd: tuesdayYmd,
        nowUtc: tuesday1000Utc,
      );
      expect(partial.length, 8);
      final tonightOnly = partial.firstWhere(
        (n) => n.id == SupplementReminderIds.eveningTodayRemaining,
      );
      expect(tonightOnly.day, 8);
      expect(tonightOnly.repeatsWeekly, isFalse);
      expect(tonightOnly.body, contains('甘氨酸镁'));
      expect(tonightOnly.body, isNot(contains('2 项')));

      final nextTuesday = partial.firstWhere(
        (n) => n.id == SupplementReminderIds.eveningWeekly(1),
      );
      expect(nextTuesday.day, 15);
      expect(nextTuesday.repeatsWeekly, isFalse);

      // All items completed on Tuesday before 21:00 -> NO notification dated Dec 8!
      final allDone = SupplementReminderPlanner.buildPlan(
        preferences: prefs,
        supplements: const [fishOilDailyLunch, magMonTueBedtime],
        todayIntakes: const [
          SupplementIntake(
            id: 'i1',
            supplementId: 'fish-oil',
            date: tuesdayYmd,
            slot: SupplementSlot.lunch,
            name: '深海鱼油',
            quantity: 2,
            unit: '粒',
            version: 1,
          ),
          SupplementIntake(
            id: 'i2',
            supplementId: 'magnesium',
            date: tuesdayYmd,
            slot: SupplementSlot.bedtime,
            name: '甘氨酸镁',
            quantity: 2,
            unit: '粒',
            version: 1,
          ),
        ],
        todayYmd: tuesdayYmd,
        nowUtc: tuesday1000Utc,
      );
      expect(allDone.where((n) => n.day == 8), isEmpty);
      final nextTueAfterDone = allDone.firstWhere(
        (n) => n.id == SupplementReminderIds.eveningWeekly(1),
      );
      expect(nextTueAfterDone.day, 15);
      expect(nextTueAfterDone.repeatsWeekly, isFalse);

      // After 21:00 on Tuesday -> schedules next Tuesday with weekly repeat.
      final afterClock = SupplementReminderPlanner.buildPlan(
        preferences: prefs,
        supplements: const [fishOilDailyLunch],
        todayIntakes: const [],
        todayYmd: tuesdayYmd,
        nowUtc: tuesday2130Utc,
      );
      final tuePassed = afterClock.firstWhere(
        (n) => n.id == SupplementReminderIds.eveningWeekly(1),
      );
      expect(tuePassed.day, 15);
      expect(tuePassed.repeatsWeekly, isTrue);
    });

    test('by-slot mode stays well under iOS 64 limit and skips only completed slots today', () {
      final prefs = SupplementReminderPreferences.defaults()
          .copyWith(masterEnabled: true, mode: SupplementReminderMode.bySlot)
          .seedBySlotIfNeeded(const [fishOilDailyLunch, magMonTueBedtime]);

      // Complete lunch early at 10:00, bedtime remains pending.
      final plan = SupplementReminderPlanner.buildPlan(
        preferences: prefs,
        supplements: const [fishOilDailyLunch, magMonTueBedtime],
        todayIntakes: const [
          SupplementIntake(
            id: 'i-lunch',
            supplementId: 'fish-oil',
            date: tuesdayYmd,
            slot: SupplementSlot.lunch,
            name: '深海鱼油',
            quantity: 2,
            unit: '粒',
            version: 1,
          ),
        ],
        todayYmd: tuesdayYmd,
        nowUtc: tuesday1000Utc,
      );

      // Lunch has 7 days (Tuesday deferred to Dec 15 one-shot), bedtime has Mon & Tue.
      expect(plan.length, 9);
      final tueLunch = plan.firstWhere(
        (n) => n.id == SupplementReminderIds.slotWeekly(SupplementSlot.lunch, 1),
      );
      expect(tueLunch.day, 15);
      expect(tueLunch.repeatsWeekly, isFalse);

      final tueBedtime = plan.firstWhere(
        (n) => n.id == SupplementReminderIds.slotWeekly(SupplementSlot.bedtime, 1),
      );
      expect(tueBedtime.day, 8);
      expect(tueBedtime.repeatsWeekly, isTrue);
      expect(tueBedtime.title, 'BodyTrace · 睡前补剂');

      // Worst-case cap check: all 7 slots enabled & active every day <= 56 < 64.
      final allSlotsEnabled = SupplementReminderPreferences(
        masterEnabled: true,
        mode: SupplementReminderMode.bySlot,
        eveningTime: kDefaultEveningDigestTime,
        bySlotInitialized: true,
        slots: {
          for (final slot in SupplementSlot.values)
            slot: SlotReminderConfig(
              enabled: true,
              time: kDefaultSlotReminderTimes[slot]!,
            ),
        },
      );
      final allSlotItems = [
        for (final slot in SupplementSlot.values) ...[
          SupplementItem(
            id: '${slot.apiValue}-1',
            name: '${slot.label} A',
            defaultQuantity: 1,
            unit: '粒',
            mode: SupplementMode.scheduled,
            status: 'active',
            schedule: [SupplementScheduleItem(slot: slot, quantity: 1)],
          ),
          SupplementItem(
            id: '${slot.apiValue}-2',
            name: '${slot.label} B',
            defaultQuantity: 1,
            unit: '粒',
            mode: SupplementMode.scheduled,
            status: 'active',
            schedule: [SupplementScheduleItem(slot: slot, quantity: 1)],
          ),
        ],
      ];
      final maxPlan = SupplementReminderPlanner.buildPlan(
        preferences: allSlotsEnabled,
        supplements: allSlotItems,
        todayIntakes: [
          for (final slot in SupplementSlot.values)
            SupplementIntake(
              id: 'done-${slot.apiValue}',
              supplementId: '${slot.apiValue}-1',
              date: tuesdayYmd,
              slot: slot,
              name: '${slot.label} A',
              quantity: 1,
              unit: '粒',
              version: 1,
            ),
        ],
        todayYmd: tuesdayYmd,
        nowUtc: DateTime.utc(2026, 12, 7, 22, 0), // 06:00 Shanghai (before all 7)
      );
      expect(maxPlan.length, lessThanOrEqualTo(56));
      expect(maxPlan.length, lessThan(64));
    });

    test('extractTodayIntakes ignores historical day intakes and uses windowIntakes', () {
      const yesterday = '2026-12-07';
      const todayIntake = SupplementIntake(
        id: 'today-1',
        supplementId: 'fish-oil',
        date: tuesdayYmd,
        slot: SupplementSlot.lunch,
        name: '深海鱼油',
        quantity: 2,
        unit: '粒',
        version: 1,
      );
      const yesterdayIntake = SupplementIntake(
        id: 'yest-1',
        supplementId: 'magnesium',
        date: yesterday,
        slot: SupplementSlot.bedtime,
        name: '甘氨酸镁',
        quantity: 2,
        unit: '粒',
        version: 1,
      );
      const historicalDash = SupplementDashboard(
        date: yesterday,
        today: tuesdayYmd,
        supplements: [fishOilDailyLunch, magMonTueBedtime],
        intakes: [yesterdayIntake],
        windowIntakes: [yesterdayIntake, todayIntake],
        recentDays: [],
      );

      final extracted = SupplementReminderPlanner.extractTodayIntakes(
        dashboard: historicalDash,
        todayYmd: tuesdayYmd,
      );
      expect(extracted.map((e) => e.id), ['today-1']);
    });

    test('payload encode/parse and 1-minute test notification builder', () {
      final payload = encodeSupplementReminderPayload(
        mode: SupplementReminderMode.bySlot,
        slot: SupplementSlot.bedtime,
      );
      final parsed = tryParseSupplementReminderPayload(payload);
      expect(parsed, isNotNull);
      expect(parsed!.mode, SupplementReminderMode.bySlot);
      expect(parsed.slot, SupplementSlot.bedtime);
      expect(parsed.isTest, isFalse);
      expect(tryParseSupplementReminderPayload('{"type":"other"}'), isNull);

      final testNotif = SupplementReminderPlanner.buildTestNotification(
        mode: SupplementReminderMode.eveningDigest,
        nowUtc: tuesday1000Utc,
      );
      expect(testNotif.id, SupplementReminderIds.testNotification);
      expect(testNotif.hour, 10);
      expect(testNotif.minute, 1);
      expect(testNotif.repeatsWeekly, isFalse);
      expect(tryParseSupplementReminderPayload(testNotif.payload)?.isTest, isTrue);
    });

    test('handles duplicate-name multi-slot copy, 10s safety window, and empty weekdays', () {
      const probioticTwice = SupplementItem(
        id: 'probiotic-twice',
        name: '益生菌',
        defaultQuantity: 1,
        unit: '粒',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.morningEmpty, quantity: 1),
          SupplementScheduleItem(slot: SupplementSlot.dinner, quantity: 1),
        ],
      );
      const neverScheduled = SupplementItem(
        id: 'empty-days',
        name: '空排班补剂',
        defaultQuantity: 1,
        unit: '粒',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.lunch, quantity: 1),
        ],
        weekdays: [],
      );

      expect(
        SupplementReminderPlanner.activeScheduledSupplementCount(const [
          probioticTwice,
          neverScheduled,
        ]),
        1,
      );
      final summary = SupplementReminderPlanner.summarizeBySlot(const [
        probioticTwice,
        neverScheduled,
      ]);
      expect(summary[SupplementSlot.lunch]!.hasActive, isFalse);

      final prefs = SupplementReminderPreferences.defaults().copyWith(
        masterEnabled: true,
        mode: SupplementReminderMode.eveningDigest,
      );
      // 20:59:55 Shanghai (5 seconds before 21:00) -> inside 10s guard, defer to next Tuesday!
      final fiveSecBeforeUtc = DateTime.utc(2026, 12, 8, 12, 59, 55);
      final nearBoundaryPlan = SupplementReminderPlanner.buildPlan(
        preferences: prefs,
        supplements: const [probioticTwice],
        todayIntakes: const [],
        todayYmd: tuesdayYmd,
        nowUtc: fiveSecBeforeUtc,
      );
      final tueNotif = nearBoundaryPlan.firstWhere(
        (n) => n.id == SupplementReminderIds.eveningWeekly(1),
      );
      expect(tueNotif.day, 15);
      expect(tueNotif.repeatsWeekly, isTrue);
      expect(tueNotif.body, '今日还有「益生菌」（2 次）待打卡，点此轻记录');
    });
  });

  group('SupplementReminderController lifecycle & isolation', () {
    test('does not request permission until opt-in, handles denial, and cancels on signOut', () async {
      final gateway = _FakeNotificationGateway(grantOnRequest: false);
      final appPrefs = AppPreferences(null);
      final bodyCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();

      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => bodyCtrl),
          localNotificationGatewayProvider.overrideWithValue(gateway),
          reminderAppPreferencesProvider.overrideWithValue(appPrefs),
          reminderClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, 8, 2, 0),
          ),
        ],
      );
      addTearDown(container.dispose);

      final reminderCtrl = container.read(
        supplementReminderControllerProvider.notifier,
      );
      await reminderCtrl.flushQueueForTest();
      expect(gateway.requestPermissionCalls, 0);
      expect(gateway.scheduled, isEmpty);

      // First opt-in denied -> stays off, shows denied status.
      final denied = await reminderCtrl.setMasterEnabled(true);
      expect(denied, isFalse);
      expect(gateway.requestPermissionCalls, 1);
      expect(
        container.read(supplementReminderControllerProvider).permissionStatus,
        ReminderPermissionStatus.denied,
      );
      expect(
        container
            .read(supplementReminderControllerProvider)
            .preferences
            .masterEnabled,
        isFalse,
      );

      // User later grants permission -> turns on and schedules reminders.
      gateway.grantOnRequest = true;
      final granted = await reminderCtrl.setMasterEnabled(true);
      expect(granted, isTrue);
      expect(gateway.scheduled, isNotEmpty);

      // Schedule 1-minute test reminder -> kept alongside regular schedule.
      final testRes = await reminderCtrl.scheduleTestReminder();
      expect(testRes.ok, isTrue);
      expect(
        gateway.scheduled.containsKey(SupplementReminderIds.testNotification),
        isTrue,
      );

      // Viewing a past date must NOT lose today's check-in awareness or wipe alarms.
      final countBeforePast = gateway.scheduled.length;
      final yesterday = BizDate.shift(bodyCtrl.state.today, -1);
      await bodyCtrl.selectDate(yesterday);
      await reminderCtrl.flushQueueForTest();
      expect(gateway.scheduled.length, countBeforePast);

      // Signing out immediately cancels ALL OS notifications.
      await bodyCtrl.signOut();
      await reminderCtrl.flushQueueForTest();
      expect(gateway.cancelAllCalls, greaterThanOrEqualTo(1));
      expect(gateway.scheduled, isEmpty);
    });

    test('pausing or deleting all supplements removes all scheduled notifications', () async {
      final gateway = _FakeNotificationGateway(grantOnRequest: true);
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

      final reminderCtrl = container.read(
        supplementReminderControllerProvider.notifier,
      );
      await reminderCtrl.flushQueueForTest();
      await reminderCtrl.setMasterEnabled(true);
      expect(gateway.scheduled, isNotEmpty);

      // Pause every scheduled demo supplement.
      for (final item in List<SupplementItem>.of(
        bodyCtrl.state.supplements!.supplements,
      )) {
        await bodyCtrl.setSupplementPaused(item, true);
      }
      await reminderCtrl.flushQueueForTest();
      expect(gateway.scheduled, isEmpty);
      expect(
        container.read(supplementReminderControllerProvider).scheduledCount,
        0,
      );
    });

    test('isolates preferences across live accounts and cancels notifications on switch', () async {
      final gateway = _FakeNotificationGateway(grantOnRequest: true);
      final appPrefs = AppPreferences(null);
      final store = MemoryKeyValueStore();
      await store.write(StorageKeys.authToken, 'token-a');
      final api = _StubLiveApi(
        userId: 'user-a',
        supplements: [
          {
            'id': 's1',
            'name': '深海鱼油',
            'defaultQuantity': 2,
            'unit': '粒',
            'mode': 'scheduled',
            'status': 'active',
            'schedule': [
              {'slot': 'lunch', 'quantity': 2},
            ],
          },
        ],
      );
      final bodyCtrl = BodyTraceController(
        secureStore: store,
        prefs: appPrefs,
        apiClient: api,
        autoBootstrap: false,
      );

      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => bodyCtrl),
          localNotificationGatewayProvider.overrideWithValue(gateway),
          reminderAppPreferencesProvider.overrideWithValue(appPrefs),
        ],
      );
      addTearDown(container.dispose);

      final reminderCtrl = container.read(
        supplementReminderControllerProvider.notifier,
      );
      await bodyCtrl.bootstrap();
      await reminderCtrl.flushQueueForTest();
      await reminderCtrl.setMasterEnabled(true);
      await reminderCtrl.setEveningTime(
        const ReminderTimeOfDay(hour: 21, minute: 30),
      );
      expect(gateway.scheduled, isNotEmpty);

      // Sign out user A -> clears OS notifications.
      await bodyCtrl.signOut();
      await reminderCtrl.flushQueueForTest();
      expect(gateway.scheduled, isEmpty);

      // Sign in as user B -> defaults to off (isolated from user A).
      await store.write(StorageKeys.authToken, 'token-b');
      api.userId = 'user-b';
      await bodyCtrl.bootstrap();
      await reminderCtrl.flushQueueForTest();
      final userBPrefs = container
          .read(supplementReminderControllerProvider)
          .preferences;
      expect(userBPrefs.masterEnabled, isFalse);
      expect(userBPrefs.eveningTime, kDefaultEveningDigestTime);
      expect(gateway.scheduled, isEmpty);
    });

    test('preserves cold-launch notification payload across boot and degrades safely on unsupported platform', () async {
      final launchGateway = _FakeNotificationGateway(
        grantOnRequest: true,
        launchPayload: encodeSupplementReminderPayload(
          mode: SupplementReminderMode.bySlot,
          slot: SupplementSlot.lunch,
        ),
      );
      final bodyCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      );
      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => bodyCtrl),
          localNotificationGatewayProvider.overrideWithValue(launchGateway),
          reminderAppPreferencesProvider.overrideWithValue(AppPreferences(null)),
        ],
      );
      addTearDown(container.dispose);

      // Start from Demo (authenticated) and verify cold-launch payload is captured.
      bodyCtrl.enterDemoMode();
      final ctrl = container.read(supplementReminderControllerProvider.notifier);
      await ctrl.flushQueueForTest();
      final pending = container
          .read(supplementReminderControllerProvider)
          .pendingTap;
      expect(pending, isNotNull);
      expect(pending!.slot, SupplementSlot.lunch);

      // Unsupported platform (e.g. Android before Android rollout) saves prefs without crashing.
      final unsupportedGateway = _FakeNotificationGateway(supported: false);
      final unsupportedBody = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();
      final unsupportedContainer = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => unsupportedBody),
          localNotificationGatewayProvider.overrideWithValue(unsupportedGateway),
          reminderAppPreferencesProvider.overrideWithValue(AppPreferences(null)),
        ],
      );
      addTearDown(unsupportedContainer.dispose);

      final unsupportedCtrl = unsupportedContainer.read(
        supplementReminderControllerProvider.notifier,
      );
      await unsupportedCtrl.flushQueueForTest();
      expect(
        unsupportedContainer
            .read(supplementReminderControllerProvider)
            .permissionStatus,
        ReminderPermissionStatus.unsupported,
      );
      final savedOk = await unsupportedCtrl.setMasterEnabled(true);
      expect(savedOk, isTrue);
      expect(unsupportedGateway.scheduled, isEmpty);
      final testRes = await unsupportedCtrl.scheduleTestReminder();
      expect(testRes.ok, isFalse);
    });

    test('clearing all records while viewing a past date invalidates cached today intakes', () async {
      final gateway = _FakeNotificationGateway(grantOnRequest: true);
      final bodyCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();

      final today = bodyCtrl.state.today;
      final todayDt = BizDate.parse(today);
      // Fixed clock at 10:00 Asia/Shanghai on today (before 21:00 evening digest).
      final today1000Utc = DateTime.utc(
        todayDt.year,
        todayDt.month,
        todayDt.day,
        2,
        0,
      );

      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => bodyCtrl),
          localNotificationGatewayProvider.overrideWithValue(gateway),
          reminderAppPreferencesProvider.overrideWithValue(AppPreferences(null)),
          reminderClockProvider.overrideWithValue(() => today1000Utc),
        ],
      );
      addTearDown(container.dispose);

      final reminderCtrl = container.read(
        supplementReminderControllerProvider.notifier,
      );
      await reminderCtrl.flushQueueForTest();
      await reminderCtrl.setMasterEnabled(true);

      // Complete all remaining demo items for today -> tonight becomes silent!
      final dash = bodyCtrl.state.supplements!;
      for (final slot in [SupplementSlot.lunch, SupplementSlot.bedtime]) {
        final candidates = [
          for (final item in dash.supplements)
            for (final sc in item.schedule)
              if (sc.slot == slot) (item, sc.quantity),
        ];
        await bodyCtrl.completeSlotSupplements(slot, candidates, date: today);
      }
      await reminderCtrl.flushQueueForTest();
      expect(
        gateway.scheduled.values.where(
          (n) => n.year == todayDt.year && n.month == todayDt.month && n.day == todayDt.day,
        ),
        isEmpty,
      );

      // Navigate to yesterday, then clear all records -> tonight must be restored!
      await bodyCtrl.selectDate(BizDate.shift(today, -1));
      await bodyCtrl.clearAllRecords();
      await reminderCtrl.flushQueueForTest();

      final tonightNotifs = gateway.scheduled.values.where(
        (n) => n.year == todayDt.year && n.month == todayDt.month && n.day == todayDt.day,
      );
      expect(tonightNotifs, isNotEmpty);
    });
  });

  group('Widget & Navigation Integration', () {
    testWidgets('SupplementsScreen and ProfileSettingsScreen open reminder sheet and switch dual modes', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final gateway = _FakeNotificationGateway(grantOnRequest: true);
      final appPrefs = AppPreferences(null);
      final bodyCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();

      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => bodyCtrl),
          localNotificationGatewayProvider.overrideWithValue(gateway),
          reminderAppPreferencesProvider.overrideWithValue(appPrefs),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SafeArea(child: SupplementsScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Entry pill exists on SupplementsScreen.
      final pill = find.byKey(const ValueKey('supplements-reminder-pill'));
      expect(pill, findsOneWidget);
      await tester.tap(pill);
      await tester.pumpAndSettle();

      // Default mode is evening digest (21:00).
      expect(
        find.byKey(const ValueKey('supplement-reminder-evening-panel')),
        findsOneWidget,
      );
      expect(find.text('晚间统一提醒时间'), findsOneWidget);

      // Enable master switch.
      await tester.tap(
        find.byKey(const ValueKey('supplement-reminder-master-switch')),
      );
      await tester.pumpAndSettle();
      expect(gateway.requestPermissionCalls, 1);
      expect(gateway.scheduled, isNotEmpty);

      // Tap 1-minute test button.
      final testBtn = find.byKey(
        const ValueKey('supplement-reminder-test-btn'),
      );
      await tester.ensureVisible(testBtn);
      await tester.tap(testBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('已安排 1 分钟后测试提醒'), findsOneWidget);

      // Switch to by-slot mode -> auto-seeds active Demo slots (breakfast, lunch, bedtime).
      await tester.tap(find.text('按昼夜时段'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('supplement-reminder-byslot-panel')),
        findsOneWidget,
      );
      final prefsAfterSwitch = container
          .read(supplementReminderControllerProvider)
          .preferences;
      expect(prefsAfterSwitch.configFor(SupplementSlot.breakfast).enabled, isTrue);
      expect(prefsAfterSwitch.configFor(SupplementSlot.lunch).enabled, isTrue);
      expect(prefsAfterSwitch.configFor(SupplementSlot.bedtime).enabled, isTrue);
      expect(prefsAfterSwitch.configFor(SupplementSlot.workout).enabled, isFalse);

      // Close sheet and verify ProfileSettingsScreen tile also reflects enabled state.
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProfileSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const ValueKey('settings-supplement-reminder-tile'));
      expect(tile, findsOneWidget);
      expect(find.text('补剂昼夜提醒'), findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('开启补剂提醒'), findsOneWidget);
    });

    testWidgets('tapping a notification routes AppShell straight to Supplements tab on today', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final gateway = _FakeNotificationGateway(grantOnRequest: true);
      final bodyCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();
      // Start on yesterday to verify notification tap returns to today.
      final yesterday = BizDate.shift(bodyCtrl.state.today, -1);
      await bodyCtrl.selectDate(yesterday);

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
          child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
        ),
      );
      await tester.pumpAndSettle();

      // Initially on Journal tab.
      expect(bodyCtrl.state.selectedDate, yesterday);

      // Simulate tapping a delivered supplement notification.
      gateway.simulateTap(
        encodeSupplementReminderPayload(
          mode: SupplementReminderMode.eveningDigest,
        ),
      );
      await tester.pumpAndSettle();

      // Routed to Supplements tab and reset to today.
      expect(bodyCtrl.state.selectedDate, bodyCtrl.state.today);
      expect(find.text('每日补剂'), findsOneWidget);
      expect(
        container.read(supplementReminderControllerProvider).pendingTap,
        isNull,
      );
    });

    testWidgets('shows gentle permission-denied banner and avoids overflow on 360x800 with 1.3x text scale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final gateway = _FakeNotificationGateway(grantOnRequest: false);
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
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.3),
            ),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: SafeArea(child: SupplementsScreen())),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('supplements-reminder-pill')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('supplement-reminder-master-switch')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('supplement-reminder-permission-banner')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('supplement-reminder-open-settings-btn')),
      );
      await tester.pumpAndSettle();
      expect(gateway.openSettingsCalls, 1);

      // Switch to by-slot under 360x800 + 1.3x text scale -> zero overflow.
      await tester.tap(find.text('按昼夜时段'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows honest non-iOS and revoked-permission status chips in settings and sheet', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      // 1) Non-iOS platform saved preference must NOT claim active delivery.
      final unsupportedGateway = _FakeNotificationGateway(supported: false);
      final demoCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();
      final unsupportedContainer = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => demoCtrl),
          localNotificationGatewayProvider.overrideWithValue(unsupportedGateway),
          reminderAppPreferencesProvider.overrideWithValue(AppPreferences(null)),
        ],
      );
      addTearDown(unsupportedContainer.dispose);
      final unsupportedNotifier = unsupportedContainer.read(
        supplementReminderControllerProvider.notifier,
      );
      await unsupportedNotifier.flushQueueForTest();
      await unsupportedNotifier.setMasterEnabled(true);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: unsupportedContainer,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProfileSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('仅 iOS'), findsOneWidget);

      // 2) Enabled on iOS, then user revokes OS notification permission -> shows 待授权 & honest sheet copy.
      final revokedGateway = _FakeNotificationGateway(grantOnRequest: true);
      final revokedDemo = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
      )..enterDemoMode();
      final revokedContainer = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => revokedDemo),
          localNotificationGatewayProvider.overrideWithValue(revokedGateway),
          reminderAppPreferencesProvider.overrideWithValue(AppPreferences(null)),
        ],
      );
      addTearDown(revokedContainer.dispose);
      final revokedNotifier = revokedContainer.read(
        supplementReminderControllerProvider.notifier,
      );
      await revokedNotifier.flushQueueForTest();
      await revokedNotifier.setMasterEnabled(true);
      revokedGateway.currentPermission = ReminderPermissionStatus.denied;
      await revokedNotifier.refreshPermissionStatus();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: revokedContainer,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProfileSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('待授权'), findsOneWidget);

      final tile = find.byKey(const ValueKey('settings-supplement-reminder-tile'));
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.textContaining('已保留偏好'), findsOneWidget);
    });
  });
}
