import AppIntents
import Foundation
import UIKit
import WidgetKit

/// 四餐（早/午/晚/加餐）打卡布尔点阵模型。
struct BodyTraceBuddyMealSlots: Codable, Equatable {
  let breakfast: Bool
  let lunch: Bool
  let dinner: Bool
  let snack: Bool

  static let empty = BodyTraceBuddyMealSlots(
    breakfast: false,
    lunch: false,
    dinner: false,
    snack: false
  )

  var asArray: [Bool] { [breakfast, lunch, dinner, snack] }
}

/// 收到的最新未读饭搭子提醒纸条。
struct BodyTraceBuddyIncomingNudge: Codable, Equatable {
  let id: String
  let senderName: String
  let presetKey: String
  let message: String
  let createdAtUtc: String
}

/// 单人当日脱敏饮食摘要（严格遵守搭子的餐照与热量隐私开关）。
struct BodyTraceBuddyPerson: Codable, Equatable {
  let displayName: String
  let mealSlots: BodyTraceBuddyMealSlots
  let mealsCount: Int
  let consumedKcal: Int?
  let goalKcal: Int?
  let remainingKcal: Int?
  let caloriesShared: Bool
  let photosShared: Bool
  let latestMealType: String?
  let latestMealLabel: String?
  let latestFoodName: String?
  let latestMealKcal: Int?
  let latestTimeHHmm: String?
  let latestThumbKey: String?

  var progress: Double {
    if caloriesShared, let c = consumedKcal, let g = goalKcal, g > 0 {
      return min(max(Double(c) / Double(g), 0.0), 1.0)
    }
    return min(max(Double(mealsCount) / 4.0, 0.0), 1.0)
  }

  /// 跨上海午夜自动归零，保留昵称、目标与隐私配置。
  func midnightReset() -> BodyTraceBuddyPerson {
    BodyTraceBuddyPerson(
      displayName: displayName,
      mealSlots: .empty,
      mealsCount: 0,
      consumedKcal: caloriesShared ? 0 : nil,
      goalKcal: caloriesShared ? goalKcal : nil,
      remainingKcal: caloriesShared ? goalKcal : nil,
      caloriesShared: caloriesShared,
      photosShared: photosShared,
      latestMealType: nil,
      latestMealLabel: nil,
      latestFoodName: nil,
      latestMealKcal: nil,
      latestTimeHHmm: nil,
      latestThumbKey: nil
    )
  }
}

/// 饭搭子共享桌面小组件完整脱敏快照（对齐 `bodytrace.widget.buddy.v1`）。
struct BodyTraceBuddyWidgetSnapshot: Codable, Equatable {
  let version: Int
  let isAuthenticated: Bool
  let isBound: Bool
  let bizDate: String
  let streakDays: Int
  let needsRemindBuddy: Bool
  let cooldownUntilUtc: String?
  let incomingNudge: BodyTraceBuddyIncomingNudge?
  let buddy: BodyTraceBuddyPerson?
  let me: BodyTraceBuddyPerson
  let updatedAtUtc: String

  var isMidnightReset: Bool = false

  enum CodingKeys: String, CodingKey {
    case version
    case isAuthenticated
    case isBound
    case bizDate
    case streakDays
    case needsRemindBuddy
    case cooldownUntilUtc
    case incomingNudge
    case buddy
    case me
    case updatedAtUtc
  }

