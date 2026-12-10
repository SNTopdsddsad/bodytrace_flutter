/// 1 对 1 饭搭子共享饮食领域模型与 iOS 桌面小组件脱敏快照契约。
///
/// 严格对齐后端 `/api/v1/buddy/*` 响应与 SwiftUI `BodyTraceBuddyWidget`
/// （App Group 键名 `bodytrace.widget.buddy.v1`）：
/// - 绝不包含体重、体脂率、血压、手机号原文、内部 `.invalid` 邮箱或任何鉴权凭证；
/// - 当对方关闭餐照或热量共享时，客户端与小组件优雅降级为写实白边贴纸与 4 餐打卡点阵。
library;

import 'package:flutter/foundation.dart';

import '../models/meal_models.dart';
import '../models/profile_models.dart';
import 'buddy_demo_factory.dart';
import 'buddy_nudge_models.dart';
import 'buddy_widget_snapshot.dart';

export 'buddy_nudge_models.dart';
export 'buddy_widget_snapshot.dart';

/// 当日四餐（早/午/晚/加餐）打卡布尔点阵。
@immutable
class BuddyMealSlots {
  const BuddyMealSlots({
    this.breakfast = false,
    this.lunch = false,
    this.dinner = false,
    this.snack = false,
  });

  final bool breakfast;
  final bool lunch;
  final bool dinner;
  final bool snack;

  int get completedCount =>
      (breakfast ? 1 : 0) +
      (lunch ? 1 : 0) +
      (dinner ? 1 : 0) +
      (snack ? 1 : 0);

