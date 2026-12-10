/// iOS WidgetKit 桌面与锁屏小组件脱敏快照数据模型与「仅今日」聚合计算器。
///
/// 严格对齐 SwiftUI `BodyTraceWidgetExtension` 的 `BodyTraceWidgetSnapshot`（`bodytrace.widget.snapshot.v1`）：
/// 1. **隐私脱敏铁律**：序列化 JSON 仅包含可展示的非敏感数值摘要与极短补剂时段提示，
///    绝不携带鉴权 Token、AI API Key、用户 ID、手机号、邮箱或服务端地址；
/// 2. **仅今日准确性保护**：当用户在应用内临时翻阅历史日期（`selectedDate != today`）时，
///    小组件始终锁定保留今日（`today`）饮食摄入与补剂打卡缓存，同时实时响应目标、体重与热量差更新。
library;

import 'dart:convert';

import '../config/app_config.dart';
import '../health/health_models.dart';
import '../models/meal_models.dart';
import '../models/profile_models.dart';
import '../models/supplement_models.dart';

/// 补剂短提示脱敏正则：剔除潜在混入自定义名称中的邮箱、手机号、密钥或长令牌。
final RegExp _emailPattern = RegExp(
  r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
);
final RegExp _secretTokenPattern = RegExp(
  r'(\bsk-[A-Za-z0-9_-]{6,}\b|\bBearer\s+\S+|[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})',
  caseSensitive: false,
);
final RegExp _phonePattern = RegExp(
  r'(?<!\d)(?:\+?86[- ]?)?1[3-9]\d{9}(?!\d)',
);
final RegExp _whitespacePattern = RegExp(r'\s+');

/// 对小组件展示的单个补剂名称执行隐私擦除与长度裁剪。
String sanitizeWidgetSupplementName(String raw, {int maxRunes = 16}) {
  var cleaned = raw
      .replaceAll(_emailPattern, '')
      .replaceAll(_secretTokenPattern, '')
      .replaceAll(_phonePattern, '')
      .replaceAll(_whitespacePattern, ' ')
      .trim();
  if (cleaned.isEmpty) return '常规补剂';
  final runes = cleaned.runes.toList();
  if (runes.length <= maxRunes) return cleaned;
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}

/// 对写入 App Group JSON 的完整 `nextSupplementHint` 再次执行兜底隐私擦除与长度上限保护。
String sanitizeWidgetSupplementHint(String raw, {int maxRunes = 28}) {
  final cleaned = raw
      .replaceAll(_emailPattern, '')
      .replaceAll(_secretTokenPattern, '')
      .replaceAll(_phonePattern, '')
      .replaceAll(_whitespacePattern, ' ')
      .trim();
  if (cleaned.isEmpty) return '';
  final runes = cleaned.runes.toList();
  if (runes.length <= maxRunes) return cleaned;
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}

/// 今日常规排期补剂打卡统计与下一待服提示快照。
class TodaySupplementProgress {
  const TodaySupplementProgress({
    required this.done,
    required this.planned,
    required this.nextHint,
  });

  /// 今日已完成的排期补剂项次数。
  final int done;

  /// 今日应服用的排期补剂总项次数。
  final int planned;

  /// 桌面小组件副标提示（如 `'睡前 · 甘氨酸镁'`、`'今日计划已全部完成'` 或无计划时的 `''`）。
  final String nextHint;

