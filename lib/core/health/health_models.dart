/// Step 10 · Apple HealthKit 只读健康同步领域模型定义。
///
/// 统一承载平台可用性、单日活动与运动消耗（步数、静息/动态千卡、训练记录）、
/// 每日热量差汇总（供 `BodyScreen` 与 iOS WidgetKit 桌面小组件共享），
/// 以及待用户预览确认的幂等身体指标导入候选。
library;

import 'package:flutter/foundation.dart' show listEquals;

import '../models/measurement_models.dart';

/// 原生健康数据通道（iOS HealthKit / Android 优雅降级）可用性状态。
class HealthAvailability {
  const HealthAvailability({
    required this.supported,
    required this.platform,
    this.reason,
  });

  /// 当前设备是否支持原生只读健康数据接入（iPhone HealthKit 为 `true`，国产无 GMS Android 为 `false`）。
  final bool supported;

  /// 运行平台标识（如 `'ios'`、`'android'`、`'unsupported'`）。
  final String platform;

  /// 不可用时的可选内部诊断原因。
  final String? reason;

  /// 默认不支持态常量（用于 Web、桌面端或通道未注册场景兜底）。
  static const HealthAvailability unsupported = HealthAvailability(
    supported: false,
    platform: 'unsupported',
    reason: 'unavailable',
  );

