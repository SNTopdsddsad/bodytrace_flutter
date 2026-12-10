/// Step 10 · 每日热量收支计算器与确定性 UUID v5 身体指标幂等去重引擎。
///
/// 核心职责：
/// 1. 基于 `UserProfile`（身高、最新体重、性别，默认参考年龄 28 岁）按 Mifflin-St Jeor 公式
///    估算全天基础代谢（BMR），在当日进行中（`date == today`）取 `max(estimatedBmr, hkBasal)`，
///    消除午间 HealthKit 累计静息热量偏低或无 Apple Watch 用户的「假性热量盈余」；
/// 2. 在已完成历史日（`date < today`）优先信任 HealthKit 实测 `hkBasal`，缺失时回退估算 BMR；
/// 3. 为近 30 天 HealthKit 身体指标生成确定性 UUID v5 `requestId`，并过滤已落库或已忽略样本。
library;

import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../models/measurement_models.dart';
import '../models/profile_models.dart';
import 'health_models.dart';

/// 每日热量差计算与身体指标导入去重纯函数工具集。
abstract final class CalorieBalanceCalculator {
  /// 个人档案未采集年龄字段时的标准青年参考年龄（28 岁）。
  static const int defaultReferenceAge = 28;

  static const Uuid _uuid = Uuid();

  /// 按 Mifflin-St Jeor 公式估算全天基础代谢（kcal/day）：
  /// - 男性：`10 * w + 6.25 * h - 5 * age + 5`
  /// - 女性：`10 * w + 6.25 * h - 5 * age - 161`
  /// - 其他或未填写性别：取男女常数中值 `- 78`
  ///
  /// 当身高或有效体重（`latestWeightKg ?? profile.weightKg`）缺失时返回 `null`。
  static int? estimateFullDayBmr(
    UserProfile profile, {
    double? latestWeightKg,
    int referenceAge = defaultReferenceAge,
  }) {
    final height = profile.heightCm;
    final weight = latestWeightKg ?? profile.weightKg;
    if (height == null ||
        weight == null ||
        !height.isFinite ||
        !weight.isFinite ||
        height <= 0 ||
        weight <= 0) {
      return null;
    }

    final genderOffset = switch (profile.gender) {
      'male' => 5.0,
      'female' => -161.0,
      _ => -78.0,
    };
    final raw = 10.0 * weight + 6.25 * height - 5.0 * referenceAge + genderOffset;
    final rounded = raw.round();
    return rounded > 0 ? rounded : null;
  }

  /// 计算指定业务日 [date]（对比当前上海业务今日 [today]）的热量差汇总。
  ///
  /// - **进行中今日（`date >= today`）**：`basal = max(estimatedBmr ?? 0, hkBasal.round())`，
  ///   既防止中午前实测累计静息热量仅几百千卡引发误报「热量盈余」，也支持仅用 iPhone 计步的用户；
  /// - **已完成往日（`date < today`）**：当 `hkBasal > 0` 时优先使用 `hkBasal.round()`，
  ///   否则回退至 `estimatedBmr ?? 0`；
  /// - `calorieBalanceKcal = consumedKcal.round() - totalBurnedKcal`（负数为缺口，正数为盈余）。
  static CalorieBalanceSummary calculate({
    required String date,
    required String today,
    required num consumedKcal,
    required HealthDailyActivity activity,
    required UserProfile profile,
    double? latestWeightKg,
  }) {
    final estimatedBmr = estimateFullDayBmr(
      profile,
      latestWeightKg: latestWeightKg,
    );
    final rawBasal =
        activity.basalEnergyKcal.isFinite && activity.basalEnergyKcal > 0
        ? activity.basalEnergyKcal
        : 0.0;
    final rawActive =
        activity.activeEnergyKcal.isFinite && activity.activeEnergyKcal > 0
        ? activity.activeEnergyKcal
        : 0.0;
    final hkBasalRounded = rawBasal.round();
    final hkActiveRounded = rawActive.round();

    final bool isTodayOrNewer = date.compareTo(today) >= 0;
    final int basal;
    final bool usesEstimatedBmr;

    if (isTodayOrNewer) {
      final est = estimatedBmr ?? 0;
      if (est > 0 && est >= hkBasalRounded) {
        basal = est;
        usesEstimatedBmr = est > hkBasalRounded || hkBasalRounded == 0;
      } else {
        basal = math.max(est, hkBasalRounded);
        usesEstimatedBmr = false;
      }
    } else {
      if (rawBasal > 0 && hkBasalRounded > 0) {
        basal = hkBasalRounded;
        usesEstimatedBmr = false;
      } else {
        basal = estimatedBmr ?? 0;
        usesEstimatedBmr = basal > 0;
      }
    }

    final totalBurned = basal + hkActiveRounded;
    final consumed = consumedKcal.isFinite && consumedKcal > 0
        ? consumedKcal.round()
        : 0;
    final balance = consumed - totalBurned;

    return CalorieBalanceSummary(
      date: date,
      consumedKcal: consumed,
      basalKcal: basal,
      activeKcal: hkActiveRounded,
      totalBurnedKcal: totalBurned,
      calorieBalanceKcal: balance,
      steps: activity.steps > 0 ? activity.steps : 0,
      usesEstimatedBmr: usesEstimatedBmr,
      workouts: List<HealthWorkoutItem>.unmodifiable(activity.workouts),
    );
  }

