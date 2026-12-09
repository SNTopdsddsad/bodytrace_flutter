import 'dart:convert';

import '../cache/local_snapshot_cache.dart';
import '../models/supplement_models.dart';

/// How local supplement reminders are scheduled on this device.
enum SupplementReminderMode {
  /// Single gentle evening digest covering all remaining active supplements
  /// planned for the day (default, minimal interruption).
  eveningDigest('eveningDigest', '晚间统一'),

  /// Separate reminders for each enabled circadian slot that has active
  /// scheduled supplements.
  bySlot('bySlot', '按昼夜时段');

  const SupplementReminderMode(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static SupplementReminderMode fromApi(String? raw) {
    return SupplementReminderMode.values.firstWhere(
      (mode) => mode.apiValue == raw,
      orElse: () => SupplementReminderMode.eveningDigest,
    );
  }
}

/// Device notification permission state as known to the reminder controller.
enum ReminderPermissionStatus {
  /// Not yet checked or never requested on this device.
  unknown,

  /// System allows delivering alert notifications.
  granted,

  /// User declined notifications or disabled them in system settings.
  denied,

  /// Current platform does not run native local notification scheduling here.
  unsupported,
}

/// Pure Dart hour/minute value in `Asia/Shanghai` (UTC+8).
class ReminderTimeOfDay {
  const ReminderTimeOfDay({required this.hour, required this.minute});

  final int hour;
  final int minute;

  int get totalMinutes => hour * 60 + minute;

  String get formatted =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  ReminderTimeOfDay normalized() =>
      ReminderTimeOfDay(hour: hour.clamp(0, 23), minute: minute.clamp(0, 59));

  Map<String, dynamic> toJson() => {'hour': hour, 'minute': minute};

