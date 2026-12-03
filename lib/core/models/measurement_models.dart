import '../theme/bodytrace_tokens.dart';

enum MeasurementKind {
  weight('weight', '体重', 'kg', AmbientWash.sage),
  bodyFat('bodyFat', '体脂率', '%', AmbientWash.peach),
  bloodPressure('bloodPressure', '血压', 'mmHg', AmbientWash.blue);

  const MeasurementKind(this.apiValue, this.label, this.unit, this.wash);

  final String apiValue;
  final String label;
  final String unit;
  final AmbientWash wash;

  static MeasurementKind fromApi(String raw) {
    return MeasurementKind.values.firstWhere(
      (k) => k.apiValue == raw,
      orElse: () => MeasurementKind.weight,
    );
  }
}

enum BpPeriod {
  morning('morning', '晨间'),
  evening('evening', '夜间');

  const BpPeriod(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static BpPeriod? fromApi(String? raw) {
    if (raw == null) return null;
    for (final value in BpPeriod.values) {
      if (value.apiValue == raw) return value;
    }
    return null;
  }
}

class MeasurementEntry {
  const MeasurementEntry({
    required this.id,
    required this.kind,
    required this.date,
    required this.version,
    this.time,
    this.timeZone = 'Asia/Shanghai',
    this.value,
    this.systolic,
    this.diastolic,
    this.period,
    this.note,
    this.createdAt,
  });

  final String id;
  final MeasurementKind kind;
  final String date;
  final String? time;
  final String timeZone;

  /// Decimal string with up to 2 decimal places (`"68.40"`), null for BP.
  final String? value;
  final int? systolic;
  final int? diastolic;
  final BpPeriod? period;
  final String? note;
  final int version;
  final String? createdAt;

  double? get numericValue => value == null ? null : double.tryParse(value!);

  String get displayPrimaryValue {
    if (kind == MeasurementKind.bloodPressure) {
      return '${systolic ?? '--'}/${diastolic ?? '--'}';
    }
    return value ?? '--';
  }

  factory MeasurementEntry.fromJson(Map<String, dynamic> json) {
    return MeasurementEntry(
      id: (json['id'] ?? '').toString(),
      kind: MeasurementKind.fromApi((json['kind'] ?? 'weight').toString()),
      date: (json['date'] ?? '').toString(),
      time: json['time'] as String?,
      timeZone: (json['timeZone'] ?? 'Asia/Shanghai').toString(),
      value: json['value']?.toString(),
      systolic: (json['systolic'] as num?)?.toInt(),
      diastolic: (json['diastolic'] as num?)?.toInt(),
      period: BpPeriod.fromApi(json['period'] as String?),
      note: json['note'] as String?,
      version: (json['version'] as num?)?.toInt() ?? 1,
      createdAt: json['createdAt'] as String?,
    );
  }
}

/// Strict payload builder matching `/api/v1/measurements` schema which rejects
/// unknown or mutually-exclusive keys (e.g., never sending `systolic` for weight).
class MeasurementWritePayload {
  const MeasurementWritePayload._({
    required this.kind,
    required this.date,
    this.time,
    this.value,
    this.systolic,
    this.diastolic,
    this.period,
    this.note,
  });

  factory MeasurementWritePayload.weight({
    required String date,
    required double kg,
    String? time,
    String? note,
  }) {
    return MeasurementWritePayload._(
      kind: MeasurementKind.weight,
      date: date,
      time: time,
      value: kg.toStringAsFixed(2),
      note: _cleanNote(note),
    );
  }

  factory MeasurementWritePayload.bodyFat({
    required String date,
    required double percent,
    String? time,
    String? note,
  }) {
    return MeasurementWritePayload._(
      kind: MeasurementKind.bodyFat,
      date: date,
      time: time,
      value: percent.toStringAsFixed(2),
      note: _cleanNote(note),
    );
  }

