import Flutter
import Foundation
import UIKit
import UserNotifications

/// 饭搭子小组件同步与 Apple APNs 远程推送第一方桥接插件。
///
/// 职责：
/// 1. 向系统注册 APNs 远程通知并将 Device Token（区分 `sandbox` / `production`）推送给 Flutter；
/// 2. 礼貌申请系统通知横幅权限（在用户进入饭搭子空间时按需触发）；
/// 3. 将脱敏搭子快照 JSON、缩略图与受限 Keychain 凭证同步至 `BodyTraceBuddySharedStore` 并刷新小组件；
/// 4. 在 `AppDelegate` 收到静默或可见 APNs 推送时，无需启动 Flutter 引擎即可纯 Swift 拉取快照并刷新桌面。
final class BuddyPushBridgePlugin: NSObject, FlutterPlugin {
  static let shared = BuddyPushBridgePlugin()

  private static let channelName = "com.aigcwe.bodytrace/buddy_bridge"

  private var channel: FlutterMethodChannel?
  private var latestTokenHex: String?

  static var currentApnsEnvironment: String {
    // 优先读取签名包内置 embedded.mobileprovision 中的真实 aps-environment，
    // 兼容 USB 本地 Debug/Profile/Release（Development 签名均发 sandbox 令牌）与 TestFlight/App Store（production）。
    if let provisionURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
       let data = try? Data(contentsOf: provisionURL),
       let raw = String(data: data, encoding: .isoLatin1),
       let startRange = raw.range(of: "<?xml"),
       let endRange = raw.range(of: "</plist>") {
      let plistStr = String(raw[startRange.lowerBound..<endRange.upperBound])
      if let plistData = plistStr.data(using: .utf8),
         let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
         let entitlements = plist["Entitlements"] as? [String: Any],
         let apsEnv = entitlements["aps-environment"] as? String {
        return apsEnv == "development" ? "sandbox" : "production"
      }
    }
    #if DEBUG
      return "sandbox"
    #else
      return "production"
    #endif
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let methodChannel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    shared.channel = methodChannel
    registrar.addMethodCallDelegate(shared, channel: methodChannel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "registerForRemoteNotifications":
      DispatchQueue.main.async {
        UIApplication.shared.registerForRemoteNotifications()
      }
      // 无论是否已拿到异步 Device Token，都立即回传真实构建签名环境（sandbox / production），
      // 防止首启无令牌占位上报误填 production 覆盖真实环境。
      result([
        "token": latestTokenHex ?? "",
        "environment": Self.currentApnsEnvironment,
      ])

    case "requestNotificationPermission":
      UNUserNotificationCenter.current().requestAuthorization(
        options: [.alert, .sound, .badge]
      ) { granted, _ in
        DispatchQueue.main.async {
          UIApplication.shared.registerForRemoteNotifications()
          result(granted)
        }
      }

    case "syncBuddyWidget":
      guard let args = call.arguments as? [String: Any],
            let json = args["json"] as? String,
            !json.isEmpty else {
        result(false)
        return
      }
      let buddyThumbUrl = args["buddyThumbUrl"] as? String
      let buddyThumbKey = args["buddyThumbKey"] as? String
      let meThumbUrl = args["meThumbUrl"] as? String
      let meThumbKey = args["meThumbKey"] as? String
      let baseUrl = args["baseUrl"] as? String
      let widgetToken = args["widgetToken"] as? String

      BodyTraceBuddySharedStore.saveCredentials(baseUrl: baseUrl, widgetToken: widgetToken)
      let wrote = BodyTraceBuddySharedStore.writeSnapshotJson(json)
      BodyTraceBuddySharedStore.syncThumbnails(
        buddyThumbUrl: buddyThumbUrl,
        buddyThumbKey: buddyThumbKey,
        meThumbUrl: meThumbUrl,
        meThumbKey: meThumbKey
      ) {
        BodyTraceBuddySharedStore.reloadBuddyWidget()
        result(wrote)
      }

    case "clearBuddyWidget":
      BodyTraceBuddySharedStore.clearAll()
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// 由 `AppDelegate.application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` 调用。
  func handleDidRegisterDeviceToken(_ deviceToken: Data) {
    let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
    latestTokenHex = hex
    guard let activeChannel = channel else { return }
    DispatchQueue.main.async {
      activeChannel.invokeMethod(
        "onPushToken",
        arguments: [
          "token": hex,
          "environment": Self.currentApnsEnvironment,
        ]
      )
    }
  }

  /// 由 `AppDelegate.application(_:didFailToRegisterForRemoteNotificationsWithError:)` 调用。
  func handleDidFailToRegisterDeviceToken(_ error: Error) {
    NSLog("[BodyTrace] APNs 远程推送注册失败: %@", error.localizedDescription)
  }

  /// 判断是否为应在前台弹出横幅提醒的饭搭子 APNs 推送。
  func isVisibleBuddyAlertNotification(userInfo: [AnyHashable: Any]) -> Bool {
    return (userInfo["btType"] as? String) == "buddy_nudge"
  }

  /// 由 `AppDelegate.application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` 调用。
  /// 返回 `true` 表示已由搭子插件承接（含静默拉取与主线程回调）；返回 `false` 供 `super` 继续转发。
  @discardableResult
  func handleRemoteNotification(
    _ userInfo: [AnyHashable: Any],
    completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) -> Bool {
    let btType = (userInfo["btType"] as? String) ?? ""
    let isBuddyPush = btType == "buddy_sync"
      || btType == "buddy_nudge"
      || btType == "buddy_bound"
      || btType == "buddy_unbound"
    guard isBuddyPush else {
      return false
    }

    // 同步通知可能正在前台运行的 Flutter 控制器刷新 UI。
    if let activeChannel = channel {
      DispatchQueue.main.async {
        activeChannel.invokeMethod("onRemoteBuddySync", arguments: btType)
      }
    }

    // 纯 Swift 后台拉取脱敏双人快照与缩略图，即时刷新桌面小组件（完成回调保证在主线程执行）。
    BodyTraceBuddySharedStore.fetchAndPersistSnapshot(reloadWidget: true) { updated in
      DispatchQueue.main.async {
        completionHandler(updated ? .newData : .noData)
      }
    }
    return true
  }

  /// 处理用户点击 APNs 推送横幅（`deepLink: "bodytrace://buddy"`）直达饭搭子空间。
  func handleNotificationTap(userInfo: [AnyHashable: Any]) {
    guard let deepLink = userInfo["deepLink"] as? String,
          let url = URL(string: deepLink),
          url.scheme?.lowercased() == "bodytrace" else {
      return
    }
    WidgetBridgePlugin.shared.handleIncomingURL(url, isColdLaunch: false)
  }
}
