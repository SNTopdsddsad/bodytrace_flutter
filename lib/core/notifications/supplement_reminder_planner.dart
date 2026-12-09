import '../config/app_config.dart';
import '../models/supplement_models.dart';
import 'supplement_reminder_models.dart';

/// Deterministic local notification IDs reserved strictly for supplement
/// reminders so they never collide with other future notification features.
class SupplementReminderIds {
  const SupplementReminderIds._();

  static const int managedMin = 9100;
  static const int managedMax = 9187;

  /// Weekly (or next-week skipped one-shot) ID for [slot] on [weekdayMonday0].
  /// Covers `9100..9166` (7 slots × 7 weekdays = max 49).
  static int slotWeekly(SupplementSlot slot, int weekdayMonday0) =>
      9100 + slot.index * 10 + weekdayMonday0;

  /// Today-only one-shot ID for [slot] when partially completed today (`9170..9176`).
  static int slotTodayRemaining(SupplementSlot slot) => 9170 + slot.index;

  /// Weekly (or next-week skipped one-shot) evening digest ID (`9180..9186`).
  static int eveningWeekly(int weekdayMonday0) => 9180 + weekdayMonday0;

  /// Tonight-only one-shot evening digest ID when partially completed today.
  static const int eveningTodayRemaining = 9187;

  /// Dedicated ID for the user-triggered 1-minute test notification.
  static const int testNotification = 9199;

  static bool isManagedScheduleId(int id) =>
      id >= managedMin && id <= managedMax;
}

/// Summary of active scheduled supplements mapped to a single circadian slot.
class SlotSupplementSummary {
  const SlotSupplementSummary({
    required this.slot,
    required this.supplements,
    required this.weekdays,
  });

  final SupplementSlot slot;
  final List<SupplementItem> supplements;

  /// Union of scheduled weekdays (`0 = Mon .. 6 = Sun`); `null` means every day.
  final List<int>? weekdays;

  bool get hasActive => supplements.isNotEmpty;
}

/// Pure, clock-injectable planner that transforms user reminder preferences,
/// active supplements, and today's check-ins into an exact list of local
/// notifications in `Asia/Shanghai` (UTC+8).
///
/// Key guarantees:
/// - Never exceeds iOS's 64 pending local notification limit (max 8 in
///   [SupplementReminderMode.eveningDigest], max 56 in [SupplementReminderMode.bySlot]).
/// - Never schedules a slot/day without at least one active scheduled supplement.
/// - Skips today cleanly when all items for today (or the slot) are already
///   checked in before the trigger clock, scheduling next week's occurrence as
///   a one-shot so the next week is preserved without firing today.
/// - Re-enables today immediately if a check-in is undone before the trigger.
class SupplementReminderPlanner {
  const SupplementReminderPlanner._();

  /// Builds the exact set of scheduled notifications to keep registered.
  static List<ScheduledSupplementNotification> buildPlan({
    required SupplementReminderPreferences preferences,
    required List<SupplementItem> supplements,
    required List<SupplementIntake> todayIntakes,
    required String todayYmd,
    required DateTime nowUtc,
  }) {
    if (!preferences.masterEnabled) return const [];

    final scheduled = supplements
        .where(
          (item) =>
              item.isActive &&
              item.mode == SupplementMode.scheduled &&
              item.schedule.isNotEmpty,
        )
        .toList();
    if (scheduled.isEmpty) return const [];

    final todayWeekday = BizDate.weekdayMonday0(todayYmd);
    final result = switch (preferences.mode) {
      SupplementReminderMode.eveningDigest => _planEveningDigest(
        time: preferences.eveningTime,
        scheduled: scheduled,
        todayIntakes: todayIntakes,
        todayYmd: todayYmd,
        todayWeekday: todayWeekday,
        nowUtc: nowUtc,
      ),
      SupplementReminderMode.bySlot => _planBySlot(
        preferences: preferences,
        scheduled: scheduled,
        todayIntakes: todayIntakes,
        todayYmd: todayYmd,
        todayWeekday: todayWeekday,
        nowUtc: nowUtc,
      ),
    };

    result.sort((a, b) => a.id.compareTo(b.id));
    return result;
  }