  factory MeasurementWritePayload.bloodPressure({
    required String date,
    required int systolic,
    required int diastolic,
    required BpPeriod period,
    String? time,
    String? note,
  }) {
    return MeasurementWritePayload._(
      kind: MeasurementKind.bloodPressure,
      date: date,
      time: time,
      systolic: systolic,
      diastolic: diastolic,
      period: period,
      note: _cleanNote(note),
    );
  }

  final MeasurementKind kind;
  final String date;
  final String? time;
  final String? value;
  final int? systolic;
  final int? diastolic;
  final BpPeriod? period;
  final String? note;

  Map<String, dynamic> toMeasurementJson() {
    final map = <String, dynamic>{
      'kind': kind.apiValue,
      'date': date,
      'time': time,
      'note': note,
    };
    if (kind == MeasurementKind.bloodPressure) {
      map['systolic'] = systolic;
      map['diastolic'] = diastolic;
      map['period'] = period?.apiValue;
    } else {
      map['value'] = value;
    }
    return map;
  }

  static String? _cleanNote(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

class MeasurementDashboard {
  const MeasurementDashboard({
    required this.range,
    required this.entries,
    required this.latestWeight,
    required this.latestBodyFat,
    required this.latestBloodPressure,
    required this.previousWeight,
    required this.previousBodyFat,
    required this.previousBloodPressure,
    required this.today,
    this.targetWeightKg,
    this.legacyWeightKg,
    this.timeZone = 'Asia/Shanghai',
  });

  final String range;
  final List<MeasurementEntry> entries;
  final MeasurementEntry? latestWeight;
  final MeasurementEntry? latestBodyFat;
  final MeasurementEntry? latestBloodPressure;
  final MeasurementEntry? previousWeight;
  final MeasurementEntry? previousBodyFat;
  final MeasurementEntry? previousBloodPressure;
  final double? targetWeightKg;
  final double? legacyWeightKg;
  final String today;
  final String timeZone;

  MeasurementEntry? latestFor(MeasurementKind kind) => switch (kind) {
        MeasurementKind.weight => latestWeight,
        MeasurementKind.bodyFat => latestBodyFat,
        MeasurementKind.bloodPressure => latestBloodPressure,
      };

  MeasurementEntry? previousFor(MeasurementKind kind) => switch (kind) {
        MeasurementKind.weight => previousWeight,
        MeasurementKind.bodyFat => previousBodyFat,
        MeasurementKind.bloodPressure => previousBloodPressure,
      };

  List<MeasurementEntry> entriesFor(MeasurementKind kind) =>
      entries.where((e) => e.kind == kind).toList();

  factory MeasurementDashboard.fromJson(Map<String, dynamic> json) {
    final latest = (json['latest'] as Map<String, dynamic>?) ?? const {};
    final previous = (json['previous'] as Map<String, dynamic>?) ?? const {};
    MeasurementEntry? parseMaybe(dynamic raw) =>
        raw is Map<String, dynamic> ? MeasurementEntry.fromJson(raw) : null;

    return MeasurementDashboard(
      range: (json['range'] ?? '30').toString(),
      entries: ((json['entries'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MeasurementEntry.fromJson)
          .toList(),
      latestWeight: parseMaybe(latest['weight']),
      latestBodyFat: parseMaybe(latest['bodyFat']),
      latestBloodPressure: parseMaybe(latest['bloodPressure']),
      previousWeight: parseMaybe(previous['weight']),
      previousBodyFat: parseMaybe(previous['bodyFat']),
      previousBloodPressure: parseMaybe(previous['bloodPressure']),
      targetWeightKg: (json['targetWeightKg'] as num?)?.toDouble(),
      legacyWeightKg: (json['legacyWeightKg'] as num?)?.toDouble(),
      today: (json['today'] ?? '').toString(),
      timeZone: (json['timeZone'] ?? 'Asia/Shanghai').toString(),
    );
  }
}
