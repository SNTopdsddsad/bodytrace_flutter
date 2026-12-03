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