  func cooldownEndDate() -> Date? {
    guard let raw = cooldownUntilUtc, !raw.isEmpty else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let target = formatter.date(from: raw) {
      return target
    }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: raw)
  }

  func isCoolingDown(at now: Date) -> Bool {
    guard let target = cooldownEndDate() else { return false }
    return target > now
  }

  /// 执行登录态与 `Asia/Shanghai` 跨午夜自动归零保护。
  func resolved(for now: Date) -> BodyTraceBuddyWidgetSnapshot {
    guard isAuthenticated else { return Self.unauthenticated }
    let currentYmd = BodyTraceShanghaiClock.ymdString(for: now)
    guard !bizDate.isEmpty, bizDate != currentYmd else {
      return self
    }
    return BodyTraceBuddyWidgetSnapshot(
      version: version,
      isAuthenticated: true,
      isBound: isBound,
      bizDate: currentYmd,
      streakDays: streakDays,
      needsRemindBuddy: false,
      cooldownUntilUtc: nil,
      incomingNudge: nil,
      buddy: buddy?.midnightReset(),
      me: me.midnightReset(),
      updatedAtUtc: updatedAtUtc,
      isMidnightReset: true
    )
  }

  static let unauthenticated = BodyTraceBuddyWidgetSnapshot(
    version: 1,
    isAuthenticated: false,
    isBound: false,
    bizDate: "",
    streakDays: 0,
    needsRemindBuddy: false,
    cooldownUntilUtc: nil,
    incomingNudge: nil,
    buddy: nil,
    me: BodyTraceBuddyPerson(
      displayName: "我",
      mealSlots: .empty,
      mealsCount: 0,
      consumedKcal: 0,
      goalKcal: 1800,
      remainingKcal: 1800,
      caloriesShared: true,
      photosShared: true,
      latestMealType: nil,
      latestMealLabel: nil,
      latestFoodName: nil,
      latestMealKcal: nil,
      latestTimeHHmm: nil,
      latestThumbKey: nil
    ),
    updatedAtUtc: ""
  )

  /// 系统小组件画廊预览示例（严格对齐方案 A 手账双栏明信片）。
  static var previewSample: BodyTraceBuddyWidgetSnapshot {
    BodyTraceBuddyWidgetSnapshot(
      version: 1,
      isAuthenticated: true,
      isBound: true,
      bizDate: BodyTraceShanghaiClock.ymdString(for: Date()),
      streakDays: 12,
      needsRemindBuddy: false,
      cooldownUntilUtc: nil,
      incomingNudge: nil,
      buddy: BodyTraceBuddyPerson(
        displayName: "林小满",
        mealSlots: BodyTraceBuddyMealSlots(
          breakfast: true,
          lunch: true,
          dinner: false,
          snack: false
        ),
        mealsCount: 2,
        consumedKcal: 1120,
        goalKcal: 1650,
        remainingKcal: 530,
        caloriesShared: true,
        photosShared: true,
        latestMealType: "lunch",
        latestMealLabel: "午餐",
        latestFoodName: "牛油果烤鸡沙拉",
        latestMealKcal: 485,
        latestTimeHHmm: "12:18",
        latestThumbKey: nil
      ),
      me: BodyTraceBuddyPerson(
        displayName: "我",
        mealSlots: BodyTraceBuddyMealSlots(
          breakfast: true,
          lunch: true,
          dinner: false,
          snack: true
        ),
        mealsCount: 3,
        consumedKcal: 1320,
        goalKcal: 1800,
        remainingKcal: 480,
        caloriesShared: true,
        photosShared: true,
        latestMealType: "snack",
        latestMealLabel: "加餐",
        latestFoodName: "蓝莓希腊酸奶碗",
        latestMealKcal: 210,
        latestTimeHHmm: "15:20",
        latestThumbKey: nil
      ),
      updatedAtUtc: ""
    )
  }
}

/// 饭搭子小组件时间线条目（携带已预加载至内存的本地缩略图 `UIImage`，规避渲染线程磁盘阻塞）。
struct BodyTraceBuddyWidgetEntry: TimelineEntry {
  let date: Date
  let snapshot: BodyTraceBuddyWidgetSnapshot
  let buddyImage: UIImage?
  let meImage: UIImage?
  var justRefreshed: Bool = false
}

/// 加载小组件扩展内置的写实白边食物贴纸（无餐照或对方关闭餐照共享时无缝降级）。
enum BodyTraceWidgetStickerLoader {
  static func sticker(forMealType mealType: String?) -> UIImage? {
    let resource: String
    switch mealType {
    case "breakfast":
      resource = "sticker_bun"
    case "dinner":
      resource = "sticker_salmon"
    case "snack":
      resource = "sticker_snack"
    default:
      resource = "sticker_salad"
    }
    guard let path = Bundle.main.path(forResource: resource, ofType: "png") else {
      return nil
    }
    return UIImage(contentsOfFile: path)
  }
}