  factory BuddyMealSlots.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const BuddyMealSlots();
    return BuddyMealSlots(
      breakfast: json['breakfast'] == true,
      lunch: json['lunch'] == true,
      dinner: json['dinner'] == true,
      snack: json['snack'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'breakfast': breakfast,
    'lunch': lunch,
    'dinner': dinner,
    'snack': snack,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyMealSlots &&
          breakfast == other.breakfast &&
          lunch == other.lunch &&
          dinner == other.dinner &&
          snack == other.snack;

  @override
  int get hashCode => Object.hash(breakfast, lunch, dinner, snack);
}

/// 某位成员当日最新一餐摘要（用于方案 A 双栏桌面小组件主角位）。
@immutable
class BuddyLatestMeal {
  const BuddyLatestMeal({
    required this.mealType,
    required this.label,
    required this.foodName,
    required this.timeHHmm,
    this.calories,
    this.thumbUrl,
    this.thumbKey,
  });

  final MealType mealType;
  final String label;
  final String foodName;
  final int? calories;
  final String timeHHmm;
  final String? thumbUrl;
  final String? thumbKey;

  factory BuddyLatestMeal.fromJson(Map<String, dynamic> json) {
    return BuddyLatestMeal(
      mealType: MealType.fromApi((json['mealType'] as String?) ?? 'lunch'),
      label: (json['label'] as String?) ?? '餐次',
      foodName: (json['foodName'] as String?) ?? '',
      calories: (json['calories'] as num?)?.round(),
      timeHHmm: (json['timeHHmm'] as String?) ?? '',
      thumbUrl: json['thumbUrl'] as String?,
      thumbKey: json['thumbKey'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyLatestMeal &&
          mealType == other.mealType &&
          label == other.label &&
          foodName == other.foodName &&
          calories == other.calories &&
          timeHHmm == other.timeHHmm &&
          thumbUrl == other.thumbUrl &&
          thumbKey == other.thumbKey;

  @override
  int get hashCode => Object.hash(
    mealType,
    label,
    foodName,
    calories,
    timeHHmm,
    thumbUrl,
    thumbKey,
  );
}

/// 饭搭子空间内展示的单餐次摘要行。
@immutable
class BuddyMealSlotDetail {
  const BuddyMealSlotDetail({
    required this.mealType,
    required this.label,
    required this.foodSummary,
    required this.itemCount,
    required this.timeHHmm,
    this.calories,
    this.thumbUrl,
  });

  final MealType mealType;
  final String label;
  final String foodSummary;
  final int itemCount;
  final int? calories;
  final String timeHHmm;
  final String? thumbUrl;

  factory BuddyMealSlotDetail.fromJson(Map<String, dynamic> json) {
    return BuddyMealSlotDetail(
      mealType: MealType.fromApi((json['mealType'] as String?) ?? 'lunch'),
      label: (json['label'] as String?) ?? '',
      foodSummary: (json['foodSummary'] as String?) ?? '',
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      calories: (json['calories'] as num?)?.round(),
      timeHHmm: (json['timeHHmm'] as String?) ?? '',
      thumbUrl: json['thumbUrl'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyMealSlotDetail &&
          mealType == other.mealType &&
          label == other.label &&
          foodSummary == other.foodSummary &&
          itemCount == other.itemCount &&
          calories == other.calories &&
          timeHHmm == other.timeHHmm &&
          thumbUrl == other.thumbUrl;

  @override
  int get hashCode => Object.hash(
    mealType,
    label,
    foodSummary,
    itemCount,
    calories,
    timeHHmm,
    thumbUrl,
  );
}

/// 单人当日饮食汇总（支持搭子隐私脱敏：关闭热量或餐照时相应字段为 `null`）。
@immutable
class BuddyPersonSummary {
  const BuddyPersonSummary({
    required this.displayName,
    required this.bizDate,
    required this.mealSlots,
    required this.mealsCount,
    required this.caloriesShared,
    required this.photosShared,
    this.consumedKcal,
    this.goalKcal,
    this.remainingKcal,
    this.latestMeal,
    this.meals = const <BuddyMealSlotDetail>[],
  });

  final String displayName;
  final String bizDate;
  final BuddyMealSlots mealSlots;
  final int mealsCount;
  final int? consumedKcal;
  final int? goalKcal;
  final int? remainingKcal;
  final bool caloriesShared;
  final bool photosShared;
  final BuddyLatestMeal? latestMeal;
  final List<BuddyMealSlotDetail> meals;

  factory BuddyPersonSummary.fromJson(Map<String, dynamic> json) {
    final latestRaw = json['latestMeal'];
    final mealsRaw = (json['meals'] as List?) ?? const <dynamic>[];
    return BuddyPersonSummary(
      displayName: (json['displayName'] as String?) ?? '食光好友',
      bizDate: (json['bizDate'] as String?) ?? '',
      mealSlots: BuddyMealSlots.fromJson(
        json['mealSlots'] is Map
            ? Map<String, dynamic>.from(json['mealSlots'] as Map)
            : null,
      ),
      mealsCount: (json['mealsCount'] as num?)?.toInt() ?? 0,
      consumedKcal: (json['consumedKcal'] as num?)?.round(),
      goalKcal: (json['goalKcal'] as num?)?.round(),
      remainingKcal: (json['remainingKcal'] as num?)?.round(),
      caloriesShared: json['caloriesShared'] != false,
      photosShared: json['photosShared'] != false,
      latestMeal: latestRaw is Map
          ? BuddyLatestMeal.fromJson(Map<String, dynamic>.from(latestRaw))
          : null,
      meals: mealsRaw
          .whereType<Map>()
          .map(
            (item) =>
                BuddyMealSlotDetail.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
    );
  }

  /// 转为写入 App Group 小组件 JSON 的紧凑单人字典（剔除整天餐单数组与长签名链接）。
  Map<String, dynamic> toWidgetJson() => <String, dynamic>{
    'displayName': displayName,
    'mealSlots': mealSlots.toJson(),
    'mealsCount': mealsCount,
    'consumedKcal': caloriesShared ? consumedKcal : null,
    'goalKcal': caloriesShared ? goalKcal : null,
    'remainingKcal': caloriesShared ? remainingKcal : null,
    'caloriesShared': caloriesShared,
    'photosShared': photosShared,
    'latestMealType': latestMeal?.mealType.apiValue,
    'latestMealLabel': latestMeal?.label,
    'latestFoodName': latestMeal?.foodName,
    'latestMealKcal': caloriesShared ? latestMeal?.calories : null,
    'latestTimeHHmm': latestMeal?.timeHHmm,
    'latestThumbKey': photosShared ? latestMeal?.thumbKey : null,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyPersonSummary &&
          displayName == other.displayName &&
          bizDate == other.bizDate &&
          mealSlots == other.mealSlots &&
          mealsCount == other.mealsCount &&
          consumedKcal == other.consumedKcal &&
          goalKcal == other.goalKcal &&
          remainingKcal == other.remainingKcal &&
          caloriesShared == other.caloriesShared &&
          photosShared == other.photosShared &&
          latestMeal == other.latestMeal &&
          listEquals(meals, other.meals);

  @override
  int get hashCode => Object.hash(
    displayName,
    bizDate,
    mealSlots,
    mealsCount,
    consumedKcal,
    goalKcal,
    remainingKcal,
    caloriesShared,
    photosShared,
    latestMeal,
    Object.hashAll(meals),
  );
}

/// 饭搭子今日完整看板状态（对应 `GET /api/v1/buddy/today`）。
@immutable
class BuddyTodayDashboard {
  const BuddyTodayDashboard({
    required this.isBound,
    required this.bizDate,
    required this.streakDays,
    required this.myPreferences,
    required this.me,
    this.linkId,
    this.boundAt,
    this.activeInvite,
    this.buddy,
    this.latestReceivedNudge,
    this.latestSentNudge,
    this.unreadNudgeCount = 0,
    this.needsRemindBuddy = false,
    this.nudgeCooldownSeconds = 0,
    this.nudgeRemainingToday = 6,
  });

  final bool isBound;
  final String bizDate;
  final String? linkId;
  final String? boundAt;
  final int streakDays;
  final BuddyInviteInfo? activeInvite;
  final BuddyPreferences myPreferences;
  final BuddyPersonSummary? buddy;
  final BuddyPersonSummary me;
  final BuddyNudgeItem? latestReceivedNudge;
  final BuddyNudgeItem? latestSentNudge;
  final int unreadNudgeCount;
  final bool needsRemindBuddy;
  final int nudgeCooldownSeconds;
  final int nudgeRemainingToday;

  factory BuddyTodayDashboard.fromJson(Map<String, dynamic> json) {
    final inviteRaw = json['activeInvite'];
    final buddyRaw = json['buddy'];
    final meRaw = json['me'];
    final recvRaw = json['latestReceivedNudge'];
    final sentRaw = json['latestSentNudge'];

    return BuddyTodayDashboard(
      isBound: json['isBound'] == true,
      bizDate: (json['bizDate'] as String?) ?? '',
      linkId: json['linkId'] as String?,
      boundAt: json['boundAt'] as String?,
      streakDays: (json['streakDays'] as num?)?.toInt() ?? 0,
      activeInvite: inviteRaw is Map
          ? BuddyInviteInfo.fromJson(Map<String, dynamic>.from(inviteRaw))
          : null,
      myPreferences: BuddyPreferences.fromJson(
        json['myPreferences'] is Map
            ? Map<String, dynamic>.from(json['myPreferences'] as Map)
            : null,
      ),
      buddy: buddyRaw is Map
          ? BuddyPersonSummary.fromJson(Map<String, dynamic>.from(buddyRaw))
          : null,
      me: meRaw is Map
          ? BuddyPersonSummary.fromJson(Map<String, dynamic>.from(meRaw))
          : const BuddyPersonSummary(
              displayName: '我',
              bizDate: '',
              mealSlots: BuddyMealSlots(),
              mealsCount: 0,
              caloriesShared: true,
              photosShared: true,
            ),
      latestReceivedNudge: recvRaw is Map
          ? BuddyNudgeItem.fromJson(Map<String, dynamic>.from(recvRaw))
          : null,
      latestSentNudge: sentRaw is Map
          ? BuddyNudgeItem.fromJson(Map<String, dynamic>.from(sentRaw))
          : null,
      unreadNudgeCount: (json['unreadNudgeCount'] as num?)?.toInt() ?? 0,
      needsRemindBuddy: json['needsRemindBuddy'] == true,
      nudgeCooldownSeconds: (json['nudgeCooldownSeconds'] as num?)?.toInt() ?? 0,
      nudgeRemainingToday: (json['nudgeRemainingToday'] as num?)?.toInt() ?? 6,
    );
  }

  /// 构造离线/演示模式下的真实手账示例搭子，方便未联后端时完整体验 UI 与桌面小组件。
  factory BuddyTodayDashboard.demoSample({
    required String today,
    required DailySummary? mySummary,
    required DailyGoals myGoals,
    bool isBound = true,
    BuddyPreferences preferences = const BuddyPreferences(),
    int cooldownSeconds = 0,
    int remainingToday = 6,
    BuddyNudgeItem? latestSent,
  }) => buildBuddyDemoDashboard(
    today: today,
    mySummary: mySummary,
    myGoals: myGoals,
    isBound: isBound,
    preferences: preferences,
    cooldownSeconds: cooldownSeconds,
    remainingToday: remainingToday,
    latestSent: latestSent,
  );

  /// 生成写入 App Group `bodytrace.widget.buddy.v1` 的脱敏小组件快照载荷。
  BuddyWidgetSnapshotPayload toWidgetSnapshot(DateTime nowUtc) =>
      BuddyWidgetSnapshotPayload.fromDashboard(this, nowUtc);

  BuddyTodayDashboard copyWith({
    bool? isBound,
    BuddyInviteInfo? activeInvite,
    BuddyPreferences? myPreferences,
    int? unreadNudgeCount,
    int? nudgeCooldownSeconds,
    int? nudgeRemainingToday,
    BuddyNudgeItem? latestReceivedNudge,
    BuddyNudgeItem? latestSentNudge,
  }) {
    return BuddyTodayDashboard(
      isBound: isBound ?? this.isBound,
      bizDate: bizDate,
      linkId: linkId,
      boundAt: boundAt,
      streakDays: streakDays,
      activeInvite: activeInvite ?? this.activeInvite,
      myPreferences: myPreferences ?? this.myPreferences,
      buddy: buddy,
      me: me,
      latestReceivedNudge: latestReceivedNudge ?? this.latestReceivedNudge,
      latestSentNudge: latestSentNudge ?? this.latestSentNudge,
      unreadNudgeCount: unreadNudgeCount ?? this.unreadNudgeCount,
      needsRemindBuddy: needsRemindBuddy,
      nudgeCooldownSeconds: nudgeCooldownSeconds ?? this.nudgeCooldownSeconds,
      nudgeRemainingToday: nudgeRemainingToday ?? this.nudgeRemainingToday,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyTodayDashboard &&
          isBound == other.isBound &&
          bizDate == other.bizDate &&
          linkId == other.linkId &&
          streakDays == other.streakDays &&
          activeInvite == other.activeInvite &&
          myPreferences == other.myPreferences &&
          buddy == other.buddy &&
          me == other.me &&
          latestReceivedNudge == other.latestReceivedNudge &&
          latestSentNudge == other.latestSentNudge &&
          unreadNudgeCount == other.unreadNudgeCount &&
          needsRemindBuddy == other.needsRemindBuddy &&
          nudgeCooldownSeconds == other.nudgeCooldownSeconds &&
          nudgeRemainingToday == other.nudgeRemainingToday;

  @override
  int get hashCode => Object.hash(
    isBound,
    bizDate,
    linkId,
    streakDays,
    activeInvite,
    myPreferences,
    buddy,
    me,
    latestReceivedNudge,
    latestSentNudge,
    unreadNudgeCount,
    needsRemindBuddy,
    nudgeCooldownSeconds,
    nudgeRemainingToday,
  );
}
