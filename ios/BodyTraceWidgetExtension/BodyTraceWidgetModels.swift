import Foundation
import WidgetKit

/// App Group 桌面与锁屏小组件脱敏快照数据模型（严格对齐 `bodytrace.widget.snapshot.v1` JSON 契约）。
///
/// 安全约束：仅包含可公开渲染的数字摘要与时段短提示，绝不存储 Token、AI Key、用户 ID 或联系方式。
struct BodyTraceWidgetSnapshot: Codable, Equatable {
  let version: Int
  let isAuthenticated: Bool
  let bizDate: String
  let consumedKcal: Int
  let goalKcal: Int
  let remainingKcal: Int
  let proteinG: Double
  let goalProteinG: Double
  let carbsG: Double
  let goalCarbsG: Double
  let fatG: Double
  let goalFatG: Double
  let supplementDone: Int
  let supplementPlanned: Int
  let nextSupplementHint: String
  let latestWeightKg: Double?
  let targetWeightKg: Double?
  let weightDeltaToGoalKg: Double?
  let hasCalorieBalance: Bool
  let totalBurnedKcal: Int?
  let activeBurnedKcal: Int?
  let calorieBalanceKcal: Int?
  let steps: Int?
  let updatedAtUtc: String

  /// 是否因跨过上海零点（`Asia/Shanghai` `00:00`）而触发了新一日零值重置。
  var isMidnightReset: Bool = false

  enum CodingKeys: String, CodingKey {
    case version
    case isAuthenticated
    case bizDate
    case consumedKcal
    case goalKcal
    case remainingKcal
    case proteinG
    case goalProteinG
    case carbsG
    case goalCarbsG
    case fatG
    case goalFatG
    case supplementDone
    case supplementPlanned
    case nextSupplementHint
    case latestWeightKg
    case targetWeightKg
    case weightDeltaToGoalKg
    case hasCalorieBalance
    case totalBurnedKcal
    case activeBurnedKcal
    case calorieBalanceKcal
    case steps
    case updatedAtUtc
  }

  init(
    version: Int = 1,
    isAuthenticated: Bool,
    bizDate: String,
    consumedKcal: Int,
    goalKcal: Int,
    remainingKcal: Int,
    proteinG: Double,
    goalProteinG: Double,
    carbsG: Double,
    goalCarbsG: Double,
    fatG: Double,
    goalFatG: Double,
    supplementDone: Int,
    supplementPlanned: Int,
    nextSupplementHint: String,
    latestWeightKg: Double?,
    targetWeightKg: Double?,
    weightDeltaToGoalKg: Double?,
    hasCalorieBalance: Bool,
    totalBurnedKcal: Int?,
    activeBurnedKcal: Int?,
    calorieBalanceKcal: Int?,
    steps: Int?,
    updatedAtUtc: String,
    isMidnightReset: Bool = false
  ) {
    self.version = version
    self.isAuthenticated = isAuthenticated
    self.bizDate = bizDate
    self.consumedKcal = consumedKcal
    self.goalKcal = goalKcal
    self.remainingKcal = remainingKcal
    self.proteinG = proteinG
    self.goalProteinG = goalProteinG
    self.carbsG = carbsG
    self.goalCarbsG = goalCarbsG
    self.fatG = fatG
    self.goalFatG = goalFatG
    self.supplementDone = supplementDone
    self.supplementPlanned = supplementPlanned
    self.nextSupplementHint = nextSupplementHint
    self.latestWeightKg = latestWeightKg
    self.targetWeightKg = targetWeightKg
    self.weightDeltaToGoalKg = weightDeltaToGoalKg
    self.hasCalorieBalance = hasCalorieBalance
    self.totalBurnedKcal = totalBurnedKcal
    self.activeBurnedKcal = activeBurnedKcal
    self.calorieBalanceKcal = calorieBalanceKcal
    self.steps = steps
    self.updatedAtUtc = updatedAtUtc
    self.isMidnightReset = isMidnightReset
  }

