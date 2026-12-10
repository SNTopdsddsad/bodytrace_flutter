import Flutter
import Foundation
import HealthKit

/// BodyTrace 自研只读 HealthKit 原生桥接插件。
///
/// 设计约束：
/// - 严格只读（`toShare: nil`），绝不向 Apple 健康写入任何数据；
/// - 仅请求 7 类核心指标（动态能量、静息能量、步数、体能训练、体重、体脂率、收缩压/舒张压）；
/// - 每日能量与步数统一采用 `HKStatisticsQuery(.cumulativeSum)`，由系统自动合并去重 iPhone 与 Apple Watch 重叠样本；
/// - 所有日期边界与时间格式化均锚定 `Asia/Shanghai`（UTC+8）公历时区，避免设备本地时区偏移。
final class HealthKitPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.aigcwe.bodytrace/health_sync"
  private let healthStore = HKHealthStore()

  /// 固定使用中国标准时间（UTC+8）公历日历，与业务层 `BizDate` 严格对齐。
  private static let shanghaiTimeZone: TimeZone =
    TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!

  private static var shanghaiCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = shanghaiTimeZone
    return calendar
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = HealthKitPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getAvailability":
      let supported = HKHealthStore.isHealthDataAvailable()
      result([
        "supported": supported,
        "platform": "ios",
        "reason": NSNull(),
      ])

    case "requestReadAuthorization":
      requestReadAuthorization(result: result)

    case "readDailyActivity":
      let args = call.arguments as? [String: Any]
      guard let dateString = args?["date"] as? String,
            let dayWindow = Self.shanghaiDayWindow(for: dateString) else {
        result(
          FlutterError(
            code: "invalid_date",
            message: "日期格式无效，需为 YYYY-MM-DD。",
            details: nil
          )
        )
        return
      }
      readDailyActivity(dateString: dateString, start: dayWindow.start, end: dayWindow.end, result: result)

    case "readRecentMeasurements":
      let args = call.arguments as? [String: Any]
      let rawDays = (args?["days"] as? NSNumber)?.intValue ?? 30
      let clampedDays = min(max(rawDays, 1), 365)
      readRecentMeasurements(days: clampedDays, result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - 权限申请（严格只读）

  /// 请求只读 HealthKit 授权（`toShare` 恒为 `nil`，确保二进制中不包含任何写入权限调用）。
  private func requestReadAuthorization(result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(["requested": false])
      return
    }

    var readTypes = Set<HKObjectType>()
    let quantityIdentifiers: [HKQuantityTypeIdentifier] = [
      .activeEnergyBurned,
      .basalEnergyBurned,
      .stepCount,
      .bodyMass,
      .bodyFatPercentage,
      .bloodPressureSystolic,
      .bloodPressureDiastolic,
    ]
    for identifier in quantityIdentifiers {
      if let quantityType = HKObjectType.quantityType(forIdentifier: identifier) {
        readTypes.insert(quantityType)
      }
    }
    readTypes.insert(HKObjectType.workoutType())

    healthStore.requestAuthorization(toShare: nil, read: readTypes) { success, error in
      DispatchQueue.main.async {
        if let error = error, !success {
          result(
            FlutterError(
              code: "healthkit_auth_failed",
              message: error.localizedDescription,
              details: nil
            )
          )
        } else {
          result(["requested": success])
        }
      }
    }
  }

  // MARK: - 当日能量消耗、步数与运动记录

  /// 读取指定上海业务日 `[00:00:00+08:00, +24h)` 的去重累计热量、步数与训练记录。
  private func readDailyActivity(
    dateString: String,
    start: Date,
    end: Date,
    result: @escaping FlutterResult
  ) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result([
        "date": dateString,
        "activeEnergyKcal": 0.0,
        "basalEnergyKcal": 0.0,
        "steps": 0,
        "workouts": [[String: Any]](),
      ])
      return
    }

    let group = DispatchGroup()
    let lock = NSLock()

    var activeEnergyKcal = 0.0
    var basalEnergyKcal = 0.0
    var steps = 0
    var workouts: [[String: Any]] = []

    if let activeType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
      group.enter()
      queryCumulativeSum(type: activeType, unit: .kilocalorie(), start: start, end: end) { value in
        lock.lock()
        activeEnergyKcal = (value * 10.0).rounded() / 10.0
        lock.unlock()
        group.leave()
      }
    }

    if let basalType = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned) {
      group.enter()
      queryCumulativeSum(type: basalType, unit: .kilocalorie(), start: start, end: end) { value in
        lock.lock()
        basalEnergyKcal = (value * 10.0).rounded() / 10.0
        lock.unlock()
        group.leave()
      }
    }

    if let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) {
      group.enter()
      queryCumulativeSum(type: stepType, unit: .count(), start: start, end: end) { value in
        lock.lock()
        steps = Int(value.rounded())
        lock.unlock()
        group.leave()
      }
    }

    group.enter()
    queryWorkouts(start: start, end: end) { items in
      lock.lock()
      workouts = items
      lock.unlock()
      group.leave()
    }

    group.notify(queue: .main) {
      result([
        "date": dateString,
        "activeEnergyKcal": activeEnergyKcal,
        "basalEnergyKcal": basalEnergyKcal,
        "steps": steps,
        "workouts": workouts,
      ])
    }
  }

  /// 使用 `HKStatisticsQuery(.cumulativeSum)` 自动完成多设备（Watch + iPhone）重叠时间段去重统计。
  private func queryCumulativeSum(
    type: HKQuantityType,
    unit: HKUnit,
    start: Date,
    end: Date,
    completion: @escaping (Double) -> Void
  ) {
    let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
    let query = HKStatisticsQuery(
      quantityType: type,
      quantitySamplePredicate: predicate,
      options: .cumulativeSum
    ) { _, statistics, _ in
      let sum = statistics?.sumQuantity()?.doubleValue(for: unit) ?? 0.0
      completion(sum.isFinite && sum > 0 ? sum : 0.0)
    }
    healthStore.execute(query)
  }

  /// 查询与当日上海时间窗口存在交集的体能训练记录。
  private func queryWorkouts(
    start: Date,
    end: Date,
    completion: @escaping ([[String: Any]]) -> Void
  ) {
    let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
    let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
    let query = HKSampleQuery(
      sampleType: HKObjectType.workoutType(),
      predicate: predicate,
      limit: HKObjectQueryNoLimit,
      sortDescriptors: [sortDescriptor]
    ) { _, samples, _ in
      guard let workoutSamples = samples as? [HKWorkout] else {
        completion([])
        return
      }
      let hmFormatter = Self.makeShanghaiFormatter(format: "HH:mm")
      var mapped: [[String: Any]] = []
      for workout in workoutSamples where workout.endDate > start && workout.startDate < end {
        let info = Self.describeWorkoutActivity(workout.workoutActivityType)
        let durationMinutes = max(1, Int((workout.duration / 60.0).rounded()))
        let rawKcal = Self.extractWorkoutActiveEnergyKcal(workout)
        let energyKcal = (rawKcal * 10.0).rounded() / 10.0
        mapped.append([
          "uuid": workout.uuid.uuidString,
          "activityType": info.code,
          "label": info.label,
          "durationMinutes": durationMinutes,
          "energyKcal": energyKcal,
          "startTime": hmFormatter.string(from: workout.startDate),
        ])
      }
      completion(mapped)
    }
    healthStore.execute(query)
  }

  /// 提取单次体能训练的动态消耗千卡：
  /// 优先读取 iOS 16+ `statistics(for: .activeEnergyBurned)`，当第三方应用（如 Keep、佳明、小米运动健康或手动录入）
  /// 仅写入旧版 `totalEnergyBurned` 而未挂载子样本，或运行于 iOS 15 时，自动回退至 `totalEnergyBurned`。
  private static func extractWorkoutActiveEnergyKcal(_ workout: HKWorkout) -> Double {
    if #available(iOS 16.0, *),
       let activeType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
       let quantity = workout.statistics(for: activeType)?.sumQuantity() {
      let value = quantity.doubleValue(for: .kilocalorie())
      if value.isFinite && value > 0 {
        return value
      }
    }
    return legacyWorkoutTotalEnergyKcal(workout)
  }

  /// 回退读取旧版 `HKWorkout.totalEnergyBurned`，兼容第三方运动 App 及 iOS 15 系统。
  @available(iOS, deprecated: 18.0)
  private static func legacyWorkoutTotalEnergyKcal(_ workout: HKWorkout) -> Double {
    guard let value = workout.totalEnergyBurned?.doubleValue(for: .kilocalorie()),
          value.isFinite,
          value > 0 else {
      return 0.0
    }
    return value
  }

  // MARK: - 近期身体测量指标（体重 / 体脂率 / 血压）

  /// 读取过去 N 个上海自然日内的体重、体脂率与血压样本，供用户预览确认后幂等导入。
  private func readRecentMeasurements(days: Int, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(["samples": [[String: Any]]()])
      return
    }

    let now = Date()
    let calendar = Self.shanghaiCalendar
    let todayStart = calendar.startOfDay(for: now)
    let windowStart = calendar.date(byAdding: .day, value: -(days - 1), to: todayStart) ?? todayStart
    // 严格以上海当前时刻为上界，拒绝未来时间戳样本
    let predicate = HKQuery.predicateForSamples(withStart: windowStart, end: now, options: .strictStartDate)
    let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

    let group = DispatchGroup()
    let lock = NSLock()
    var collected: [(date: Date, payload: [String: Any])] = []

    // 1. 体重（kg，保留 2 位小数）
    if let weightType = HKQuantityType.quantityType(forIdentifier: .bodyMass) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: weightType,
        predicate: predicate,
        limit: 180,
        sortDescriptors: [sortDescriptor]
      ) { _, samples, _ in
        let ymdFormatter = Self.makeShanghaiFormatter(format: "yyyy-MM-dd")
        let hmFormatter = Self.makeShanghaiFormatter(format: "HH:mm")
        var items: [(Date, [String: Any])] = []
        for sample in (samples as? [HKQuantitySample]) ?? [] where sample.startDate <= now {
          let rawKg = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
          guard rawKg.isFinite, rawKg > 0.0, rawKg <= 500.0 else { continue }
          let roundedKg = (rawKg * 100.0).rounded() / 100.0
          items.append((
            sample.startDate,
            [
              "uuid": sample.uuid.uuidString,
              "kind": "weight",
              "date": ymdFormatter.string(from: sample.startDate),
              "time": hmFormatter.string(from: sample.startDate),
              "value": roundedKg,
              "sourceName": sample.sourceRevision.source.name,
            ]
          ))
        }
        lock.lock()
        collected.append(contentsOf: items)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    // 2. 体脂率（HealthKit `percent()` 返回 0.0..1.0，统一归一化至 1.0..75.0 百分比数值）
    if let bodyFatType = HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: bodyFatType,
        predicate: predicate,
        limit: 180,
        sortDescriptors: [sortDescriptor]
      ) { _, samples, _ in
        let ymdFormatter = Self.makeShanghaiFormatter(format: "yyyy-MM-dd")
        let hmFormatter = Self.makeShanghaiFormatter(format: "HH:mm")
        var items: [(Date, [String: Any])] = []
        for sample in (samples as? [HKQuantitySample]) ?? [] where sample.startDate <= now {
          let rawVal = sample.quantity.doubleValue(for: .percent())
          guard rawVal.isFinite, rawVal > 0.0 else { continue }
          let normalized = rawVal <= 1.0 ? rawVal * 100.0 : rawVal
          guard normalized >= 1.0, normalized <= 75.0 else { continue }
          let roundedPct = (normalized * 100.0).rounded() / 100.0
          items.append((
            sample.startDate,
            [
              "uuid": sample.uuid.uuidString,
              "kind": "bodyFat",
              "date": ymdFormatter.string(from: sample.startDate),
              "time": hmFormatter.string(from: sample.startDate),
              "value": roundedPct,
              "sourceName": sample.sourceRevision.source.name,
            ]
          ))
        }
        lock.lock()
        collected.append(contentsOf: items)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    // 3. 血压（HKCorrelation 成对提取收缩压与舒张压，按上海时间 <12:00 划分晨间/夜间）
    if let bpCorrelationType = HKCorrelationType.correlationType(forIdentifier: .bloodPressure),
       let systolicType = HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic),
       let diastolicType = HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic) {
      group.enter()
      let query = HKSampleQuery(
        sampleType: bpCorrelationType,
        predicate: predicate,
        limit: 180,
        sortDescriptors: [sortDescriptor]
      ) { _, samples, _ in
        let ymdFormatter = Self.makeShanghaiFormatter(format: "yyyy-MM-dd")
        let hmFormatter = Self.makeShanghaiFormatter(format: "HH:mm")
        let localCalendar = Self.shanghaiCalendar
        var items: [(Date, [String: Any])] = []
        for correlation in (samples as? [HKCorrelation]) ?? [] where correlation.startDate <= now {
          guard let sysSample = correlation.objects(for: systolicType).first as? HKQuantitySample,
                let diaSample = correlation.objects(for: diastolicType).first as? HKQuantitySample else {
            continue
          }
          let sysRaw = sysSample.quantity.doubleValue(for: .millimeterOfMercury())
          let diaRaw = diaSample.quantity.doubleValue(for: .millimeterOfMercury())
          guard sysRaw.isFinite, diaRaw.isFinite else { continue }
          let systolic = Int(sysRaw.rounded())
          let diastolic = Int(diaRaw.rounded())
          guard (40...300).contains(systolic),
                (20...220).contains(diastolic),
                systolic > diastolic else { continue }
          let shanghaiHour = localCalendar.component(.hour, from: correlation.startDate)
          let period = shanghaiHour < 12 ? "morning" : "evening"
          items.append((
            correlation.startDate,
            [
              "uuid": correlation.uuid.uuidString,
              "kind": "bloodPressure",
              "date": ymdFormatter.string(from: correlation.startDate),
              "time": hmFormatter.string(from: correlation.startDate),
              "systolic": systolic,
              "diastolic": diastolic,
              "period": period,
              "sourceName": correlation.sourceRevision.source.name,
            ]
          ))
        }
        lock.lock()
        collected.append(contentsOf: items)
        lock.unlock()
        group.leave()
      }
      healthStore.execute(query)
    }

    group.notify(queue: .main) {
      let sortedPayloads = collected
        .sorted { $0.date > $1.date }
        .map(\.payload)
      result(["samples": sortedPayloads])
    }
  }

  // MARK: - 上海时区日期工具与运动类型中文映射

  /// 解析 `YYYY-MM-DD` 字符串并生成上海时区 `[00:00:00+08:00, +24h)` 起止区间。
  private static func shanghaiDayWindow(for ymd: String) -> (start: Date, end: Date)? {
    let parts = ymd.split(separator: "-")
    guard parts.count == 3,
          parts[0].count == 4,
          parts[1].count == 2,
          parts[2].count == 2,
          let year = Int(parts[0]),
          let month = Int(parts[1]),
          let day = Int(parts[2]) else {
      return nil
    }
    let calendar = shanghaiCalendar
    var components = DateComponents()
    components.calendar = calendar
    components.timeZone = shanghaiTimeZone
    components.year = year
    components.month = month
    components.day = day
    components.hour = 0
    components.minute = 0
    components.second = 0
    guard let start = calendar.date(from: components),
          calendar.component(.year, from: start) == year,
          calendar.component(.month, from: start) == month,
          calendar.component(.day, from: start) == day,
          let end = calendar.date(byAdding: .day, value: 1, to: start) else {
      return nil
    }
    return (start, end)
  }

  private static func makeShanghaiFormatter(format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.calendar = shanghaiCalendar
    formatter.timeZone = shanghaiTimeZone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    return formatter
  }

  /// 将 `HKWorkoutActivityType` 映射为前端稳定类型标识与温和自然的中文名称。
  private static func describeWorkoutActivity(
    _ type: HKWorkoutActivityType
  ) -> (code: String, label: String) {
    switch type {
    case .traditionalStrengthTraining, .functionalStrengthTraining:
      return ("strength_training", "力量训练")
    case .running, .trackAndField:
      return ("running", "跑步")
    case .walking:
      return ("walking", "步行")
    case .cycling, .handCycling:
      return ("cycling", "骑行")
    case .swimming, .waterFitness:
      return ("swimming", "游泳")
    case .highIntensityIntervalTraining:
      return ("hiit", "高强度间歇")
    case .yoga, .mindAndBody:
      return ("yoga", "瑜伽")
    case .pilates:
      return ("pilates", "普拉提")
    case .coreTraining:
      return ("core_training", "核心训练")
    case .hiking:
      return ("hiking", "徒步")
    case .elliptical:
      return ("elliptical", "椭圆机")
    case .rowing:
      return ("rowing", "划船")
    case .stairClimbing, .stairs, .stepTraining:
      return ("stair_climbing", "爬楼踏步")
    case .jumpRope:
      return ("jump_rope", "跳绳")
    case .dance, .cardioDance, .socialDance:
      return ("dance", "舞蹈")
    case .badminton:
      return ("badminton", "羽毛球")
    case .tennis, .tableTennis:
      return ("racket_sport", "球拍运动")
    case .basketball:
      return ("basketball", "篮球")
    case .soccer:
      return ("soccer", "足球")
    case .flexibility, .cooldown, .preparationAndRecovery:
      return ("flexibility", "柔韧拉伸")
    case .mixedCardio, .crossTraining:
      return ("mixed_cardio", "综合有氧")
    default:
      return ("workout", "体能训练")
    }
  }
}