  /// Builds a one-shot test notification firing [delay] from [nowUtc] (default
  /// 1 minute) in `Asia/Shanghai`.
  static ScheduledSupplementNotification buildTestNotification({
    required SupplementReminderMode mode,
    required DateTime nowUtc,
    Duration delay = const Duration(minutes: 1),
  }) {
    final safeDelay = delay < const Duration(seconds: 5)
        ? const Duration(seconds: 5)
        : delay;
    final targetShanghai = nowUtc
        .toUtc()
        .add(safeDelay)
        .add(AppConfig.appUtcOffset);
    return ScheduledSupplementNotification(
      id: SupplementReminderIds.testNotification,
      mode: mode,
      weekdayMonday0: -1,
      year: targetShanghai.year,
      month: targetShanghai.month,
      day: targetShanghai.day,
      hour: targetShanghai.hour,
      minute: targetShanghai.minute,
      second: targetShanghai.second,
      repeatsWeekly: false,
      title: 'BodyTrace · 补剂提醒测试',
      body: '锁屏提醒已就绪，点此直达今日补剂打卡',
      payload: encodeSupplementReminderPayload(mode: mode, isTest: true),
    );
  }

  /// Summarizes active scheduled supplements per circadian slot for UI display.
  static Map<SupplementSlot, SlotSupplementSummary> summarizeBySlot(
    List<SupplementItem> supplements,
  ) {
    final map = <SupplementSlot, SlotSupplementSummary>{};
    for (final slot in SupplementSlot.values) {
      final items = <SupplementItem>[];
      final weekdayUnion = <int>{};
      var hasDaily = false;
      for (final item in supplements) {
        if (!item.isActive || item.mode != SupplementMode.scheduled) continue;
        final days = item.weekdays;
        if (days != null && days.isEmpty) continue;
        if (!item.schedule.any((s) => s.slot == slot)) continue;
        items.add(item);
        if (days == null || days.length == 7) {
          hasDaily = true;
        } else {
          weekdayUnion.addAll(days);
        }
      }
      map[slot] = SlotSupplementSummary(
        slot: slot,
        supplements: items,
        weekdays: items.isEmpty || hasDaily || weekdayUnion.length == 7
            ? null
            : (weekdayUnion.toList()..sort()),
      );
    }
    return map;
  }

  /// Counts distinct active scheduled supplements that would trigger reminders
  /// under the current [preferences].
  static int activeScheduledSupplementCount(List<SupplementItem> supplements) {
    return supplements
        .where(
          (item) =>
              item.isActive &&
              item.mode == SupplementMode.scheduled &&
              item.schedule.isNotEmpty &&
              (item.weekdays == null || item.weekdays!.isNotEmpty),
        )
        .length;
  }

  /// Extracts today's intakes reliably even when [dashboard] is currently
  /// showing a past business date.
  static List<SupplementIntake> extractTodayIntakes({
    required SupplementDashboard dashboard,
    required String todayYmd,
    List<SupplementIntake>? cachedTodayIntakes,
  }) {
    if (dashboard.date == todayYmd) {
      return dashboard.intakes;
    }
    final fromWindow = dashboard.windowIntakes
        .where((e) => e.date == todayYmd)
        .toList();
    if (fromWindow.isNotEmpty) {
      return fromWindow;
    }
    final todaySummary = dashboard.recentDays
        .where((d) => d.date == todayYmd)
        .firstOrNull;
    if (todaySummary != null && todaySummary.taken == 0) {
      return const <SupplementIntake>[];
    }
    return cachedTodayIntakes ?? const <SupplementIntake>[];
  }