  /// 兼容 JSON 中整型与浮点型混编数值的稳健解码器。
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    version = container.decodeFlexibleInt(forKey: .version) ?? 1
    isAuthenticated = (try? container.decodeIfPresent(Bool.self, forKey: .isAuthenticated)) ?? false
    bizDate = (try? container.decodeIfPresent(String.self, forKey: .bizDate)) ?? ""
    consumedKcal = container.decodeFlexibleInt(forKey: .consumedKcal) ?? 0
    let decodedGoal = container.decodeFlexibleInt(forKey: .goalKcal) ?? 1800
    goalKcal = max(decodedGoal, 0)
    remainingKcal = container.decodeFlexibleInt(forKey: .remainingKcal) ?? max(decodedGoal - consumedKcal, 0)
    proteinG = container.decodeFlexibleDouble(forKey: .proteinG) ?? 0
    goalProteinG = container.decodeFlexibleDouble(forKey: .goalProteinG) ?? 120
    carbsG = container.decodeFlexibleDouble(forKey: .carbsG) ?? 0
    goalCarbsG = container.decodeFlexibleDouble(forKey: .goalCarbsG) ?? 200
    fatG = container.decodeFlexibleDouble(forKey: .fatG) ?? 0
    goalFatG = container.decodeFlexibleDouble(forKey: .goalFatG) ?? 55
    supplementDone = max(container.decodeFlexibleInt(forKey: .supplementDone) ?? 0, 0)
    supplementPlanned = max(container.decodeFlexibleInt(forKey: .supplementPlanned) ?? 0, 0)
    nextSupplementHint = (try? container.decodeIfPresent(String.self, forKey: .nextSupplementHint)) ?? ""
    latestWeightKg = container.decodeFlexibleDouble(forKey: .latestWeightKg)
    targetWeightKg = container.decodeFlexibleDouble(forKey: .targetWeightKg)
    weightDeltaToGoalKg = container.decodeFlexibleDouble(forKey: .weightDeltaToGoalKg)
    hasCalorieBalance = (try? container.decodeIfPresent(Bool.self, forKey: .hasCalorieBalance)) ?? false
    totalBurnedKcal = container.decodeFlexibleInt(forKey: .totalBurnedKcal)
    activeBurnedKcal = container.decodeFlexibleInt(forKey: .activeBurnedKcal)
    calorieBalanceKcal = container.decodeFlexibleInt(forKey: .calorieBalanceKcal)
    steps = container.decodeFlexibleInt(forKey: .steps)
    updatedAtUtc = (try? container.decodeIfPresent(String.self, forKey: .updatedAtUtc)) ?? ""
    isMidnightReset = false
  }

  /// 执行登录态校验与 `Asia/Shanghai` 跨天零点自动重置保护。
  func resolved(for now: Date) -> BodyTraceWidgetSnapshot {
    guard isAuthenticated else { return Self.unauthenticated }
    let currentYmd = BodyTraceShanghaiClock.ymdString(for: now)
    guard !bizDate.isEmpty, bizDate != currentYmd else {
      return self
    }
    // 已跨过上海零点但宿主 App 尚未打开：自动清零当日摄入与打卡计数，保留目标与最新体重。
    return BodyTraceWidgetSnapshot(
      version: version,
      isAuthenticated: true,
      bizDate: currentYmd,
      consumedKcal: 0,
      goalKcal: goalKcal,
      remainingKcal: goalKcal,
      proteinG: 0,
      goalProteinG: goalProteinG,
      carbsG: 0,
      goalCarbsG: goalCarbsG,
      fatG: 0,
      goalFatG: goalFatG,
      supplementDone: 0,
      supplementPlanned: supplementPlanned,
      nextSupplementHint: "新的一天 · 轻点记录第一餐",
      latestWeightKg: latestWeightKg,
      targetWeightKg: targetWeightKg,
      weightDeltaToGoalKg: weightDeltaToGoalKg,
      hasCalorieBalance: false,
      totalBurnedKcal: nil,
      activeBurnedKcal: nil,
      calorieBalanceKcal: nil,
      steps: nil,
      updatedAtUtc: updatedAtUtc,
      isMidnightReset: true
    )
  }

  /// 热量摄入进度（0.0...1.0）。
  var calorieProgress: Double {
    guard goalKcal > 0 else { return 0.0 }
    return min(max(Double(consumedKcal) / Double(goalKcal), 0.0), 1.0)
  }

  /// 补剂打卡完成进度（0.0...1.0）。
  var supplementProgress: Double {
    guard supplementPlanned > 0 else { return 0.0 }
    return min(max(Double(supplementDone) / Double(supplementPlanned), 0.0), 1.0)
  }

  /// 未登录或已清空状态占位快照。
  static let unauthenticated = BodyTraceWidgetSnapshot(
    isAuthenticated: false,
    bizDate: "",
    consumedKcal: 0,
    goalKcal: 1800,
    remainingKcal: 1800,
    proteinG: 0,
    goalProteinG: 120,
    carbsG: 0,
    goalCarbsG: 200,
    fatG: 0,
    goalFatG: 55,
    supplementDone: 0,
    supplementPlanned: 0,
    nextSupplementHint: "",
    latestWeightKg: nil,
    targetWeightKg: nil,
    weightDeltaToGoalKg: nil,
    hasCalorieBalance: false,
    totalBurnedKcal: nil,
    activeBurnedKcal: nil,
    calorieBalanceKcal: nil,
    steps: nil,
    updatedAtUtc: ""
  )

  /// 系统小组件画廊（Widget Gallery）添加预览示例数据。
  static var previewSample: BodyTraceWidgetSnapshot {
    BodyTraceWidgetSnapshot(
      isAuthenticated: true,
      bizDate: BodyTraceShanghaiClock.ymdString(for: Date()),
      consumedKcal: 1420,
      goalKcal: 1900,
      remainingKcal: 480,
      proteinG: 112,
      goalProteinG: 135,
      carbsG: 148,
      goalCarbsG: 210,
      fatG: 42,
      goalFatG: 58,
      supplementDone: 3,
      supplementPlanned: 5,
      nextSupplementHint: "睡前 · 甘氨酸镁",
      latestWeightKg: 68.4,
      targetWeightKg: 65.0,
      weightDeltaToGoalKg: 3.4,
      hasCalorieBalance: true,
      totalBurnedKcal: 1860,
      activeBurnedKcal: 340,
      calorieBalanceKcal: -440,
      steps: 7840,
      updatedAtUtc: ""
    )
  }
}