  /// 按 `Asia/Shanghai` 今日业务日期与昼夜节律时段顺序推导补剂完成进度与下一待服提示。
  static TodaySupplementProgress compute({
    required String today,
    required List<SupplementItem> supplements,
    required List<SupplementIntake> todayIntakes,
  }) {
    if (today.isEmpty || supplements.isEmpty) {
      return const TodaySupplementProgress(done: 0, planned: 0, nextHint: '');
    }

    final weekday = BizDate.weekdayMonday0(today);
    var planned = 0;
    var done = 0;
    ({SupplementSlot slot, String name})? firstPending;

    // 严格沿昼夜节律顺序（晨起空腹 -> 随早餐 -> 随午餐 -> 随晚餐 -> 训练前后 -> 睡前 -> 随时）扫描。
    for (final slot in SupplementSlot.values) {
      for (final supp in supplements) {
        if (supp.startDate != null && today.compareTo(supp.startDate!) < 0) {
          continue;
        }
        if (!supp.isScheduledOnWeekday(weekday)) continue;
        for (final sched in supp.schedule) {
          if (sched.slot != slot) continue;
          planned++;
          final checked = todayIntakes.any(
            (intake) =>
                intake.supplementId == supp.id && intake.slot == slot,
          );
          if (checked) {
            done++;
          } else {
            firstPending ??= (slot: slot, name: supp.name);
          }
        }
      }
    }

    if (planned == 0) {
      return const TodaySupplementProgress(done: 0, planned: 0, nextHint: '');
    }
    if (done >= planned) {
      return TodaySupplementProgress(
        done: done,
        planned: planned,
        nextHint: '今日计划已全部完成',
      );
    }
    final hint = firstPending == null
        ? ''
        : '${firstPending.slot.label} · ${sanitizeWidgetSupplementName(firstPending.name)}';
    return TodaySupplementProgress(
      done: done,
      planned: planned,
      nextHint: sanitizeWidgetSupplementHint(hint),
    );
  }
}

/// 锁定「业务今日（`today`）」的饮食摘要与补剂打卡内存缓存。
///
/// 当用户在应用内切换 `selectedDate` 浏览 10 天前的历史日记时，保持最近一次加载的今日摄入与
/// 今日补剂打卡记录不被历史日期数据覆盖；当跨过上海零点（`today` 推进）或触发会话/清库事件时立即失效。
class CachedTodayWidgetData {
  const CachedTodayWidgetData({
    this.todayDate = '',
    this.todaySummary,
    this.todaySupplementsDate = '',
    this.todayIntakes = const <SupplementIntake>[],
  });

  /// 已缓存饮食汇总所属的业务今日日期（`YYYY-MM-DD`）。
  final String todayDate;

  /// 业务今日的饮食汇总快照。
  final DailySummary? todaySummary;

  /// 已缓存补剂打卡流水所属的业务今日日期（`YYYY-MM-DD`）。
  final String todaySupplementsDate;

  /// 业务今日的补剂打卡记录列表。
  final List<SupplementIntake> todayIntakes;

  /// 吸收最新状态切片：仅当快照日期等于 [today] 时更新今日缓存，历史日期浏览期间保留既有今日缓存。
  CachedTodayWidgetData absorb({
    required String today,
    required DailySummary? summary,
    required SupplementDashboard? supplements,
  }) {
    if (today.isEmpty) return const CachedTodayWidgetData();

    String nextSummaryDate = todayDate == today ? todayDate : '';
    DailySummary? nextSummary = todayDate == today ? todaySummary : null;
    if (summary != null && summary.date == today) {
      nextSummaryDate = today;
      nextSummary = summary;
    }

    String nextSuppDate =
        todaySupplementsDate == today ? todaySupplementsDate : '';
    List<SupplementIntake> nextIntakes =
        todaySupplementsDate == today ? todayIntakes : const <SupplementIntake>[];
    if (supplements != null) {
      if (supplements.date == today) {
        nextSuppDate = today;
        nextIntakes = supplements.intakes;
      } else if (nextSuppDate != today) {
        // 首次启动若恰好处于非今日视图，尝试从 30 日窗口流水中提取今日真实打卡。
        final fromWindow = supplements.windowIntakes
            .where((item) => item.date == today)
            .toList(growable: false);
        if (fromWindow.isNotEmpty) {
          nextSuppDate = today;
          nextIntakes = fromWindow;
        } else {
          final todayRecent = supplements.recentDays
              .where((day) => day.date == today)
              .firstOrNull;
          if (todayRecent != null && todayRecent.taken == 0) {
            nextSuppDate = today;
            nextIntakes = const <SupplementIntake>[];
          }
        }
      }
    }

    return CachedTodayWidgetData(
      todayDate: nextSummaryDate,
      todaySummary: nextSummary,
      todaySupplementsDate: nextSuppDate,
      todayIntakes: nextIntakes,
    );
  }
}