  /// 为单条 HealthKit 身体指标样本计算跨会话稳定的确定性 UUID v5 `requestId`。
  static String buildImportRequestId({
    required String userId,
    required HealthMeasurementSample sample,
  }) {
    final norm = sample.normalized();
    final cleanUser = userId.trim().isEmpty ? 'anonymous' : userId.trim();
    final sampleKey = norm.uuid.isNotEmpty
        ? norm.uuid
        : '${norm.date}|${norm.time ?? ''}|${norm.dedupeValue}';
    final seed = 'bodytrace-health|$cleanUser|${norm.kind.apiValue}|$sampleKey';
    return _uuid.v5(Namespace.url.value, seed);
  }

  /// 判断单条归一化 HealthKit 样本是否与已有 `MeasurementEntry` 语义重复：
  /// - 体重 / 体脂率：同 `kind` + 同 `date` + 数值绝对误差 `<= 0.05`（含浮点容差 `1e-6`）；
  /// - 血压：同 `kind` + 同 `date` + 相同 `systolic` / `diastolic` / `period`。
  static bool matchesExistingMeasurement(
    HealthMeasurementSample sample,
    MeasurementEntry entry,
  ) {
    if (sample.kind != entry.kind || sample.date != entry.date) {
      return false;
    }
    if (sample.kind == MeasurementKind.bloodPressure) {
      final samplePeriod =
          sample.period ?? deriveBpPeriodFromShanghaiTime(sample.time);
      return sample.systolic != null &&
          sample.diastolic != null &&
          entry.systolic == sample.systolic &&
          entry.diastolic == sample.diastolic &&
          entry.period == samplePeriod;
    }
    final sampleVal = sample.value;
    final entryVal = entry.numericValue;
    if (sampleVal == null || entryVal == null) return false;
    return (sampleVal - entryVal).abs() <= 0.050001;
  }

  /// 判断两条归一化 HealthKit 样本在同批次内是否属于重复记录（防止智能秤连写两条完全相同读数）。
  static bool _matchesPeerSample(
    HealthMeasurementSample a,
    HealthMeasurementSample b,
  ) {
    if (a.kind != b.kind || a.date != b.date) return false;
    if (a.uuid.isNotEmpty && a.uuid == b.uuid) return true;
    if (a.kind == MeasurementKind.bloodPressure) {
      return a.systolic == b.systolic &&
          a.diastolic == b.diastolic &&
          a.period == b.period;
    }
    final av = a.value;
    final bv = b.value;
    if (av == null || bv == null) return false;
    return (av - bv).abs() <= 0.050001;
  }

