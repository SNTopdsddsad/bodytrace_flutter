import 'dart:convert';

enum SupplementSlot {
  morningEmpty('morningEmpty', '晨起空腹'),
  breakfast('breakfast', '随早餐'),
  lunch('lunch', '随午餐'),
  dinner('dinner', '随晚餐'),
  workout('workout', '训练前后'),
  bedtime('bedtime', '睡前'),
  anytime('anytime', '随时');

  const SupplementSlot(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static SupplementSlot fromApi(String raw) {
    return SupplementSlot.values.firstWhere(
      (slot) => slot.apiValue == raw,
      orElse: () => SupplementSlot.anytime,
    );
  }
}

enum SupplementMode {
  scheduled('scheduled'),
  asNeeded('asNeeded');

  const SupplementMode(this.apiValue);
  final String apiValue;

  static SupplementMode fromApi(String raw) =>
      raw == 'asNeeded' ? SupplementMode.asNeeded : SupplementMode.scheduled;
}

class SupplementScheduleItem {
  const SupplementScheduleItem({
    required this.slot,
    required this.quantity,
  });

  final SupplementSlot slot;
  final double quantity;

  factory SupplementScheduleItem.fromJson(Map<String, dynamic> json) {
    return SupplementScheduleItem(
      slot: SupplementSlot.fromApi((json['slot'] ?? 'anytime').toString()),
      quantity: (json['quantity'] as num?)?.toDouble() ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'slot': slot.apiValue,
        'quantity': quantity,
      };
}

class SupplementItem {
  const SupplementItem({
    required this.id,
    required this.name,
    required this.defaultQuantity,
    required this.unit,
    required this.mode,
    required this.status,
    required this.schedule,
    this.spec,
    this.weekdays,
    this.note,
    this.startDate,
  });

  final String id;
  final String name;
  final double defaultQuantity;
  final String unit;
  final String? spec;
  final SupplementMode mode;
  final String status; // active | paused
  final List<SupplementScheduleItem> schedule;
  final List<int>? weekdays; // null => daily, 0=周一 .. 6=周日
  final String? note;
  final String? startDate;

  bool get isActive => status == 'active';

  bool isScheduledOnWeekday(int weekdayMonday0) {
    if (!isActive || mode != SupplementMode.scheduled) return false;
    final days = weekdays;
    if (days == null) return true;
    return days.contains(weekdayMonday0);
  }

  factory SupplementItem.fromJson(Map<String, dynamic> json) {
    return SupplementItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      defaultQuantity: (json['defaultQuantity'] as num?)?.toDouble() ?? 1,
      unit: (json['unit'] ?? '粒').toString(),
      spec: json['spec'] as String?,
      mode: SupplementMode.fromApi((json['mode'] ?? 'scheduled').toString()),
      status: (json['status'] ?? 'active').toString(),
      schedule: ((json['schedule'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SupplementScheduleItem.fromJson)
          .toList(),
      weekdays: (json['weekdays'] as List?)?.map((e) => (e as num).toInt()).toList(),
      note: json['note'] as String?,
      startDate: json['startDate'] as String?,
    );
  }
}

class SupplementIntake {
  const SupplementIntake({
    required this.id,
    required this.date,
    required this.slot,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.version,
    this.supplementId,
    this.takenTime,
    this.spec,
    this.note,
    this.isAdhoc = false,
  });

  final String id;
  final String? supplementId;
  final String date;
  final SupplementSlot slot;
  final String? takenTime;
  final String name;
  final double quantity;
  final String unit;
  final String? spec;
  final String? note;
  final bool isAdhoc;
  final int version;

  factory SupplementIntake.fromJson(Map<String, dynamic> json) {
    return SupplementIntake(
      id: (json['id'] ?? '').toString(),
      supplementId: json['supplementId'] as String?,
      date: (json['date'] ?? '').toString(),
      slot: SupplementSlot.fromApi((json['slot'] ?? 'anytime').toString()),
      takenTime: json['takenTime'] as String?,
      name: (json['name'] ?? '').toString(),
      quantity: (json['quantity'] as num?)?.toDouble() ?? 1,
      unit: (json['unit'] ?? '粒').toString(),
      spec: json['spec'] as String?,
      note: json['note'] as String?,
      isAdhoc: json['isAdhoc'] == true,
      version: (json['version'] as num?)?.toInt() ?? 1,
    );
  }
}

class SupplementCreatePayload {
  const SupplementCreatePayload({
    required this.name,
    required this.defaultQuantity,
    required this.unit,
    required this.mode,
    this.status = 'active',
    this.schedule = const [],
    this.weekdays,
    this.spec,
    this.note,
  });
  final String name, unit, status;
  final String? spec, note;
  final double defaultQuantity;
  final SupplementMode mode;
  final List<SupplementScheduleItem> schedule;
  final List<int>? weekdays;