  factory ReminderTimeOfDay.fromJson(
    Object? raw, {
    required ReminderTimeOfDay fallback,
  }) {
    if (raw is Map<String, dynamic>) {
      final h = (raw['hour'] as num?)?.toInt();
      final m = (raw['minute'] as num?)?.toInt();
      if (h != null && m != null) {
        return ReminderTimeOfDay(
          hour: h.clamp(0, 23),
          minute: m.clamp(0, 59),
        );
      }
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderTimeOfDay &&
      other.hour == hour &&
      other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() => formatted;
}

/// Per-slot toggle and clock time for [SupplementReminderMode.bySlot].
class SlotReminderConfig {
  const SlotReminderConfig({required this.enabled, required this.time});

  final bool enabled;
  final ReminderTimeOfDay time;

  SlotReminderConfig copyWith({bool? enabled, ReminderTimeOfDay? time}) {
    return SlotReminderConfig(
      enabled: enabled ?? this.enabled,
      time: time ?? this.time,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'time': time.toJson(),
  };

  factory SlotReminderConfig.fromJson(
    Object? raw, {
    required SlotReminderConfig fallback,
  }) {
    if (raw is Map<String, dynamic>) {
      return SlotReminderConfig(
        enabled: raw['enabled'] is bool
            ? raw['enabled'] as bool
            : fallback.enabled,
        time: ReminderTimeOfDay.fromJson(raw['time'], fallback: fallback.time),
      );
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) =>
      other is SlotReminderConfig &&
      other.enabled == enabled &&
      other.time == time;

  @override
  int get hashCode => Object.hash(enabled, time);
}

/// Default evening digest time (`21:00` Asia/Shanghai).
const ReminderTimeOfDay kDefaultEveningDigestTime = ReminderTimeOfDay(
  hour: 21,
  minute: 0,
);

/// Gentle preset clock times for all 7 circadian supplement slots (UTC+8).
const Map<SupplementSlot, ReminderTimeOfDay> kDefaultSlotReminderTimes = {
  SupplementSlot.morningEmpty: ReminderTimeOfDay(hour: 7, minute: 30),
  SupplementSlot.breakfast: ReminderTimeOfDay(hour: 8, minute: 30),
  SupplementSlot.lunch: ReminderTimeOfDay(hour: 12, minute: 30),
  SupplementSlot.dinner: ReminderTimeOfDay(hour: 18, minute: 30),
  SupplementSlot.workout: ReminderTimeOfDay(hour: 17, minute: 30),
  SupplementSlot.bedtime: ReminderTimeOfDay(hour: 22, minute: 30),
  SupplementSlot.anytime: ReminderTimeOfDay(hour: 15, minute: 0),
};

/// Routine slots eligible for automatic opt-in the first time a user switches
/// to [SupplementReminderMode.bySlot], provided they currently contain at least
/// one active scheduled supplement.
const Set<SupplementSlot> kAutoSeedEligibleSlots = {
  SupplementSlot.morningEmpty,
  SupplementSlot.breakfast,
  SupplementSlot.lunch,
  SupplementSlot.dinner,
  SupplementSlot.bedtime,
};

/// On-device, account-scoped supplement reminder preferences.
class SupplementReminderPreferences {
  SupplementReminderPreferences({
    required this.masterEnabled,
    required this.mode,
    required this.eveningTime,
    required this.bySlotInitialized,
    required Map<SupplementSlot, SlotReminderConfig> slots,
  }) : slots = Map<SupplementSlot, SlotReminderConfig>.unmodifiable({
         for (final slot in SupplementSlot.values)
           slot:
               slots[slot] ??
               SlotReminderConfig(
                 enabled: false,
                 time: kDefaultSlotReminderTimes[slot]!,
               ),
       });

  factory SupplementReminderPreferences.defaults() {
    return SupplementReminderPreferences(
      masterEnabled: false,
      mode: SupplementReminderMode.eveningDigest,
      eveningTime: kDefaultEveningDigestTime,
      bySlotInitialized: false,
      slots: {
        for (final slot in SupplementSlot.values)
          slot: SlotReminderConfig(
            enabled: false,
            time: kDefaultSlotReminderTimes[slot]!,
          ),
      },
    );
  }

  final bool masterEnabled;
  final SupplementReminderMode mode;
  final ReminderTimeOfDay eveningTime;
  final bool bySlotInitialized;
  final Map<SupplementSlot, SlotReminderConfig> slots;

  SlotReminderConfig configFor(SupplementSlot slot) =>
      slots[slot] ??
      SlotReminderConfig(
        enabled: false,
        time: kDefaultSlotReminderTimes[slot]!,
      );

  int get enabledSlotCount => slots.values.where((c) => c.enabled).length;

  /// Seeds [slots] once when entering [SupplementReminderMode.bySlot]: only
  /// routine slots in [kAutoSeedEligibleSlots] that currently have an active
  /// scheduled supplement are enabled, keeping empty/workout/anytime quiet.
  SupplementReminderPreferences seedBySlotIfNeeded(
    List<SupplementItem> supplements,
  ) {
    if (bySlotInitialized) return this;
    final activeSlots = <SupplementSlot>{};
    for (final item in supplements) {
      if (!item.isActive || item.mode != SupplementMode.scheduled) continue;
      for (final sc in item.schedule) {
        activeSlots.add(sc.slot);
      }
    }
    final nextSlots = <SupplementSlot, SlotReminderConfig>{
      for (final slot in SupplementSlot.values)
        slot: configFor(slot).copyWith(
          enabled:
              kAutoSeedEligibleSlots.contains(slot) &&
              activeSlots.contains(slot),
        ),
    };
    return copyWith(bySlotInitialized: true, slots: nextSlots);
  }

  SupplementReminderPreferences copyWith({
    bool? masterEnabled,
    SupplementReminderMode? mode,
    ReminderTimeOfDay? eveningTime,
    bool? bySlotInitialized,
    Map<SupplementSlot, SlotReminderConfig>? slots,
  }) {
    return SupplementReminderPreferences(
      masterEnabled: masterEnabled ?? this.masterEnabled,
      mode: mode ?? this.mode,
      eveningTime: eveningTime ?? this.eveningTime,
      bySlotInitialized: bySlotInitialized ?? this.bySlotInitialized,
      slots: slots ?? this.slots,
    );
  }

  SupplementReminderPreferences updateSlot(
    SupplementSlot slot,
    SlotReminderConfig Function(SlotReminderConfig current) update,
  ) {
    final next = Map<SupplementSlot, SlotReminderConfig>.of(slots);
    next[slot] = update(configFor(slot));
    return copyWith(bySlotInitialized: true, slots: next);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'masterEnabled': masterEnabled,
    'mode': mode.apiValue,
    'eveningTime': eveningTime.toJson(),
    'bySlotInitialized': bySlotInitialized,
    'slots': {
      for (final slot in SupplementSlot.values)
        slot.apiValue: configFor(slot).toJson(),
    },
  };

  String toJsonString() => jsonEncode(toJson());

  static SupplementReminderPreferences fromJsonString(String? raw) {
    final defaults = SupplementReminderPreferences.defaults();
    if (raw == null || raw.trim().isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return defaults;
      final rawSlots = decoded['slots'];
      final parsedSlots = <SupplementSlot, SlotReminderConfig>{};
      for (final slot in SupplementSlot.values) {
        final fallback = defaults.configFor(slot);
        parsedSlots[slot] = rawSlots is Map<String, dynamic>
            ? SlotReminderConfig.fromJson(
                rawSlots[slot.apiValue],
                fallback: fallback,
              )
            : fallback;
      }
      return SupplementReminderPreferences(
        masterEnabled: decoded['masterEnabled'] == true,
        mode: SupplementReminderMode.fromApi(decoded['mode'] as String?),
        eveningTime: ReminderTimeOfDay.fromJson(
          decoded['eveningTime'],
          fallback: kDefaultEveningDigestTime,
        ),
        bySlotInitialized: decoded['bySlotInitialized'] == true,
        slots: parsedSlots,
      );
    } catch (_) {
      return defaults;
    }
  }

  @override
  bool operator ==(Object other) {
    if (other is! SupplementReminderPreferences) return false;
    if (masterEnabled != other.masterEnabled ||
        mode != other.mode ||
        eveningTime != other.eveningTime ||
        bySlotInitialized != other.bySlotInitialized) {
      return false;
    }
    for (final slot in SupplementSlot.values) {
      if (configFor(slot) != other.configFor(slot)) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    masterEnabled,
    mode,
    eveningTime,
    bySlotInitialized,
    Object.hashAll([for (final slot in SupplementSlot.values) configFor(slot)]),
  );
}

/// Deterministic account-isolated preference storage scope.
String supplementReminderScopeId({
  required bool isDemo,
  required String baseUrl,
  required String? userId,
}) {
  if (isDemo) return 'demo';
  final uid = userId?.trim() ?? '';
  if (uid.isEmpty) return '';
  final origin = normalizeSnapshotOrigin(baseUrl);
  return sha256Hex('$origin|$uid').substring(0, 24);
}

/// SharedPreferences key for a given reminder account scope.
String supplementReminderStorageKey(String scopeId) =>
    'bodytrace.supplement_reminders.v1.$scopeId';

/// SharedPreferences key remembering whether permission was previously asked.
const String kReminderPermissionPromptedKey =
    'bodytrace.supplement_reminders.permission_prompted.v1';

/// A single local notification scheduled in `Asia/Shanghai` (UTC+8).
class ScheduledSupplementNotification {
  const ScheduledSupplementNotification({
    required this.id,
    required this.mode,
    required this.weekdayMonday0,
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.minute,
    this.second = 0,
    required this.repeatsWeekly,
    required this.title,
    required this.body,
    required this.payload,
    this.slot,
  });

  final int id;
  final SupplementReminderMode mode;
  final SupplementSlot? slot;

  /// `0 = Mon .. 6 = Sun`, or `-1` for an ad-hoc test notification.
  final int weekdayMonday0;

  /// Wall-clock date/time components in `Asia/Shanghai` (UTC+8).
  final int year;
  final int month;
  final int day;
  final int hour;
  final int minute;
  final int second;

  /// When `true`, schedules with `DateTimeComponents.dayOfWeekAndTime`.
  /// When `false`, schedules a one-shot trigger at the exact date/time.
  final bool repeatsWeekly;

  final String title;
  final String body;
  final String payload;

  /// Deterministic content signature used to skip redundant OS reschedules.
  String get signature =>
      '$id|${mode.apiValue}|${slot?.apiValue ?? ""}|$weekdayMonday0|'
      '$year-$month-$day $hour:$minute:$second|$repeatsWeekly|$title|$body|$payload';

  @override
  bool operator ==(Object other) =>
      other is ScheduledSupplementNotification && other.signature == signature;

  @override
  int get hashCode => signature.hashCode;

  @override
  String toString() =>
      'ScheduledSupplementNotification(id: $id, '
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')} '
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:${second.toString().padLeft(2, '0')}, '
      'repeat: $repeatsWeekly, title: $title)';
}

/// Parsed tap payload from a supplement local notification.
class SupplementReminderTapEvent {
  const SupplementReminderTapEvent({
    required this.id,
    this.mode,
    this.slot,
    this.isTest = false,
  });

  final int id;
  final SupplementReminderMode? mode;
  final SupplementSlot? slot;
  final bool isTest;
}

/// Encodes a minimal non-sensitive payload for notification tap routing.
String encodeSupplementReminderPayload({
  required SupplementReminderMode mode,
  SupplementSlot? slot,
  bool isTest = false,
}) {
  return jsonEncode({
    'type': 'supplement_reminder',
    'mode': mode.apiValue,
    if (slot != null) 'slot': slot.apiValue,
    if (isTest) 'test': true,
  });
}

/// Parses a tap payload created by [encodeSupplementReminderPayload].
({SupplementReminderMode mode, SupplementSlot? slot, bool isTest})?
tryParseSupplementReminderPayload(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['type'] != 'supplement_reminder') return null;
    final mode = SupplementReminderMode.fromApi(decoded['mode'] as String?);
    final rawSlot = decoded['slot'] as String?;
    final slot = rawSlot != null && rawSlot.isNotEmpty
        ? SupplementSlot.fromApi(rawSlot)
        : null;
    return (mode: mode, slot: slot, isTest: decoded['test'] == true);
  } catch (_) {
    return null;
  }
}