/// 写入 App Group `bodytrace.widget.snapshot.v1` 的不可变脱敏小组件快照模型。
///
/// 全部 24 个 JSON 键名与 Swift 端 `BodyTraceWidgetSnapshot` 严格 1:1 对齐。
class WidgetSnapshotPayload {
  const WidgetSnapshotPayload({
    this.version = schemaVersion,
    this.isAuthenticated = true,
    required this.bizDate,
    required this.consumedKcal,
    required this.goalKcal,
    required this.remainingKcal,
    required this.proteinG,
    required this.goalProteinG,
    required this.carbsG,
    required this.goalCarbsG,
    required this.fatG,
    required this.goalFatG,
    required this.supplementDone,
    required this.supplementPlanned,
    required this.nextSupplementHint,
    required this.latestWeightKg,
    required this.targetWeightKg,
    required this.weightDeltaToGoalKg,
    required this.hasCalorieBalance,
    required this.totalBurnedKcal,
    required this.activeBurnedKcal,
    required this.calorieBalanceKcal,
    required this.steps,
    required this.updatedAtUtc,
  });

  /// 快照契约固定版本号。
  static const int schemaVersion = 1;

  final int version;
  final bool isAuthenticated;
  final String bizDate;
  final int consumedKcal;
  final int goalKcal;
  final int remainingKcal;
  final int proteinG;
  final int goalProteinG;
  final int carbsG;
  final int goalCarbsG;
  final int fatG;
  final int goalFatG;
  final int supplementDone;
  final int supplementPlanned;
  final String nextSupplementHint;
  final double? latestWeightKg;
  final double? targetWeightKg;
  final double? weightDeltaToGoalKg;
  final bool hasCalorieBalance;
  final int? totalBurnedKcal;
  final int? activeBurnedKcal;
  final int? calorieBalanceKcal;
  final int? steps;
  final String updatedAtUtc;