private extension KeyedDecodingContainer {
  func decodeFlexibleInt(forKey key: Key) -> Int? {
    if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
      return intVal
    }
    if let doubleVal = try? decodeIfPresent(Double.self, forKey: key), doubleVal.isFinite {
      return Int(doubleVal.rounded())
    }
    return nil
  }

  func decodeFlexibleDouble(forKey key: Key) -> Double? {
    if let doubleVal = try? decodeIfPresent(Double.self, forKey: key), doubleVal.isFinite {
      return doubleVal
    }
    if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
      return Double(intVal)
    }
    return nil
  }
}

/// 锚定 `Asia/Shanghai`（UTC+8）的业务日历辅助工具。
enum BodyTraceShanghaiClock {
  static let timeZone: TimeZone =
    TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!

  static var calendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    return cal
  }

  /// 计算指定时刻在上海时区下的 `YYYY-MM-DD` 业务日期。
  static func ymdString(for date: Date) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = timeZone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }

  /// 计算下一个上海零点（`00:00:05+08:00`），用于驱动跨天自动刷新时间线。
  static func nextMidnightRefreshDate(after date: Date) -> Date {
    let cal = calendar
    let todayStart = cal.startOfDay(for: date)
    let tomorrowStart = cal.date(byAdding: .day, value: 1, to: todayStart) ?? date.addingTimeInterval(3600)
    return tomorrowStart.addingTimeInterval(5)
  }
}

/// App Group 存储读取器与通用 WidgetKit 时间线提供者。
struct BodyTraceWidgetEntry: TimelineEntry {
  let date: Date
  let snapshot: BodyTraceWidgetSnapshot
}

struct BodyTraceTimelineProvider: TimelineProvider {
  static let appGroupIdentifier = "group.com.aigcwe.bodytrace"
  static let snapshotStorageKey = "bodytrace.widget.snapshot.v1"

  func placeholder(in context: Context) -> BodyTraceWidgetEntry {
    BodyTraceWidgetEntry(date: Date(), snapshot: .previewSample)
  }

  func getSnapshot(in context: Context, completion: @escaping (BodyTraceWidgetEntry) -> Void) {
    let now = Date()
    if context.isPreview {
      let stored = Self.loadRawSnapshot()?.resolved(for: now)
      let display = (stored?.isAuthenticated == true) ? stored! : .previewSample
      completion(BodyTraceWidgetEntry(date: now, snapshot: display))
      return
    }
    let resolved = Self.loadRawSnapshot()?.resolved(for: now) ?? .unauthenticated
    completion(BodyTraceWidgetEntry(date: now, snapshot: resolved))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BodyTraceWidgetEntry>) -> Void) {
    let now = Date()
    let raw = Self.loadRawSnapshot()
    let currentSnapshot = raw?.resolved(for: now) ?? .unauthenticated
    var entries: [BodyTraceWidgetEntry] = [
      BodyTraceWidgetEntry(date: now, snapshot: currentSnapshot),
    ]

    // 预排上海零点跨天条目：即使夜间不打开 App，零点一到桌面小组件也会立即归零为「新的一天」。
    let nextMidnight = BodyTraceShanghaiClock.nextMidnightRefreshDate(after: now)
    if let raw = raw, raw.isAuthenticated {
      let midnightSnapshot = raw.resolved(for: nextMidnight)
      entries.append(BodyTraceWidgetEntry(date: nextMidnight, snapshot: midnightSnapshot))
    }

    let periodicRefresh = now.addingTimeInterval(30 * 60)
    let reloadDate = min(periodicRefresh, nextMidnight)
    completion(Timeline(entries: entries, policy: .after(reloadDate)))
  }

  private static func loadRawSnapshot() -> BodyTraceWidgetSnapshot? {
    guard let defaults = UserDefaults(suiteName: appGroupIdentifier),
          let jsonString = defaults.string(forKey: snapshotStorageKey),
          let data = jsonString.data(using: .utf8) else {
      return nil
    }
    return try? JSONDecoder().decode(BodyTraceWidgetSnapshot.self, from: data)
  }
}
