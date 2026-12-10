import Foundation
import Security
import UIKit
import WidgetKit

/// 主应用（`Runner`）与小组件扩展（`BodyTraceWidgetExtension`）共享的饭搭子数据、缩略图与受限 Keychain 存储。
///
/// 安全约束：
/// 1. 绝不向 App Group `UserDefaults` 写入主账号 Bearer Token 或 AI API Key；
/// 2. 仅限访问搭子小组件两个受限接口的 `widgetToken` 与服务端 `baseUrl` 存于硬件加密的 Shared Keychain
///    （`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`），登出/解绑/401/注销时立即销毁；
/// 3. 餐照缩略图以 ≤ 240px 低体积 JPEG 缓存在 App Group 沙盒 `buddy_thumbs/` 目录，关闭餐照或清场时物理删除。
enum BodyTraceBuddySharedStore {
  static let appGroupIdentifier = "group.com.aigcwe.bodytrace"
  static let snapshotStorageKey = "bodytrace.widget.buddy.v1"
  static let thumbMetaStorageKey = "bodytrace.widget.buddy.thumb_urls.v1"
  static let buddyThumbCacheKey = "bodytrace.widget.buddy.thumb_key.buddy.v1"
  static let meThumbCacheKey = "bodytrace.widget.buddy.thumb_key.me.v1"
  static let manualRefreshTsKey = "bodytrace.widget.buddy.manual_refresh_ts.v1"
  static let buddyWidgetKind = "BodyTraceBuddyWidget"

  static let buddyThumbFileName = "buddy_latest.jpg"
  static let meThumbFileName = "me_latest.jpg"

  private static let keychainService = "com.aigcwe.bodytrace.buddy_widget"
  private static let keychainAccountToken = "widget_token"
  private static let keychainAccountBaseUrl = "api_base_url"
  private static let keychainGroupSuffix = "com.aigcwe.bodytrace.buddy"
  private static let cachedAccessGroup: String? = resolveAccessGroupOnce()

  // MARK: - App Group 脱敏快照读写