  /// 由今日缓存数据、实时目标、最新体重与 HealthKit 今日热量差组装脱敏快照。
  factory WidgetSnapshotPayload.compose({
    required String today,
    required String selectedDate,
    required CachedTodayWidgetData todayCache,
    required DailyGoals goals,
    required SupplementDashboard? supplements,
    required String? latestWeightValue,
    required double? targetWeightKg,
    CalorieBalanceSummary? todayBalance,
    bool hasCalorieBalance = false,
    int? totalBurnedKcal,
    int? activeBurnedKcal,
    int? steps,
    required DateTime nowUtc,
  }) {
    final todaySummary =
        todayCache.todayDate == today ? todayCache.todaySummary : null;
    final consumed = (todaySummary?.totals.calories ?? 0).round();
    final safeConsumed = consumed < 0 ? 0 : consumed;
    final protein = (todaySummary?.totals.protein ?? 0).round();
    final carbs = (todaySummary?.totals.carbs ?? 0).round();
    final fat = (todaySummary?.totals.fat ?? 0).round();

    // 若今日存在服务端特殊单日目标覆盖（goalSource != 'base'），在今日视图下优先采用；
    // 常规基础目标统一读取实时 `goals`，确保历史日期浏览期间修改目标也能即时同步到桌面小组件。
    final useSummaryOverride =
        selectedDate == today &&
        todaySummary != null &&
        todaySummary.goalSource != 'base' &&
        todaySummary.goals.calories > 0;

    final resolvedGoalKcal = useSummaryOverride
        ? todaySummary.goals.calories.round()
        : (goals.calories > 0
              ? goals.calories
              : (todaySummary?.goals.calories.round() ??
                    DailyGoals.defaults.calories));
    final resolvedGoalProtein = useSummaryOverride
        ? todaySummary.goals.protein.round()
        : (goals.protein > 0
              ? goals.protein
              : (todaySummary?.goals.protein.round() ??
                    DailyGoals.defaults.protein));
    final resolvedGoalCarbs = useSummaryOverride
        ? todaySummary.goals.carbs.round()
        : (goals.carbs > 0
              ? goals.carbs
              : (todaySummary?.goals.carbs.round() ??
                    DailyGoals.defaults.carbs));
    final resolvedGoalFat = useSummaryOverride
        ? todaySummary.goals.fat.round()
        : (goals.fat > 0
              ? goals.fat
              : (todaySummary?.goals.fat.round() ?? DailyGoals.defaults.fat));

    final suppProgress = TodaySupplementProgress.compute(
      today: today,
      supplements: supplements?.supplements ?? const <SupplementItem>[],
      todayIntakes: todayCache.todaySupplementsDate == today
          ? todayCache.todayIntakes
          : const <SupplementIntake>[],
    );

    final parsedLatestWeight = _round2OrNull(
      latestWeightValue == null ? null : double.tryParse(latestWeightValue),
    );
    final cleanTargetWeight = _round2OrNull(targetWeightKg);
    final weightDelta =
        (parsedLatestWeight != null && cleanTargetWeight != null)
        ? _round2OrNull(parsedLatestWeight - cleanTargetWeight)
        : null;

    final validSummaryBalance =
        todayBalance != null &&
            (todayBalance.date.isEmpty || todayBalance.date == today) &&
            todayBalance.hasActivityData &&
            todayBalance.totalBurnedKcal > 0
        ? todayBalance
        : null;

    final candidateBurned =
        validSummaryBalance?.totalBurnedKcal ?? totalBurnedKcal;
    final candidateActive =
        validSummaryBalance?.activeKcal ?? activeBurnedKcal;
    final candidateSteps = validSummaryBalance?.steps ?? steps;
    final effectiveHasBalance =
        (validSummaryBalance != null || hasCalorieBalance) &&
        candidateBurned != null &&
        candidateBurned > 0;
    final resolvedTotalBurned = effectiveHasBalance ? candidateBurned : null;
    final resolvedActiveBurned =
        effectiveHasBalance ? (candidateActive ?? 0) : null;
    final resolvedBalance =
        effectiveHasBalance ? (safeConsumed - resolvedTotalBurned!) : null;
    final resolvedSteps = effectiveHasBalance ? (candidateSteps ?? 0) : null;

    return WidgetSnapshotPayload(
      version: schemaVersion,
      isAuthenticated: true,
      bizDate: today,
      consumedKcal: safeConsumed,
      goalKcal: resolvedGoalKcal,
      remainingKcal: resolvedGoalKcal - safeConsumed,
      proteinG: protein < 0 ? 0 : protein,
      goalProteinG: resolvedGoalProtein,
      carbsG: carbs < 0 ? 0 : carbs,
      goalCarbsG: resolvedGoalCarbs,
      fatG: fat < 0 ? 0 : fat,
      goalFatG: resolvedGoalFat,
      supplementDone: suppProgress.done,
      supplementPlanned: suppProgress.planned,
      nextSupplementHint: suppProgress.nextHint,
      latestWeightKg: parsedLatestWeight,
      targetWeightKg: cleanTargetWeight,
      weightDeltaToGoalKg: weightDelta,
      hasCalorieBalance: effectiveHasBalance,
      totalBurnedKcal: resolvedTotalBurned,
      activeBurnedKcal: resolvedActiveBurned,
      calorieBalanceKcal: resolvedBalance,
      steps: resolvedSteps,
      updatedAtUtc: nowUtc.toUtc().toIso8601String(),
    );
  }

  /// 生成不含 `updatedAtUtc` 的确定性可见业务内容字典（用于写前内容去重与隐私白名单收口）。
  Map<String, dynamic> toContentJson() => <String, dynamic>{
    'version': version,
    'isAuthenticated': isAuthenticated,
    'bizDate': bizDate,
    'consumedKcal': consumedKcal,
    'goalKcal': goalKcal,
    'remainingKcal': remainingKcal,
    'proteinG': proteinG,
    'goalProteinG': goalProteinG,
    'carbsG': carbsG,
    'goalCarbsG': goalCarbsG,
    'fatG': fatG,
    'goalFatG': goalFatG,
    'supplementDone': supplementDone,
    'supplementPlanned': supplementPlanned,
    'nextSupplementHint': sanitizeWidgetSupplementHint(nextSupplementHint),
    'latestWeightKg': _round2OrNull(latestWeightKg),
    'targetWeightKg': _round2OrNull(targetWeightKg),
    'weightDeltaToGoalKg': _round2OrNull(weightDeltaToGoalKg),
    'hasCalorieBalance': hasCalorieBalance,
    'totalBurnedKcal': hasCalorieBalance ? totalBurnedKcal : null,
    'activeBurnedKcal': hasCalorieBalance ? activeBurnedKcal : null,
    'calorieBalanceKcal': hasCalorieBalance ? calorieBalanceKcal : null,
    'steps': hasCalorieBalance ? steps : null,
  };