  static List<ScheduledSupplementNotification> _planEveningDigest({
    required ReminderTimeOfDay time,
    required List<SupplementItem> scheduled,
    required List<SupplementIntake> todayIntakes,
    required String todayYmd,
    required int todayWeekday,
    required DateTime nowUtc,
  }) {
    final notifications = <ScheduledSupplementNotification>[];
    final todayTargetUtc = _shanghaiToUtc(todayYmd, time);
    final beforeTodayTrigger = todayTargetUtc.isAfter(
      nowUtc.toUtc().add(const Duration(seconds: 10)),
    );
    final payload = encodeSupplementReminderPayload(
      mode: SupplementReminderMode.eveningDigest,
    );

    for (var weekday = 0; weekday < 7; weekday++) {
      final deltaDays = (weekday - todayWeekday + 7) % 7;
      if (weekday != todayWeekday) {
        final targetYmd = BizDate.shift(todayYmd, deltaDays);
        final planned = _plannedEntriesForDate(scheduled, targetYmd, weekday);
        if (planned.isEmpty) continue;
        notifications.add(
          _buildNotification(
            id: SupplementReminderIds.eveningWeekly(weekday),
            mode: SupplementReminderMode.eveningDigest,
            weekdayMonday0: weekday,
            ymd: targetYmd,
            time: time,
            repeatsWeekly: true,
            title: 'BodyTrace · 晚间补剂提醒',
            body: _formatEveningBody(planned),
            payload: payload,
          ),
        );
        continue;
      }

      // Today's weekday: evaluate completion status & trigger boundary.
      final nextWeekYmd = BizDate.shift(todayYmd, 7);
      final plannedNextWeek = _plannedEntriesForDate(
        scheduled,
        nextWeekYmd,
        weekday,
      );
      if (!beforeTodayTrigger) {
        if (plannedNextWeek.isEmpty) continue;
        notifications.add(
          _buildNotification(
            id: SupplementReminderIds.eveningWeekly(weekday),
            mode: SupplementReminderMode.eveningDigest,
            weekdayMonday0: weekday,
            ymd: nextWeekYmd,
            time: time,
            repeatsWeekly: true,
            title: 'BodyTrace · 晚间补剂提醒',
            body: _formatEveningBody(plannedNextWeek),
            payload: payload,
          ),
        );
        continue;
      }

      final plannedToday = _plannedEntriesForDate(scheduled, todayYmd, weekday);
      final remainingToday = _filterRemaining(plannedToday, todayIntakes);

      if (remainingToday.isEmpty) {
        // Either nothing planned today (e.g. future startDate) or everything is
        // already checked in -> keep tonight completely silent, preserve next week.
        if (plannedNextWeek.isNotEmpty) {
          notifications.add(
            _buildNotification(
              id: SupplementReminderIds.eveningWeekly(weekday),
              mode: SupplementReminderMode.eveningDigest,
              weekdayMonday0: weekday,
              ymd: nextWeekYmd,
              time: time,
              repeatsWeekly: false,
              title: 'BodyTrace · 晚间补剂提醒',
              body: _formatEveningBody(plannedNextWeek),
              payload: payload,
            ),
          );
        }
        continue;
      }

      final sameAsNextWeek = _sameEntryList(remainingToday, plannedNextWeek);
      if (sameAsNextWeek) {
        notifications.add(
          _buildNotification(
            id: SupplementReminderIds.eveningWeekly(weekday),
            mode: SupplementReminderMode.eveningDigest,
            weekdayMonday0: weekday,
            ymd: todayYmd,
            time: time,
            repeatsWeekly: true,
            title: 'BodyTrace · 晚间补剂提醒',
            body: _formatEveningBody(remainingToday),
            payload: payload,
          ),
        );
      } else {
        // Tonight has a tailored subset (partially checked in or startDate delta):
        // fire one-shot tonight with exact remaining items + one-shot next week.
        notifications.add(
          _buildNotification(
            id: SupplementReminderIds.eveningTodayRemaining,
            mode: SupplementReminderMode.eveningDigest,
            weekdayMonday0: weekday,
            ymd: todayYmd,
            time: time,
            repeatsWeekly: false,
            title: 'BodyTrace · 晚间补剂提醒',
            body: _formatEveningBody(remainingToday),
            payload: payload,
          ),
        );
        if (plannedNextWeek.isNotEmpty) {
          notifications.add(
            _buildNotification(
              id: SupplementReminderIds.eveningWeekly(weekday),
              mode: SupplementReminderMode.eveningDigest,
              weekdayMonday0: weekday,
              ymd: nextWeekYmd,
              time: time,
              repeatsWeekly: false,
              title: 'BodyTrace · 晚间补剂提醒',
              body: _formatEveningBody(plannedNextWeek),
              payload: payload,
            ),
          );
        }
      }
    }

    return notifications;
  }