  static func writeSnapshotJson(_ json: String) -> Bool {
    guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return false }
    defaults.set(json, forKey: snapshotStorageKey)
    return true
  }

  static func readSnapshotJson() -> String? {
    guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return nil }
    return defaults.string(forKey: snapshotStorageKey)
  }

  static func clearAll() {
    if let defaults = UserDefaults(suiteName: appGroupIdentifier) {
      defaults.removeObject(forKey: snapshotStorageKey)
      defaults.removeObject(forKey: thumbMetaStorageKey)
      defaults.removeObject(forKey: buddyThumbCacheKey)
      defaults.removeObject(forKey: meThumbCacheKey)
      defaults.removeObject(forKey: manualRefreshTsKey)
    }
    deleteThumbnailFile(named: buddyThumbFileName)
    deleteThumbnailFile(named: meThumbFileName)
    clearCredentials()
    reloadBuddyWidget()
  }

  static func reloadBuddyWidget() {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadTimelines(ofKind: buddyWidgetKind)
    }
  }

  /// 记录一次桌面手动刷新成功时间，驱动小组件展示 2.5 秒「↻ → ✓ → ↻」原生动效反馈。
  static func recordManualRefreshSuccess(at date: Date = Date()) {
    guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return }
    defaults.set(date.timeIntervalSince1970, forKey: manualRefreshTsKey)
  }

  static func lastManualRefreshDate() -> Date? {
    guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else { return nil }
    let ts = defaults.double(forKey: manualRefreshTsKey)
    return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
  }

  // MARK: - App Group 缩略图沙盒管理（WidgetKit 无法直接用 AsyncImage，必须落盘本地图）

  private static func thumbsDirectoryURL() -> URL? {
    guard let container = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: appGroupIdentifier
    ) else { return nil }
    let dir = container.appendingPathComponent("buddy_thumbs", isDirectory: true)
    if !FileManager.default.fileExists(atPath: dir.path) {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    return dir
  }

  static func thumbnailFileURL(named fileName: String) -> URL? {
    guard let dir = thumbsDirectoryURL() else { return nil }
    let url = dir.appendingPathComponent(fileName)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  static func loadThumbnailImage(named fileName: String) -> UIImage? {
    guard let url = thumbnailFileURL(named: fileName),
          let data = try? Data(contentsOf: url) else {
      return nil
    }
    return UIImage(data: data)
  }

  static func deleteThumbnailFile(named fileName: String) {
    guard let dir = thumbsDirectoryURL() else { return }
    let url = dir.appendingPathComponent(fileName)
    try? FileManager.default.removeItem(at: url)
  }

  /// 同步搭子与本人最新餐照缩略图（按不可变 `thumbKey` 独立键去重，兼容 COS 签名 URL 轮换且无并发丢写）。
  static func syncThumbnails(
    buddyThumbUrl: String?,
    buddyThumbKey: String? = nil,
    meThumbUrl: String?,
    meThumbKey: String? = nil,
    completion: @escaping () -> Void
  ) {
    let group = DispatchGroup()
    group.enter()
    syncSingleThumbnail(
      urlString: buddyThumbUrl,
      thumbKey: buddyThumbKey,
      fileName: buddyThumbFileName,
      cacheStorageKey: buddyThumbCacheKey
    ) {
      group.leave()
    }
    group.enter()
    syncSingleThumbnail(
      urlString: meThumbUrl,
      thumbKey: meThumbKey,
      fileName: meThumbFileName,
      cacheStorageKey: meThumbCacheKey
    ) {
      group.leave()
    }
    group.notify(queue: .main) {
      completion()
    }
  }

  private static func syncSingleThumbnail(
    urlString: String?,
    thumbKey: String?,
    fileName: String,
    cacheStorageKey: String,
    completion: @escaping () -> Void
  ) {
    let trimmedUrl = urlString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let trimmedKey = thumbKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let defaults = UserDefaults(suiteName: appGroupIdentifier)

    if trimmedUrl.isEmpty {
      deleteThumbnailFile(named: fileName)
      defaults?.removeObject(forKey: cacheStorageKey)
      completion()
      return
    }

    let effectiveCacheKey = trimmedKey.isEmpty ? trimmedUrl : trimmedKey
    let cachedKey = defaults?.string(forKey: cacheStorageKey)
    if cachedKey == effectiveCacheKey, thumbnailFileURL(named: fileName) != nil {
      completion()
      return
    }

    // 换图前先删除旧文件并失效缓存键，避免下载失败时旧图与新餐名图文错配。
    if cachedKey != effectiveCacheKey {
      deleteThumbnailFile(named: fileName)
      defaults?.removeObject(forKey: cacheStorageKey)
    }

    guard let url = URL(string: trimmedUrl),
          let scheme = url.scheme?.lowercased(),
          scheme == "https" || scheme == "http" else {
      completion()
      return
    }

    var request = URLRequest(url: url, timeoutInterval: 8.0)
    request.cachePolicy = .reloadIgnoringLocalCacheData

    URLSession.shared.dataTask(with: request) { data, response, _ in
      defer { completion() }
      guard let http = response as? HTTPURLResponse,
            (200...299).contains(http.statusCode),
            let data = data,
            let image = UIImage(data: data),
            let compressed = downsampleToJpeg(image: image, maxDimension: 240, quality: 0.78),
            let dir = thumbsDirectoryURL() else {
        return
      }
      let target = dir.appendingPathComponent(fileName)
      if (try? compressed.write(to: target, options: .atomic)) != nil {
        UserDefaults(suiteName: appGroupIdentifier)?.set(effectiveCacheKey, forKey: cacheStorageKey)
      }
    }.resume()
  }

  private static func downsampleToJpeg(
    image: UIImage,
    maxDimension: CGFloat,
    quality: CGFloat
  ) -> Data? {
    let size = image.size
    guard size.width > 0, size.height > 0 else { return nil }
    let maxSide = max(size.width, size.height)
    let scale = maxSide > maxDimension ? (maxDimension / maxSide) : 1.0
    let targetSize = CGSize(
      width: max(1, (size.width * scale).rounded()),
      height: max(1, (size.height * scale).rounded())
    )
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1.0
    let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
    let rendered = renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    return rendered.jpegData(compressionQuality: quality)
  }

  // MARK: - 共享 Keychain（仅存受限 widgetToken 与服务端 baseUrl）

  private static func resolvedAccessGroup() -> String? {
    return cachedAccessGroup
  }

  /// 解析当前签名团队的共享 Keychain Access Group（优先读取 Info.plist 展开后的 TeamID 前缀，必要时通过系统 Keychain 探测兜底）。
  private static func resolveAccessGroupOnce() -> String? {
    if let raw = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String {
      let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if !cleaned.isEmpty, cleaned != ".", !cleaned.contains("$(") {
        let prefix = cleaned.hasSuffix(".") ? cleaned : "\(cleaned)."
        return "\(prefix)\(keychainGroupSuffix)"
      }
    }
    if let probedPrefix = probeKeychainTeamPrefix() {
      return "\(probedPrefix)\(keychainGroupSuffix)"
    }
    return nil
  }

  private static func probeKeychainTeamPrefix() -> String? {
    let probeQuery: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrAccount as String: "bt_access_group_probe",
      kSecAttrService as String: keychainService,
      kSecReturnAttributes as String: kCFBooleanTrue as Any,
    ]
    var result: CFTypeRef?
    var status = SecItemCopyMatching(probeQuery as CFDictionary, &result)
    if status == errSecItemNotFound {
      var addQuery = probeQuery
      addQuery[kSecValueData as String] = Data("1".utf8)
      addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      status = SecItemAdd(addQuery as CFDictionary, &result)
    }
    guard status == errSecSuccess,
          let attrs = result as? [String: Any],
          let group = attrs[kSecAttrAccessGroup as String] as? String,
          let dotIdx = group.firstIndex(of: ".") else {
      return nil
    }
    let prefix = String(group[...dotIdx])
    return prefix.count > 1 ? prefix : nil
  }

  static func saveCredentials(baseUrl: String?, widgetToken: String?) {
    if let url = baseUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
      saveKeychainString(url, account: keychainAccountBaseUrl)
    }
    if let token = widgetToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
      saveKeychainString(token, account: keychainAccountToken)
    }
  }

  static func loadCredentials() -> (baseUrl: String, widgetToken: String)? {
    guard let baseUrl = loadKeychainString(account: keychainAccountBaseUrl),
          let token = loadKeychainString(account: keychainAccountToken),
          !baseUrl.isEmpty,
          !token.isEmpty else {
      return nil
    }
    return (baseUrl, token)
  }

  static func clearCredentials() {
    deleteKeychainString(account: keychainAccountBaseUrl)
    deleteKeychainString(account: keychainAccountToken)
  }

  private static func baseKeychainQuery(account: String, includeAccessGroup: Bool) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: account,
    ]
    if includeAccessGroup, let group = resolvedAccessGroup() {
      query[kSecAttrAccessGroup as String] = group
    }
    return query
  }

  private static func saveKeychainString(_ value: String, account: String) {
    guard let data = value.data(using: .utf8) else { return }
    // 优先写入共享 Keychain Access Group；若当前模拟器/签名未配置该组则优雅回退至应用默认 Keychain。
    let withGroup = writeKeychainData(data, account: account, includeAccessGroup: true)
    if !withGroup {
      _ = writeKeychainData(data, account: account, includeAccessGroup: false)
    }
  }

  private static func writeKeychainData(
    _ data: Data,
    account: String,
    includeAccessGroup: Bool
  ) -> Bool {
    var query = baseKeychainQuery(account: account, includeAccessGroup: includeAccessGroup)
    SecItemDelete(query as CFDictionary)
    query[kSecValueData as String] = data
    query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(query as CFDictionary, nil)
    return status == errSecSuccess
  }

  private static func loadKeychainString(account: String) -> String? {
    if let val = readKeychainData(account: account, includeAccessGroup: true) {
      return val
    }
    return readKeychainData(account: account, includeAccessGroup: false)
  }

  private static func readKeychainData(account: String, includeAccessGroup: Bool) -> String? {
    var query = baseKeychainQuery(account: account, includeAccessGroup: includeAccessGroup)
    query[kSecReturnData as String] = kCFBooleanTrue
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func deleteKeychainString(account: String) {
    SecItemDelete(baseKeychainQuery(account: account, includeAccessGroup: true) as CFDictionary)
    SecItemDelete(baseKeychainQuery(account: account, includeAccessGroup: false) as CFDictionary)
  }

  // MARK: - 无头纯 Swift 后台网络同步（APNs 静默推送与 WidgetKit AppIntent 共用）

  /// 通过 Shared Keychain 中的受限 `X-Widget-Token` 拉取最新脱敏双人快照并下载餐照缩略图。
  /// `reloadWidget` 设为 `false` 时仅写盘不触发 `WidgetCenter.reloadTimelines`（供 `getTimeline` 避免递归刷新）。
  static func fetchAndPersistSnapshot(
    reloadWidget: Bool = true,
    completion: @escaping (Bool) -> Void
  ) {
    let finishOnMain: (Bool) -> Void = { ok in
      DispatchQueue.main.async {
        completion(ok)
      }
    }
    guard let creds = loadCredentials() else {
      finishOnMain(false)
      return
    }
    let trimmedBase = creds.baseUrl.hasSuffix("/")
      ? String(creds.baseUrl.dropLast())
      : creds.baseUrl
    guard let url = URL(string: "\(trimmedBase)/api/v1/buddy/widget-snapshot") else {
      finishOnMain(false)
      return
    }

    var request = URLRequest(url: url, timeoutInterval: 10.0)
    request.httpMethod = "GET"
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(creds.widgetToken, forHTTPHeaderField: "X-Widget-Token")

    URLSession.shared.dataTask(with: request) { data, response, _ in
      guard let http = response as? HTTPURLResponse else {
        finishOnMain(false)
        return
      }
      if http.statusCode == 401 {
        // 受限令牌已随登出/注销吊销，立即清场。
        clearAll()
        finishOnMain(true)
        return
      }
      guard (200...299).contains(http.statusCode),
            let data = data,
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let snapshotDict = root["snapshot"] as? [String: Any] else {
        finishOnMain(false)
        return
      }
      persistRemoteSnapshotDict(snapshotDict, reloadWidget: reloadWidget) {
        finishOnMain(true)
      }
    }.resume()
  }

  /// 供 iOS 17+ WidgetKit `AppIntent` 直接在桌面原位触发预设提醒打卡，并用服务端返回快照刷新小组件。
  static func sendWidgetNudge(
    presetKey: String,
    completion: @escaping (Bool) -> Void
  ) {
    let finishOnMain: (Bool) -> Void = { ok in
      DispatchQueue.main.async {
        completion(ok)
      }
    }
    guard let creds = loadCredentials() else {
      finishOnMain(false)
      return
    }
    let trimmedBase = creds.baseUrl.hasSuffix("/")
      ? String(creds.baseUrl.dropLast())
      : creds.baseUrl
    guard let url = URL(string: "\(trimmedBase)/api/v1/buddy/widget-nudge") else {
      finishOnMain(false)
      return
    }

    var request = URLRequest(url: url, timeoutInterval: 10.0)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(creds.widgetToken, forHTTPHeaderField: "X-Widget-Token")
    let payload: [String: Any] = [
      "presetKey": presetKey,
      "requestId": UUID().uuidString.lowercased(),
    ]
    request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

    URLSession.shared.dataTask(with: request) { data, response, _ in
      guard let http = response as? HTTPURLResponse else {
        finishOnMain(false)
        return
      }
      if http.statusCode == 401 {
        clearAll()
        finishOnMain(false)
        return
      }
      if let data = data,
         let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
         let snapshotDict = root["snapshot"] as? [String: Any] {
        persistRemoteSnapshotDict(snapshotDict, reloadWidget: true) {
          finishOnMain((200...299).contains(http.statusCode))
        }
        return
      }
      finishOnMain((200...299).contains(http.statusCode))
    }.resume()
  }

  private static func persistRemoteSnapshotDict(
    _ snapshotDict: [String: Any],
    reloadWidget: Bool,
    completion: @escaping () -> Void
  ) {
    let buddyDict = snapshotDict["buddy"] as? [String: Any]
    let meDict = snapshotDict["me"] as? [String: Any]
    let buddyThumbUrl = buddyDict?["latestThumbUrl"] as? String
    let buddyThumbKey = buddyDict?["latestThumbKey"] as? String
    let meThumbUrl = meDict?["latestThumbUrl"] as? String
    let meThumbKey = meDict?["latestThumbKey"] as? String

    // 从落盘 App Group JSON 中剥离临时签名 URL，仅保留脱敏元数据与缩略图标识。
    var sanitized = snapshotDict
    if var b = buddyDict {
      b.removeValue(forKey: "latestThumbUrl")
      sanitized["buddy"] = b
    }
    if var m = meDict {
      m.removeValue(forKey: "latestThumbUrl")
      sanitized["me"] = m
    }

    if let encoded = try? JSONSerialization.data(withJSONObject: sanitized),
       let jsonStr = String(data: encoded, encoding: .utf8) {
      _ = writeSnapshotJson(jsonStr)
    }

    syncThumbnails(
      buddyThumbUrl: buddyThumbUrl,
      buddyThumbKey: buddyThumbKey,
      meThumbUrl: meThumbUrl,
      meThumbKey: meThumbKey
    ) {
      if reloadWidget {
        reloadBuddyWidget()
      }
      completion()
    }
  }
}