  /// 导出严格白名单的 24 字段 JSON 字典（绝不含任何敏感凭证或账号隐私字段）。
  Map<String, dynamic> toJson() => <String, dynamic>{
    ...toContentJson(),
    'updatedAtUtc': updatedAtUtc,
  };

  /// 序列化为写入 App Group `UserDefaults` 的紧凑 JSON 字符串。
  String toRawJson() => jsonEncode(toJson());

  /// 序列化不含 `updatedAtUtc` 的可见内容签名字符串，用于判断小组件展示数字是否真正变化。
  String toContentSignatureJson() => jsonEncode(toContentJson());

  /// 从 JSON 字典反序列化（便于测试校验与双向契约断言）。
  factory WidgetSnapshotPayload.fromJson(Map<String, dynamic> json) {
    final hasBal = json['hasCalorieBalance'] == true;
    return WidgetSnapshotPayload(
      version: (json['version'] as num?)?.toInt() ?? schemaVersion,
      isAuthenticated: json['isAuthenticated'] == true,
      bizDate: (json['bizDate'] as String?) ?? '',
      consumedKcal: (json['consumedKcal'] as num?)?.round() ?? 0,
      goalKcal: (json['goalKcal'] as num?)?.round() ?? 0,
      remainingKcal: (json['remainingKcal'] as num?)?.round() ?? 0,
      proteinG: (json['proteinG'] as num?)?.round() ?? 0,
      goalProteinG: (json['goalProteinG'] as num?)?.round() ?? 0,
      carbsG: (json['carbsG'] as num?)?.round() ?? 0,
      goalCarbsG: (json['goalCarbsG'] as num?)?.round() ?? 0,
      fatG: (json['fatG'] as num?)?.round() ?? 0,
      goalFatG: (json['goalFatG'] as num?)?.round() ?? 0,
      supplementDone: (json['supplementDone'] as num?)?.round() ?? 0,
      supplementPlanned: (json['supplementPlanned'] as num?)?.round() ?? 0,
      nextSupplementHint: sanitizeWidgetSupplementHint(
        (json['nextSupplementHint'] as String?) ?? '',
      ),
      latestWeightKg: (json['latestWeightKg'] as num?)?.toDouble(),
      targetWeightKg: (json['targetWeightKg'] as num?)?.toDouble(),
      weightDeltaToGoalKg: (json['weightDeltaToGoalKg'] as num?)?.toDouble(),
      hasCalorieBalance: hasBal,
      totalBurnedKcal: hasBal ? (json['totalBurnedKcal'] as num?)?.round() : null,
      activeBurnedKcal:
          hasBal ? (json['activeBurnedKcal'] as num?)?.round() : null,
      calorieBalanceKcal:
          hasBal ? (json['calorieBalanceKcal'] as num?)?.round() : null,
      steps: hasBal ? (json['steps'] as num?)?.round() : null,
      updatedAtUtc: (json['updatedAtUtc'] as String?) ?? '',
    );
  }

  /// 从原始 JSON 字符串反序列化。
  factory WidgetSnapshotPayload.fromRawJson(String rawJson) =>
      WidgetSnapshotPayload.fromJson(
        Map<String, dynamic>.from(jsonDecode(rawJson) as Map),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WidgetSnapshotPayload &&
          updatedAtUtc == other.updatedAtUtc &&
          toContentSignatureJson() == other.toContentSignatureJson();

  @override
  int get hashCode => Object.hash(updatedAtUtc, toContentSignatureJson());

  static double? _round2OrNull(double? value) {
    if (value == null || !value.isFinite) return null;
    return (value * 100).round() / 100;
  }
}