  /// 从原生 `MethodChannel` 返回字典解析可用性快照。
  factory HealthAvailability.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return unsupported;
    return HealthAvailability(
      supported: map['supported'] == true,
      platform: (map['platform']?.toString() ?? 'unknown').trim(),
      reason: map['reason']?.toString(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HealthAvailability &&
          supported == other.supported &&
          platform == other.platform &&
          reason == other.reason;

  @override
  int get hashCode => Object.hash(supported, platform, reason);
}

/// 从 HealthKit `HKWorkout` 读取的单次运动训练摘要条目。
class HealthWorkoutItem {
  const HealthWorkoutItem({
    required this.uuid,
    required this.activityType,
    required this.label,
    required this.durationMinutes,
    required this.energyKcal,
    this.startTime,
  });

  /// HealthKit 样本唯一 UUID。
  final String uuid;

  /// 原生运动类型机器标识（如 `'traditionalStrengthTraining'`、`'running'`）。
  final String activityType;

  /// 面向用户展示的中文友好运动名称（如 `'力量训练'`、`'跑步'`、`'骑行'`）。
  final String label;

  /// 四舍五入后的运动持续时长（分钟）。
  final int durationMinutes;

  /// 本次训练消耗动态热量（千卡）。
  final double energyKcal;

  /// `Asia/Shanghai` 业务时区下的开始时间（`HH:mm`）。
  final String? startTime;

  /// 生成卡片内单行紧凑运动芯片文案（例如 `'力量训练 52 分钟 · 245 kcal'`）。
  String get chipText {
    final kcal = energyKcal.isFinite && energyKcal > 0 ? energyKcal.round() : 0;
    if (durationMinutes > 0 && kcal > 0) {
      return '$label $durationMinutes 分钟 · $kcal kcal';
    }
    if (durationMinutes > 0) return '$label $durationMinutes 分钟';
    if (kcal > 0) return '$label · $kcal kcal';
    return label;
  }

  /// 从原生字典解析单条运动记录。
  factory HealthWorkoutItem.fromMap(Map<Object?, Object?> map) {
    final rawLabel = (map['label']?.toString() ?? '').trim();
    final rawStart = (map['startTime']?.toString() ?? '').trim();
    final dur = (map['durationMinutes'] as num?)?.round() ?? 0;
    final kcal = (map['energyKcal'] as num?)?.toDouble() ?? 0.0;
    return HealthWorkoutItem(
      uuid: (map['uuid']?.toString() ?? '').trim(),
      activityType: (map['activityType']?.toString() ?? 'other').trim(),
      label: rawLabel.isEmpty ? '体能训练' : rawLabel,
      durationMinutes: dur < 0 ? 0 : dur,
      energyKcal: kcal.isFinite && kcal > 0 ? kcal : 0.0,
      startTime: rawStart.isEmpty ? null : rawStart,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HealthWorkoutItem &&
          uuid == other.uuid &&
          activityType == other.activityType &&
          label == other.label &&
          durationMinutes == other.durationMinutes &&
          energyKcal == other.energyKcal &&
          startTime == other.startTime;

  @override
  int get hashCode => Object.hash(
    uuid, activityType, label, durationMinutes, energyKcal, startTime,
  );
}

/// 指定 `Asia/Shanghai` 业务自然日的 HealthKit 累计活动与能量消耗原始读数。
class HealthDailyActivity {
  const HealthDailyActivity({
    required this.date,
    required this.activeEnergyKcal,
    required this.basalEnergyKcal,
    required this.steps,
    this.workouts = const <HealthWorkoutItem>[],
  });

  /// `Asia/Shanghai` 业务日期（`YYYY-MM-DD`）。
  final String date;

  /// 当日累计动态活动消耗热量（千卡，已由原生 `HKStatisticsQuery(.cumulativeSum)` 去重）。
  final double activeEnergyKcal;

  /// 当日累计静息/基础消耗热量（千卡）。
  final double basalEnergyKcal;

  /// 当日累计步数（已去重）。
  final int steps;

  /// 当日关联的训练记录列表。
  final List<HealthWorkoutItem> workouts;

  /// 构建指定业务日期的空白活动快照。
  factory HealthDailyActivity.empty(String date) => HealthDailyActivity(
    date: date,
    activeEnergyKcal: 0,
    basalEnergyKcal: 0,
    steps: 0,
    workouts: const <HealthWorkoutItem>[],
  );

  /// 判断原生返回的活动读数是否全空。
  bool get isEmpty =>
      activeEnergyKcal <= 0 &&
      basalEnergyKcal <= 0 &&
      steps <= 0 &&
      workouts.isEmpty;

  /// 从原生字典解析单日活动汇总。
  factory HealthDailyActivity.fromMap(
    Map<Object?, Object?>? map, {
    required String fallbackDate,
  }) {
    if (map == null) return HealthDailyActivity.empty(fallbackDate);
    final rawDate = (map['date']?.toString() ?? '').trim();
    final active = (map['activeEnergyKcal'] as num?)?.toDouble() ?? 0.0;
    final basal = (map['basalEnergyKcal'] as num?)?.toDouble() ?? 0.0;
    final rawSteps = (map['steps'] as num?)?.round() ?? 0;
    final rawWorkouts = (map['workouts'] as List?) ?? const <Object?>[];
    final parsedWorkouts = <HealthWorkoutItem>[
      for (final item in rawWorkouts)
        if (item is Map) HealthWorkoutItem.fromMap(item),
    ];
    return HealthDailyActivity(
      date: rawDate.isEmpty ? fallbackDate : rawDate,
      activeEnergyKcal: active.isFinite && active > 0 ? active : 0.0,
      basalEnergyKcal: basal.isFinite && basal > 0 ? basal : 0.0,
      steps: rawSteps > 0 ? rawSteps : 0,
      workouts: List<HealthWorkoutItem>.unmodifiable(parsedWorkouts),
    );
  }
}

/// 每日热量收支状态语义档位（严格避免使用刺眼红色传达盈余焦虑）。
enum CalorieBalanceTone {
  /// 热量缺口（`< -50 kcal`），鼠尾草绿胶囊。
  deficit,

  /// 热量平衡（`-50 .. 50 kcal`），中性暖灰胶囊。
  balanced,

  /// 热量盈余（`> 50 kcal`），柔和暖蜜金/蜜桃胶囊。
  surplus,
}

/// 面向 `BodyScreen` 与 iOS WidgetKit 小组件的每日热量收支汇总模型。
class CalorieBalanceSummary {
  const CalorieBalanceSummary({
    required this.date,
    required this.consumedKcal,
    required this.basalKcal,
    required this.activeKcal,
    required this.totalBurnedKcal,
    required this.calorieBalanceKcal,
    required this.steps,
    required this.usesEstimatedBmr,
    required this.workouts,
  });

  /// `Asia/Shanghai` 业务日期（`YYYY-MM-DD`）。
  final String date;

  /// 当日饮食已摄入热量（kcal）。
  final int consumedKcal;

  /// 当日计入的基础代谢热量（kcal）。
  final int basalKcal;

  /// 当日动态活动消耗热量（kcal）。
  final int activeKcal;

  /// 当日总消耗热量（`basalKcal + activeKcal`）。
  final int totalBurnedKcal;

  /// 每日热量差（`consumedKcal - totalBurnedKcal`；负数为热量缺口，正数为热量盈余）。
  final int calorieBalanceKcal;

  /// 当日累计步数。
  final int steps;

  /// 基础代谢是否采用了个人档案 Mifflin-St Jeor 全天估算值。
  final bool usesEstimatedBmr;

  /// 当日运动训练列表。
  final List<HealthWorkoutItem> workouts;

  /// 是否已具备任一有效消耗或活动读数。
  bool get hasActivityData =>
      basalKcal > 0 || activeKcal > 0 || steps > 0 || workouts.isNotEmpty;

  /// 根据 `±50 kcal` 缓冲带判定热量收支语义档位。
  CalorieBalanceTone get tone {
    if (calorieBalanceKcal < -50) return CalorieBalanceTone.deficit;
    if (calorieBalanceKcal > 50) return CalorieBalanceTone.surplus;
    return CalorieBalanceTone.balanced;
  }

  /// 对应热量收支档位的温和中文短标签。
  String get statusLabel => switch (tone) {
    CalorieBalanceTone.deficit => '热量缺口',
    CalorieBalanceTone.balanced => '热量平衡',
    CalorieBalanceTone.surplus => '热量盈余',
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CalorieBalanceSummary &&
          date == other.date &&
          consumedKcal == other.consumedKcal &&
          basalKcal == other.basalKcal &&
          activeKcal == other.activeKcal &&
          totalBurnedKcal == other.totalBurnedKcal &&
          calorieBalanceKcal == other.calorieBalanceKcal &&
          steps == other.steps &&
          usesEstimatedBmr == other.usesEstimatedBmr &&
          listEquals(workouts, other.workouts);

  @override
  int get hashCode => Object.hash(
    date, consumedKcal, basalKcal, activeKcal, totalBurnedKcal,
    calorieBalanceKcal, steps, usesEstimatedBmr, Object.hashAll(workouts),
  );
}

/// 将 HealthKit 体脂比例（`0.0..1.0` 或百分数）统一归一化为百分数（如 `0.182 -> 18.2`）。
double normalizeHealthBodyFatPercent(double raw) {
  final scaled = (raw > 0 && raw <= 1.0) ? raw * 100.0 : raw;
  return double.parse(scaled.toStringAsFixed(2));
}

/// 根据 `Asia/Shanghai` 测量时间（`HH:mm`）推导血压晨/夜时段：`< 12:00` 为晨间，`>= 12:00` 为夜间。
BpPeriod deriveBpPeriodFromShanghaiTime(String? hhmm) {
  final trimmed = hhmm?.trim() ?? '';
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(trimmed);
  if (match == null) return BpPeriod.morning;
  final hour = int.tryParse(match.group(1)!);
  if (hour == null || hour < 0 || hour > 23) return BpPeriod.morning;
  return hour < 12 ? BpPeriod.morning : BpPeriod.evening;
}

/// 从 HealthKit 读取的单条原始身体指标样本（体重 / 体脂率 / 血压）。
class HealthMeasurementSample {
  const HealthMeasurementSample({
    required this.uuid,
    required this.kind,
    required this.date,
    this.time,
    this.value,
    this.systolic,
    this.diastolic,
    this.period,
    this.sourceName = 'Apple 健康',
  });

  final String uuid;
  final MeasurementKind kind;
  final String date;
  final String? time;
  final double? value;
  final int? systolic;
  final int? diastolic;
  final BpPeriod? period;
  final String sourceName;

  /// 生成归一化副本：确保体脂 `0.182 -> 18.2%`、血压缺失 `period` 时按上海时间 `<12:00` 晨/夜配对。
  HealthMeasurementSample normalized() {
    final cleanTime = (time != null &&
            time!.trim().isNotEmpty &&
            MeasurementWritePayload.isValidOptionalTime(time!))
        ? time!.trim()
        : null;
    final cleanSource = sourceName.trim().isEmpty ? 'Apple 健康' : sourceName.trim();
    if (kind == MeasurementKind.bloodPressure) {
      return HealthMeasurementSample(
        uuid: uuid.trim(),
        kind: kind,
        date: date.trim(),
        time: cleanTime,
        systolic: systolic,
        diastolic: diastolic,
        period: period ?? deriveBpPeriodFromShanghaiTime(cleanTime),
        sourceName: cleanSource,
      );
    }
    final normalizedVal = value == null
        ? null
        : (kind == MeasurementKind.bodyFat
              ? normalizeHealthBodyFatPercent(value!)
              : double.parse(value!.toStringAsFixed(2)));
    return HealthMeasurementSample(
      uuid: uuid.trim(),
      kind: kind,
      date: date.trim(),
      time: cleanTime,
      value: normalizedVal,
      sourceName: cleanSource,
    );
  }

  /// 用于 UUID v5 无原生 UUID 兜底拼接的规范数值摘要。
  String get dedupeValue {
    if (kind == MeasurementKind.bloodPressure) {
      final p = period ?? deriveBpPeriodFromShanghaiTime(time);
      return '${systolic ?? 0}/${diastolic ?? 0}/${p.apiValue}';
    }
    final v = value == null
        ? null
        : (kind == MeasurementKind.bodyFat
              ? normalizeHealthBodyFatPercent(value!)
              : value!);
    return v?.toStringAsFixed(2) ?? '';
  }

  /// 从原生 `readRecentMeasurements` 返回字典解析并完成数值/时段归一化。
  static HealthMeasurementSample? tryFromMap(Map<Object?, Object?> map) {
    final rawKind = (map['kind']?.toString() ?? '').trim();
    if (rawKind != 'weight' && rawKind != 'bodyFat' && rawKind != 'bloodPressure') {
      return null;
    }
    final date = (map['date']?.toString() ?? '').trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) return null;
    final rawSource = (map['sourceName']?.toString() ?? '').trim();
    final sample = HealthMeasurementSample(
      uuid: (map['uuid']?.toString() ?? '').trim(),
      kind: MeasurementKind.fromApi(rawKind),
      date: date,
      time: map['time']?.toString(),
      value: (map['value'] as num?)?.toDouble(),
      systolic: (map['systolic'] as num?)?.round(),
      diastolic: (map['diastolic'] as num?)?.round(),
      period: BpPeriod.fromApi(map['period']?.toString()),
      sourceName: rawSource.isEmpty ? 'Apple 健康' : rawSource,
    ).normalized();
    return sample.isValid ? sample : null;
  }

  /// 校验样本数值是否符合 BodyTrace 后端身体指标合法区间。
  bool get isValid {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) return false;
    if (kind == MeasurementKind.weight) {
      final v = value;
      return v != null && v.isFinite && v > 0 && v <= 500.0;
    }
    if (kind == MeasurementKind.bodyFat) {
      final v = value;
      return v != null && v.isFinite && v >= 1.0 && v <= 75.0;
    }
    final sys = systolic;
    final dia = diastolic;
    return sys != null &&
        dia != null &&
        dia >= 1 &&
        sys <= 400 &&
        sys > dia &&
        period != null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HealthMeasurementSample &&
          uuid == other.uuid &&
          kind == other.kind &&
          date == other.date &&
          time == other.time &&
          value == other.value &&
          systolic == other.systolic &&
          diastolic == other.diastolic &&
          period == other.period &&
          sourceName == other.sourceName;

  @override
  int get hashCode => Object.hash(
    uuid, kind, date, time, value, systolic, diastolic, period, sourceName,
  );
}

/// 经过去重筛选与确定性 UUID v5 签名、待用户确认导入的身体指标候选条目。
class HealthMeasurementCandidate {
  const HealthMeasurementCandidate({
    required this.sample,
    required this.requestId,
    required this.payload,
  });

  final HealthMeasurementSample sample;
  final String requestId;
  final MeasurementWritePayload payload;

  String get uuid => sample.uuid;
  MeasurementKind get kind => sample.kind;
  String get date => sample.date;
  String? get time => sample.time;
  double? get value => sample.value;
  int? get systolic => sample.systolic;
  int? get diastolic => sample.diastolic;
  BpPeriod? get period => sample.period;
  String get sourceName => sample.sourceName;

  /// 预览弹层展示的格式化主读数文案（如 `'68.40 kg'`、`'18.2%'`、`'118/76 mmHg · 晨间'`）。
  String get displayValue {
    if (kind == MeasurementKind.bloodPressure) {
      final periodText = period == null ? '' : ' · ${period!.label}';
      return '${systolic ?? '--'}/${diastolic ?? '--'} mmHg$periodText';
    }
    if (kind == MeasurementKind.bodyFat) {
      final v = value;
      return v == null ? '--%' : '${MeasurementEntry.formatBodyFatValue(v)}%';
    }
    return '${value?.toStringAsFixed(2) ?? '--'} kg';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HealthMeasurementCandidate &&
          requestId == other.requestId &&
          sample == other.sample;

  @override
  int get hashCode => Object.hash(requestId, sample);
}