  factory SupplementCreatePayload.fromItem(SupplementItem item) =>
      SupplementCreatePayload(
        name: item.name,
        defaultQuantity: item.defaultQuantity,
        unit: item.unit,
        mode: item.mode,
        status: item.status,
        spec: item.spec,
        note: item.note,
        schedule: item.schedule,
        weekdays: item.weekdays,
      );

  Map<String, dynamic> toJson({String? requestId}) {
    double quantity(double q) {
      if (!q.isFinite ||
          q < 0.01 ||
          q > 100 ||
          (q * 100 - (q * 100).round()).abs() > 1e-6) {
        throw const FormatException('份数须为 0.01–100，最多两位小数。');
      }
      return (q * 100).round() / 100;
    }

    String? shortText(String? raw, int max) {
      final value = raw?.trim() ?? '';
      if (value.length > max) throw FormatException('文字不能超过 $max 字。');
      return value.isEmpty ? null : value;
    }

    final title = shortText(name, 80), measure = shortText(unit, 16);
    if (title == null || measure == null) {
      throw const FormatException('请填写名称和单位。');
    }
    if (status != 'active' && status != 'paused') {
      throw const FormatException('补剂状态无效。');
    }
    final slots = <SupplementSlot, double>{};
    final days = <int>{};
    if (mode == SupplementMode.scheduled) {
      for (final entry in schedule) {
        slots.putIfAbsent(entry.slot, () => quantity(entry.quantity));
      }
      if (slots.isEmpty) throw const FormatException('常规计划至少需要一个时段。');
      days.addAll(weekdays ?? []);
      if (days.any((d) => d < 0 || d > 6)) throw const FormatException('星期无效。');
    }
    return {
      'requestId': ?requestId,
      'name': title,
      'defaultQuantity': quantity(defaultQuantity),
      'unit': measure,
      'spec': shortText(spec, 80),
      'mode': mode.apiValue,
      'status': status,
      'schedule': [
        for (final slot in SupplementSlot.values)
          if (slots.containsKey(slot))
            {'slot': slot.apiValue, 'quantity': slots[slot]},
      ],
      'weekdays': days.isEmpty || days.length == 7
          ? null
          : (days.toList()..sort()),
      'note': shortText(note, 200),
    };
  }

  Map<String, dynamic> changesFrom(SupplementCreatePayload original) {
    final before = original.toJson(), after = toJson();
    final changes = {
      for (final e in after.entries)
        if (jsonEncode(before[e.key]) != jsonEncode(e.value)) e.key: e.value,
    };
    if (changes['mode'] == SupplementMode.asNeeded.apiValue) {
      changes.addAll({'schedule': [], 'weekdays': null});
    }
    return changes;
  }
}

class SupplementRecentDay {
  const SupplementRecentDay({
    required this.date,
    required this.planned,
    required this.completed,
    required this.taken,
  });

  final String date;
  final int planned;
  final int completed;
  final int taken;

  bool get isFullyDone => planned > 0 && completed >= planned;
  bool get isPartial => completed > 0 && completed < planned;

  factory SupplementRecentDay.fromJson(Map<String, dynamic> json) {
    return SupplementRecentDay(
      date: (json['date'] ?? '').toString(),
      planned: (json['planned'] as num?)?.toInt() ?? 0,
      completed: (json['completed'] as num?)?.toInt() ?? 0,
      taken: (json['taken'] as num?)?.toInt() ?? 0,
    );
  }
}

class SupplementDashboard {
  const SupplementDashboard({
    required this.date,
    required this.today,
    required this.supplements,
    required this.intakes,
    required this.windowIntakes,
    required this.recentDays,
    this.timeZone = 'Asia/Shanghai',
  });

  final String date;
  final String today;
  final String timeZone;
  final List<SupplementItem> supplements;
  final List<SupplementIntake> intakes;
  final List<SupplementIntake> windowIntakes;
  final List<SupplementRecentDay> recentDays;

  factory SupplementDashboard.fromJson(Map<String, dynamic> json) {
    return SupplementDashboard(
      date: (json['date'] ?? '').toString(),
      today: (json['today'] ?? '').toString(),
      timeZone: (json['timeZone'] ?? 'Asia/Shanghai').toString(),
      supplements: ((json['supplements'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SupplementItem.fromJson)
          .toList(),
      intakes: ((json['intakes'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SupplementIntake.fromJson)
          .toList(),
      windowIntakes: ((json['windowIntakes'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SupplementIntake.fromJson)
          .toList(),
      recentDays: ((json['recentDays'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SupplementRecentDay.fromJson)
          .toList(),
    );
  }
}