/// 饭搭子小组件时间线提供者：读取 App Group 快照，定时回源拉取并排期上海午夜归零。
struct BodyTraceBuddyTimelineProvider: TimelineProvider {
  func placeholder(in context: Context) -> BodyTraceBuddyWidgetEntry {
    BodyTraceBuddyWidgetEntry(
      date: Date(),
      snapshot: .previewSample,
      buddyImage: nil,
      meImage: nil
    )
  }

  func getSnapshot(
    in context: Context,
    completion: @escaping (BodyTraceBuddyWidgetEntry) -> Void
  ) {
    let now = Date()
    if context.isPreview {
      let stored = Self.loadRawSnapshot()?.resolved(for: now)
      let display = (stored?.isAuthenticated == true) ? stored! : .previewSample
      completion(Self.buildEntry(date: now, snapshot: display))
      return
    }
    let resolved = Self.loadRawSnapshot()?.resolved(for: now) ?? .unauthenticated
    completion(Self.buildEntry(date: now, snapshot: resolved))
  }

  func getTimeline(
    in context: Context,
    completion: @escaping (Timeline<BodyTraceBuddyWidgetEntry>) -> Void
  ) {
    let finishTimeline: () -> Void = {
      let now = Date()
      let raw = Self.loadRawSnapshot()
      let current = raw?.resolved(for: now) ?? .unauthenticated
      let manualAt = BodyTraceBuddySharedStore.lastManualRefreshDate()
      let showJustRefreshed = manualAt.map { now.timeIntervalSince($0) >= -1.0 && now.timeIntervalSince($0) < 2.2 } ?? false

      var entries: [BodyTraceBuddyWidgetEntry] = [
        Self.buildEntry(date: now, snapshot: current, justRefreshed: showJustRefreshed),
      ]

      let nextMidnight = BodyTraceShanghaiClock.nextMidnightRefreshDate(after: now)
      if showJustRefreshed, let manualAt = manualAt {
        let resetDate = max(now.addingTimeInterval(0.8), manualAt.addingTimeInterval(2.5))
        if resetDate < nextMidnight {
          // 2.5 秒后自动从绿色「✓」平滑切回「↻」，零额外网络开销。
          entries.append(Self.buildEntry(date: resetDate, snapshot: current, justRefreshed: false))
        }
      }

      if let cooldownEnd = current.cooldownEndDate(),
         cooldownEnd > now,
         cooldownEnd < nextMidnight {
        // 冷却到期时间点排入时间线，零网络开销准点将「✓ 已提醒」恢复为「提醒 TA ✦」。
        entries.append(Self.buildEntry(date: cooldownEnd, snapshot: current, justRefreshed: false))
      }

      if let raw = raw, raw.isAuthenticated {
        let midnight = raw.resolved(for: nextMidnight)
        entries.append(
          BodyTraceBuddyWidgetEntry(
            date: nextMidnight,
            snapshot: midnight,
            buddyImage: nil,
            meImage: nil,
            justRefreshed: false
          )
        )
      }

      entries.sort { $0.date < $1.date }
      let periodic = now.addingTimeInterval(30 * 60)
      completion(Timeline(entries: entries, policy: .after(min(periodic, nextMidnight))))
    }

    // 若 Shared Keychain 中存在受限令牌且快照距今超过 10 分钟，主动拉取最新双人摘要兜底静默推送。
    // 传入 reloadWidget: false 避免在 getTimeline 内部再次调用 reloadTimelines 消耗每日预算。
    if BodyTraceBuddySharedStore.loadCredentials() != nil, Self.isSnapshotStale(thresholdSec: 600) {
      BodyTraceBuddySharedStore.fetchAndPersistSnapshot(reloadWidget: false) { _ in
        finishTimeline()
      }
    } else {
      finishTimeline()
    }
  }