  /// 将归一化样本转换为符合 `/api/v1/measurements` 字段互斥协议的写入载荷。
  static MeasurementWritePayload? toWritePayload(
    HealthMeasurementSample rawSample,
  ) {
    final sample = rawSample.normalized();
    if (!sample.isValid) return null;
    final note = _buildSourceNote(sample.sourceName);
    return switch (sample.kind) {
      MeasurementKind.weight => MeasurementWritePayload.weight(
        date: sample.date,
        kg: sample.value!,
        time: sample.time,
        note: note,
      ),
      MeasurementKind.bodyFat => MeasurementWritePayload.bodyFat(
        date: sample.date,
        percent: sample.value!,
        time: sample.time,
        note: note,
      ),
      MeasurementKind.bloodPressure => MeasurementWritePayload.bloodPressure(
        date: sample.date,
        systolic: sample.systolic!,
        diastolic: sample.diastolic!,
        period: sample.period ?? deriveBpPeriodFromShanghaiTime(sample.time),
        time: sample.time,
        note: note,
      ),
    };
  }

  static String _buildSourceNote(String sourceName) {
    final trimmed = sourceName.trim();
    final label = trimmed.isEmpty ? 'Apple 健康' : trimmed;
    final text = '同步自 $label';
    return text.length <= 80 ? text : text.substring(0, 80);
  }

  /// 从原始 HealthKit 样本列表构建待导入候选列表（按日期与时间降序排列）。
  ///
  /// 自动剔除：
  /// 1. 未来业务日期或超出合法区间的异常样本；
  /// 2. 已存在于 `MeasurementDashboard`（含 `entries` 与 `latest*`/`previous*` 锚点）的记录；
  /// 3. 已记录在 [importedKeys] 或用户已忽略在 [dismissedKeys] 中的样本；
  /// 4. 同批次 HealthKit 内部同日同值的重复测量读数。
  static List<HealthMeasurementCandidate> buildImportCandidates({
    required List<HealthMeasurementSample> samples,
    required String userId,
    required String today,
    MeasurementDashboard? dashboard,
    Set<String> importedKeys = const <String>{},
    Set<String> dismissedKeys = const <String>{},
  }) {
    if (samples.isEmpty) return const <HealthMeasurementCandidate>[];

    final existingPool = <MeasurementEntry>[
      if (dashboard != null) ...[
        ...dashboard.entries,
        ?dashboard.latestWeight,
        ?dashboard.previousWeight,
        ?dashboard.latestBodyFat,
        ?dashboard.previousBodyFat,
        ?dashboard.latestBloodPressure,
        ?dashboard.previousBloodPressure,
      ],
    ];

    // 先做归一化、有效性与非未来日期过滤，并按日期/时间降序排序，保证去重保留最新时间戳样本。
    final normalizedValid = <HealthMeasurementSample>[];
    for (final raw in samples) {
      final norm = raw.normalized();
      if (!norm.isValid) continue;
      if (today.isNotEmpty &&
          BizDate.isFuture(norm.date, referenceToday: today)) {
        continue;
      }
      normalizedValid.add(norm);
    }
    normalizedValid.sort((a, b) {
      final d = b.date.compareTo(a.date);
      if (d != 0) return d;
      return (b.time ?? '').compareTo(a.time ?? '');
    });

    final acceptedSamples = <HealthMeasurementSample>[];
    final candidates = <HealthMeasurementCandidate>[];
    final seenRequestIds = <String>{};

    for (final sample in normalizedValid) {
      final requestId = buildImportRequestId(userId: userId, sample: sample);
      if (!seenRequestIds.add(requestId)) continue;
      if (importedKeys.contains(requestId) ||
          (sample.uuid.isNotEmpty && importedKeys.contains(sample.uuid))) {
        continue;
      }
      if (dismissedKeys.contains(requestId) ||
          (sample.uuid.isNotEmpty && dismissedKeys.contains(sample.uuid))) {
        continue;
      }
      if (existingPool.any((entry) => matchesExistingMeasurement(sample, entry))) {
        continue;
      }
      if (acceptedSamples.any((peer) => _matchesPeerSample(sample, peer))) {
        continue;
      }
      final payload = toWritePayload(sample);
      if (payload == null) continue;

      acceptedSamples.add(sample);
      candidates.add(
        HealthMeasurementCandidate(
          sample: sample,
          requestId: requestId,
          payload: payload,
        ),
      );
    }

    return List<HealthMeasurementCandidate>.unmodifiable(candidates);
  }
}
