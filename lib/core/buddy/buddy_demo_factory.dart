/// 演示模式下的本地饭搭子示例数据构造器（不发起真实网络请求）。
library;

import '../models/meal_models.dart';
import '../models/profile_models.dart';
import 'buddy_models.dart';

/// 构造离线/演示模式下的真实手账示例搭子，方便未联后端时完整体验 UI 与桌面小组件。
BuddyTodayDashboard buildBuddyDemoDashboard({
  required String today,
  required DailySummary? mySummary,
  required DailyGoals myGoals,
  bool isBound = true,
  BuddyPreferences preferences = const BuddyPreferences(),
  int cooldownSeconds = 0,
  int remainingToday = 6,
  BuddyNudgeItem? latestSent,
}) {
  final myConsumed = (mySummary?.totals.calories ?? 1120).round();
  final myGoal = myGoals.calories > 0 ? myGoals.calories : 1800;
  final hasBreakfast =
      mySummary?.byMeal.any(
        (g) => g.mealType == MealType.breakfast && g.entries.isNotEmpty,
      ) ??
      true;
  final hasLunch =
      mySummary?.byMeal.any(
        (g) => g.mealType == MealType.lunch && g.entries.isNotEmpty,
      ) ??
      true;
  final hasDinner =
      mySummary?.byMeal.any(
        (g) => g.mealType == MealType.dinner && g.entries.isNotEmpty,
      ) ??
      false;
  final hasSnack =
      mySummary?.byMeal.any(
        (g) => g.mealType == MealType.snack && g.entries.isNotEmpty,
      ) ??
      false;

  final mySlots = BuddyMealSlots(
    breakfast: hasBreakfast,
    lunch: hasLunch,
    dinner: hasDinner,
    snack: hasSnack,
  );

  final meSummary = BuddyPersonSummary(
    displayName: '我',
    bizDate: today,
    mealSlots: mySlots,
    mealsCount: mySlots.completedCount,
    consumedKcal: myConsumed,
    goalKcal: myGoal,
    remainingKcal: myGoal - myConsumed,
    caloriesShared: true,
    photosShared: true,
    latestMeal: BuddyLatestMeal(
      mealType: hasDinner ? MealType.dinner : MealType.lunch,
      label: hasDinner ? '晚餐' : '午餐',
      foodName: hasDinner ? '炙烤三文鱼' : '鸡胸肉蔬菜沙拉',
      calories: 360,
      timeHHmm: '12:35',
    ),
  );

  if (!isBound) {
    return BuddyTodayDashboard(
      isBound: false,
      bizDate: today,
      streakDays: 0,
      activeInvite: BuddyInviteInfo(
        code: '482916',
        expiresAt: DateTime.now()
            .toUtc()
            .add(const Duration(hours: 24))
            .toIso8601String(),
        deepLink: 'bodytrace://buddy/join?code=482916',
      ),
      myPreferences: preferences,
      me: meSummary,
    );
  }

  const buddySummary = BuddyPersonSummary(
    displayName: '林小满',
    bizDate: '',
    mealSlots: BuddyMealSlots(breakfast: true, lunch: true),
    mealsCount: 2,
    consumedKcal: 865,
    goalKcal: 1650,
    remainingKcal: 785,
    caloriesShared: true,
    photosShared: true,
    latestMeal: BuddyLatestMeal(
      mealType: MealType.lunch,
      label: '午餐',
      foodName: '炙烤三文鱼牛油果碗',
      calories: 485,
      timeHHmm: '12:18',
    ),
    meals: <BuddyMealSlotDetail>[
      BuddyMealSlotDetail(
        mealType: MealType.breakfast,
        label: '早餐',
        foodSummary: '生煎包 × 2 · 无糖豆浆',
        itemCount: 2,
        calories: 380,
        timeHHmm: '08:25',
      ),
      BuddyMealSlotDetail(
        mealType: MealType.lunch,
        label: '午餐',
        foodSummary: '炙烤三文鱼牛油果碗',
        itemCount: 1,
        calories: 485,
        timeHHmm: '12:18',
      ),
    ],
  );

  return BuddyTodayDashboard(
    isBound: true,
    bizDate: today,
    linkId: 'demo-buddy-link',
    boundAt: DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 12))
        .toIso8601String(),
    streakDays: 12,
    myPreferences: preferences,
    buddy: buddySummary,
    me: meSummary,
    latestSentNudge: latestSent,
    needsRemindBuddy: false,
    nudgeCooldownSeconds: cooldownSeconds,
    nudgeRemainingToday: remainingToday,
  );
}