  private static func loadRawSnapshot() -> BodyTraceBuddyWidgetSnapshot? {
    guard let json = BodyTraceBuddySharedStore.readSnapshotJson(),
          let data = json.data(using: .utf8) else {
      return nil
    }
    return try? JSONDecoder().decode(BodyTraceBuddyWidgetSnapshot.self, from: data)
  }

  private static func isSnapshotStale(thresholdSec: TimeInterval) -> Bool {
    guard let raw = loadRawSnapshot(), !raw.updatedAtUtc.isEmpty else { return true }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let updated = formatter.date(from: raw.updatedAtUtc) {
      return Date().timeIntervalSince(updated) >= thresholdSec
    }
    formatter.formatOptions = [.withInternetDateTime]
    if let updated = formatter.date(from: raw.updatedAtUtc) {
      return Date().timeIntervalSince(updated) >= thresholdSec
    }
    return true
  }

  private static func buildEntry(
    date: Date,
    snapshot: BodyTraceBuddyWidgetSnapshot,
    justRefreshed: Bool = false
  ) -> BodyTraceBuddyWidgetEntry {
    let buddyHasThumb = snapshot.buddy?.photosShared == true
      && !(snapshot.buddy?.latestThumbKey ?? "").isEmpty
    let buddyImg: UIImage? = (!snapshot.isMidnightReset && buddyHasThumb)
      ? BodyTraceBuddySharedStore.loadThumbnailImage(named: BodyTraceBuddySharedStore.buddyThumbFileName)
      : nil
    let meHasThumb = snapshot.me.photosShared
      && !(snapshot.me.latestThumbKey ?? "").isEmpty
    let meImg: UIImage? = (!snapshot.isMidnightReset && meHasThumb)
      ? BodyTraceBuddySharedStore.loadThumbnailImage(named: BodyTraceBuddySharedStore.meThumbFileName)
      : nil
    return BodyTraceBuddyWidgetEntry(
      date: date,
      snapshot: snapshot,
      buddyImage: buddyImg,
      meImage: meImg,
      justRefreshed: justRefreshed
    )
  }
}

/// iOS 17+ 桌面原位一键发送温和提醒打卡的 WidgetKit `AppIntent`（无需打开 App）。
@available(iOSApplicationExtension 17.0, *)
struct SendBuddyNudgeIntent: AppIntent {
  static var title: LocalizedStringResource = "提醒饭搭子打卡"
  static var description = IntentDescription("向绑定的 1 对 1 饭搭子发送一条温和打卡提醒。")

  @Parameter(title: "提醒预设")
  var presetKey: String

  init() {
    self.presetKey = "remind_meal"
  }

  init(presetKey: String) {
    self.presetKey = presetKey
  }

  func perform() async throws -> some IntentResult {
    let key = presetKey.isEmpty ? "remind_meal" : presetKey
    await withCheckedContinuation { continuation in
      BodyTraceBuddySharedStore.sendWidgetNudge(presetKey: key) { _ in
        continuation.resume()
      }
    }
    return .result()
  }
}

/// iOS 17+ 桌面原位手动刷新按钮 `AppIntent`：不打开 App，直接通过受限 `X-Widget-Token` 拉取最新双人快照。
@available(iOSApplicationExtension 17.0, *)
struct RefreshBuddyWidgetIntent: AppIntent {
  static var title: LocalizedStringResource = "刷新饭搭子食光"
  static var description = IntentDescription("立即从服务端同步最新的双人今日饮食与打卡状态。")

  func perform() async throws -> some IntentResult {
    await withCheckedContinuation { continuation in
      BodyTraceBuddySharedStore.fetchAndPersistSnapshot(reloadWidget: false) { ok in
        if ok {
          BodyTraceBuddySharedStore.recordManualRefreshSuccess()
        }
        BodyTraceBuddySharedStore.reloadBuddyWidget()
        continuation.resume()
      }
    }
    return .result()
  }
}