  static List<ScheduledSupplementNotification> _planBySlot({
    required SupplementReminderPreferences preferences,
    required List<SupplementItem> scheduled,
    required List<SupplementIntake> todayIntakes,
    required String todayYmd,
    required int todayWeekday,
    required DateTime nowUtc,
  }) {
    final notifications = <ScheduledSupplementNotification>[];

    for (final slot in SupplementSlot.values) {
      final cfg = preferences.configFor(slot);
      if (!cfg.enabled) continue;

      final time = cfg.time;
      final todayTargetUtc = _shanghaiToUtc(todayYmd, time);
      final beforeTodayTrigger = todayTargetUtc.isAfter(
        nowUtc.toUtc().add(const Duration(seconds: 1)),
      );
      final title = 'BodyTrace · ${slot.label}补剂';
      final payload = encodeSupplementReminderPayload(
        mode: SupplementReminderMode.bySlot,
        slot: slot,
      );

      for (var weekday = 0; weekday < 7; weekday++) {
        final deltaDays = (weekday - todayWeekday + 7) % 7;
        if (weekday != todayWeekday) {
          final targetYmd = BizDate.shift(todayYmd, deltaDays);
          final planned = _plannedEntriesForSlot(
            scheduled,
            slot,
            targetYmd,
            weekday,
          );
          if (planned.isEmpty) continue;
          notifications.add(
            _buildNotification(
              id: SupplementReminderIds.slotWeekly(slot, weekday),
              mode: SupplementReminderMode.bySlot,
              slot: slot,
              weekdayMonday0: weekday,
              ymd: targetYmd,
              time: time,
              repeatsWeekly: true,
              title: title,
              body: _formatSlotBody(planned, remainingOnly: false),
              payload: payload,
            ),
          );
          continue;
        }

        final nextWeekYmd = BizDate.shift(todayYmd, 7);
        final plannedNextWeek = _plannedEntriesForSlot(
          scheduled,
          slot,
          nextWeekYmd,
          weekday,
        );
        if (!beforeTodayTrigger) {
          if (plannedNextWeek.isEmpty) continue;
          notifications.add(
            _buildNotification(
              id: SupplementReminderIds.slotWeekly(slot, weekday),
              mode: SupplementReminderMode.bySlot,
              slot: slot,
              weekdayMonday0: weekday,
              ymd: nextWeekYmd,
              time: time,
              repeatsWeekly: true,
              title: title,
              body: _formatSlotBody(plannedNextWeek, remainingOnly: false),
              payload: payload,
            ),
          );
          continue;
        }

        final plannedToday = _plannedEntriesForSlot(
          scheduled,
          slot,
          todayYmd,
          weekday,
        );
        final remainingToday = _filterRemaining(plannedToday, todayIntakes);

        if (remainingToday.isEmpty) {
          if (plannedNextWeek.isNotEmpty) {
            notifications.add(
              _buildNotification(
                id: SupplementReminderIds.slotWeekly(slot, weekday),
                mode: SupplementReminderMode.bySlot,
                slot: slot,
                weekdayMonday0: weekday,
                ymd: nextWeekYmd,
                time: time,
                repeatsWeekly: false,
                title: title,
                body: _formatSlotBody(plannedNextWeek, remainingOnly: false),
                payload: payload,
              ),
            );
          }
          continue;
        }

        final sameAsNextWeek = _sameEntryList(remainingToday, plannedNextWeek);
        if (sameAsNextWeek) {
          notifications.add(
            _buildNotification(
              id: SupplementReminderIds.slotWeekly(slot, weekday),
              mode: SupplementReminderMode.bySlot,
              slot: slot,
              weekdayMonday0: weekday,
              ymd: todayYmd,
              time: time,
              repeatsWeekly: true,
              title: title,
              body: _formatSlotBody(remainingToday, remainingOnly: false),
              payload: payload,
            ),
          );
        } else {
          notifications.add(
            _buildNotification(
              id: SupplementReminderIds.slotTodayRemaining(slot),
              mode: SupplementReminderMode.bySlot,
              slot: slot,
              weekdayMonday0: weekday,
              ymd: todayYmd,
              time: time,
              repeatsWeekly: false,
              title: title,
              body: _formatSlotBody(remainingToday, remainingOnly: true),
              payload: payload,
            ),
          );
          if (plannedNextWeek.isNotEmpty) {
            notifications.add(
              _buildNotification(
                id: SupplementReminderIds.slotWeekly(slot, weekday),
                mode: SupplementReminderMode.bySlot,
                slot: slot,
                weekdayMonday0: weekday,
                ymd: nextWeekYmd,
                time: time,
                repeatsWeekly: false,
                title: title,
                body: _formatSlotBody(plannedNextWeek, remainingOnly: false),
                payload: payload,
              ),
            );
          }
        }
      }
    }

    return notifications;
  }

