/// 演示模式（Demo Mode）首屏与多日交互样例数据生成器。
///
/// 覆盖饮食摘要、含断档日期的身体指标（展示折线自然断开不补零）、补剂打卡窗口及个人目标。
part of 'app_state.dart';

/// 离线演示预览模式的全量初始数据集合。
class _DemoFixtures {
  const _DemoFixtures({
    required this.summary,
    required this.measurements,
    required this.supplements,
    required this.goals,
    required this.profile,
  });

  final DailySummary summary;
  final MeasurementDashboard measurements;
  final SupplementDashboard supplements;
  final DailyGoals goals;
  final UserProfile profile;

  /// 基于业务今日 [today] 构建整套演示初始数据。
  static _DemoFixtures build(String today) {
    const goals = DailyGoals(
      calories: 1900,
      protein: 130,
      carbs: 185,
      fat: 55,
    );
    const profile = UserProfile(
      gender: 'female',
      heightCm: 168,
      weightKg: 68.4,
      targetWeightKg: 65.0,
    );

    final summary = _summaryFor(today, goals, isToday: true);

    final weightEntries = <MeasurementEntry>[
      MeasurementEntry(
        id: 'm-w-1',
        kind: MeasurementKind.weight,
        date: today,
        time: '07:40',
        value: '68.40',
        note: '晨起空腹',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-w-2',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -1),
        time: '07:55',
        value: '68.70',
        note: '晨起',
        version: 1,
      ),
      // 特意跳过前天（-2），用于真实展示缺失日期折线自然断开、绝不补零的绘制规范。
      MeasurementEntry(
        id: 'm-w-3',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -3),
        time: '08:05',
        value: '68.90',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-w-4',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -5),
        time: '07:50',
        value: '69.15',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-w-5',
        kind: MeasurementKind.weight,
        date: BizDate.shift(today, -7),
        time: '08:10',
        value: '69.30',
        version: 1,
      ),
    ];

    final fatEntries = <MeasurementEntry>[
      MeasurementEntry(
        id: 'm-f-1',
        kind: MeasurementKind.bodyFat,
        date: today,
        time: '07:42',
        value: '21.40',
        note: '体脂秤同步',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-f-2',
        kind: MeasurementKind.bodyFat,
        date: BizDate.shift(today, -3),
        time: '08:06',
        value: '21.80',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-f-3',
        kind: MeasurementKind.bodyFat,
        date: BizDate.shift(today, -6),
        time: '07:58',
        value: '22.10',
        version: 1,
      ),
    ];

    final bpEntries = <MeasurementEntry>[
      MeasurementEntry(
        id: 'm-bp-1',
        kind: MeasurementKind.bloodPressure,
        date: today,
        time: '08:05',
        systolic: 118,
        diastolic: 76,
        period: BpPeriod.morning,
        note: '静坐 5 分钟',
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-bp-2',
        kind: MeasurementKind.bloodPressure,
        date: BizDate.shift(today, -1),
        time: '22:15',
        systolic: 122,
        diastolic: 79,
        period: BpPeriod.evening,
        version: 1,
      ),
      MeasurementEntry(
        id: 'm-bp-3',
        kind: MeasurementKind.bloodPressure,
        date: BizDate.shift(today, -2),
        time: '08:12',
        systolic: 120,
        diastolic: 78,
        period: BpPeriod.morning,
        version: 1,
      ),
    ];

    final measurements = MeasurementDashboard(
      range: '30',
      entries: [...weightEntries, ...fatEntries, ...bpEntries],
      latestWeight: weightEntries.first,
      previousWeight: weightEntries[1],
      latestBodyFat: fatEntries.first,
      previousBodyFat: fatEntries[1],
      latestBloodPressure: bpEntries.first,
      // 血压对比严格匹配相同测量时段（晨间对晨间）。
      previousBloodPressure: bpEntries[2],
      targetWeightKg: 65.0,
      today: today,
    );

    final supplements = _supplementsFor(today, today);