  static List<({SupplementItem item, SupplementSlot slot})>
  _plannedEntriesForDate(
    List<SupplementItem> scheduled,
    String ymd,
    int weekdayMonday0,
  ) {
    final entries = <({SupplementItem item, SupplementSlot slot})>[];
    for (final slot in SupplementSlot.values) {
      entries.addAll(_plannedEntriesForSlot(scheduled, slot, ymd, weekdayMonday0));
    }
    return entries;
  }

  static List<({SupplementItem item, SupplementSlot slot})>
  _plannedEntriesForSlot(
    List<SupplementItem> scheduled,
    SupplementSlot slot,
    String ymd,
    int weekdayMonday0,
  ) {
    final entries = <({SupplementItem item, SupplementSlot slot})>[];
    for (final item in scheduled) {
      if (item.startDate != null && item.startDate!.compareTo(ymd) > 0) {
        continue;
      }
      if (!item.isScheduledOnWeekday(weekdayMonday0)) continue;
      if (item.schedule.any((s) => s.slot == slot)) {
        entries.add((item: item, slot: slot));
      }
    }
    return entries;
  }

  static List<({SupplementItem item, SupplementSlot slot})> _filterRemaining(
    List<({SupplementItem item, SupplementSlot slot})> planned,
    List<SupplementIntake> todayIntakes,
  ) {
    if (todayIntakes.isEmpty) return planned;
    final completed = <(String, SupplementSlot)>{
      for (final intake in todayIntakes)
        if (intake.supplementId != null) (intake.supplementId!, intake.slot),
    };
    return [
      for (final entry in planned)
        if (!completed.contains((entry.item.id, entry.slot))) entry,
    ];
  }

  static bool _sameEntryList(
    List<({SupplementItem item, SupplementSlot slot})> a,
    List<({SupplementItem item, SupplementSlot slot})> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].item.id != b[i].item.id ||
          a[i].slot != b[i].slot ||
          a[i].item.name != b[i].item.name) {
        return false;
      }
    }
    return true;
  }

  static String _safeName(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? '补剂' : trimmed;
  }

  static String _formatEveningBody(
    List<({SupplementItem item, SupplementSlot slot})> entries,
  ) {
    final firstName = _safeName(entries.first.item.name);
    final count = entries.length;
    if (count == 1) {
      return '今日还有「$firstName」待打卡，点此轻打卡';
    }
    final uniqueNames = {for (final e in entries) _safeName(e.item.name)};
    if (uniqueNames.length == 1) {
      return '今日还有「$firstName」（$count 次）待打卡，点此轻记录';
    }
    return '今日还有「$firstName」等 $count 项待打卡，点此轻记录';
  }

  static String _formatSlotBody(
    List<({SupplementItem item, SupplementSlot slot})> entries, {
    required bool remainingOnly,
  }) {
    final firstName = _safeName(entries.first.item.name);
    final count = entries.length;
    if (remainingOnly) {
      return count == 1
          ? '本时段还有「$firstName」待打卡，点此轻打卡'
          : '本时段还有「$firstName」等 $count 项待打卡，点此轻记录';
    }
    if (count == 1) {
      return '记得服用「$firstName」，点此轻打卡';
    }
    return '「$firstName」等 $count 项待打卡，点此轻记录';
  }

  static DateTime _shanghaiToUtc(String ymd, ReminderTimeOfDay time) {
    final dt = BizDate.parse(ymd);
    return DateTime.utc(
      dt.year,
      dt.month,
      dt.day,
      time.hour,
      time.minute,
    ).subtract(AppConfig.appUtcOffset);
  }

  static ScheduledSupplementNotification _buildNotification({
    required int id,
    required SupplementReminderMode mode,
    SupplementSlot? slot,
    required int weekdayMonday0,
    required String ymd,
    required ReminderTimeOfDay time,
    required bool repeatsWeekly,
    required String title,
    required String body,
    required String payload,
  }) {
    final dt = BizDate.parse(ymd);
    return ScheduledSupplementNotification(
      id: id,
      mode: mode,
      slot: slot,
      weekdayMonday0: weekdayMonday0,
      year: dt.year,
      month: dt.month,
      day: dt.day,
      hour: time.hour,
      minute: time.minute,
      repeatsWeekly: repeatsWeekly,
      title: title,
      body: body,
      payload: payload,
    );
  }
}