    return _DemoFixtures(
      summary: summary,
      measurements: measurements,
      supplements: supplements,
      goals: goals,
      profile: profile,
    );
  }

  /// 生成指定业务日期 [date] 的演示三餐与加餐营养摘要。
  static DailySummary _summaryFor(
    String date,
    DailyGoals goals, {
    required bool isToday,
  }) {
    final breakfast = MealEntry(
      id: 'demo-b-$date',
      foodId: 'bun',
      date: date,
      mealType: MealType.breakfast,
      name: '鲜肉生煎包',
      grams: 120,
      calories: 320,
      protein: 15.2,
      carbs: 38.4,
      fat: 11.8,
    );
    final lunch = MealEntry(
      id: 'demo-l-$date',
      foodId: 'salad',
      date: date,
      mealType: MealType.lunch,
      name: '鸡胸肉蔬菜沙拉',
      grams: 280,
      calories: 485,
      protein: 42.0,
      carbs: 28.5,
      fat: 14.2,
    );
    final dinner = MealEntry(
      id: 'demo-d-$date',
      foodId: 'salmon',
      date: date,
      mealType: MealType.dinner,
      name: '炙烤三文鱼配青柠',
      grams: 220,
      calories: 615,
      protein: 46.8,
      carbs: 24.0,
      fat: 26.5,
    );

    final dinnerEntries = isToday ? [dinner] : <MealEntry>[];
    final snacks = [
      if (!isToday)
        MealEntry(
          id: 'demo-snack-$date',
          date: date,
          mealType: MealType.snack,
          name: '原味酸奶',
          grams: 100,
          calories: 72,
          protein: 3,
          carbs: 9.3,
          fat: 2.7,
        ),
    ];
    final all = [breakfast, lunch, ...dinnerEntries, ...snacks];
    final totals = MacroTotals(
      calories: NutritionMath.round1(all.fold(0, (s, e) => s + e.calories)),
      protein: NutritionMath.round1(all.fold(0, (s, e) => s + e.protein)),
      carbs: NutritionMath.round1(all.fold(0, (s, e) => s + e.carbs)),
      fat: NutritionMath.round1(all.fold(0, (s, e) => s + e.fat)),
    );

    return DailySummary(
      date: date,
      byMeal: [
        MealGroup(
          mealType: MealType.breakfast,
          label: '早餐',
          entries: [breakfast],
          photos: const [],
          version: _demoMealVersion([breakfast], const []),
        ),
        MealGroup(
          mealType: MealType.lunch,
          label: '午餐',
          entries: [lunch],
          photos: const [],
          version: _demoMealVersion([lunch], const []),
        ),
        MealGroup(
          mealType: MealType.dinner,
          label: '晚餐',
          entries: dinnerEntries,
          photos: const [],
          version: _demoMealVersion(dinnerEntries, const []),
        ),
        MealGroup(
          mealType: MealType.snack,
          label: '加餐',
          entries: snacks,
          photos: const [],
          version: _demoMealVersion(snacks, const []),
        ),
      ],
      totals: totals,
      goals: MacroTotals(
        calories: goals.calories.toDouble(),
        protein: goals.protein.toDouble(),
        carbs: goals.carbs.toDouble(),
        fat: goals.fat.toDouble(),
      ),
    );
  }

  /// 生成演示模式下的补剂计划清单、今日已打卡项及近 14 天节奏热力数据。
  static SupplementDashboard _supplementsFor(String date, String today) {
    const items = [
      SupplementItem(
        id: 's-vd',
        name: '维生素 D3 + K2',
        defaultQuantity: 1,
        unit: '粒',
        spec: '2000 IU',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.breakfast, quantity: 1),
        ],
      ),
      SupplementItem(
        id: 's-multi',
        name: '综合复合维生素',
        defaultQuantity: 1,
        unit: '片',
        spec: '每日基础',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.breakfast, quantity: 1),
        ],
      ),
      SupplementItem(
        id: 's-omega',
        name: '高纯度鱼油 Omega-3',
        defaultQuantity: 2,
        unit: '粒',
        spec: 'EPA 600mg',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.lunch, quantity: 2),
        ],
      ),
      SupplementItem(
        id: 's-probiotic',
        name: '益生菌冻干粉',
        defaultQuantity: 1,
        unit: '袋',
        spec: '300 亿 CFU',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.lunch, quantity: 1),
        ],
      ),
      SupplementItem(
        id: 's-mag',
        name: '甘氨酸镁',
        defaultQuantity: 2,
        unit: '粒',
        spec: '200 mg',
        mode: SupplementMode.scheduled,
        status: 'active',
        schedule: [
          SupplementScheduleItem(slot: SupplementSlot.bedtime, quantity: 2),
        ],
      ),
    ];

    final intakes = [
      SupplementIntake(
        id: 'i-vd-$date',
        supplementId: 's-vd',
        date: date,
        slot: SupplementSlot.breakfast,
        takenTime: '08:15',
        name: '维生素 D3 + K2',
        quantity: 1,
        unit: '粒',
        spec: '2000 IU',
        version: 1,
      ),
      SupplementIntake(
        id: 'i-multi-$date',
        supplementId: 's-multi',
        date: date,
        slot: SupplementSlot.breakfast,
        takenTime: '08:15',
        name: '综合复合维生素',
        quantity: 1,
        unit: '片',
        spec: '每日基础',
        version: 1,
      ),
    ];

    final recentDays = <SupplementRecentDay>[
      for (var offset = -13; offset <= 0; offset++)
        SupplementRecentDay(
          date: BizDate.shift(today, offset),
          planned: 5,
          completed: offset == 0
              ? 2
              : (offset == -3 || offset == -8)
              ? 3
              : (offset == -5)
              ? 0
              : 5,
          taken: offset == 0 ? 2 : 5,
        ),
    ];

    return SupplementDashboard(
      date: date,
      today: today,
      supplements: items,
      intakes: intakes,
      windowIntakes: [
        ...intakes,
        for (final day in recentDays.where((d) => d.date != date))
          for (final item in items.take(day.completed))
            SupplementIntake(
              id: 'demo-${day.date}-${item.id}',
              supplementId: item.id,
              date: day.date,
              slot: item.schedule.first.slot,
              name: item.name,
              quantity: item.schedule.first.quantity,
              unit: item.unit,
              spec: item.spec,
              version: 1,
            ),
      ],
      recentDays: recentDays,
    );
  }
}
