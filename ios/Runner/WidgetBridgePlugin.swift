import Flutter
import Foundation
import WidgetKit

/// BodyTrace 桌面与锁屏小组件（WidgetKit）原生桥接插件。
///
/// 负责：
/// 1. 将 Flutter 侧脱敏后的今日摘要 JSON 写入 App Group `UserDefaults`，并通知系统刷新时间线；
/// 2. 在登出、清空记录、注销账号时立即物理擦除 App Group 快照并刷新小组件；
/// 3. 承接 `SceneDelegate` 捕获的 `bodytrace://` 深链（冷启动缓冲 + 热启动实时推送 `onDeepLink`）。
final class WidgetBridgePlugin: NSObject, FlutterPlugin {
  static let shared = WidgetBridgePlugin()

  private static let channelName = "com.aigcwe.bodytrace/widget_bridge"
  static let appGroupIdentifier = "group.com.aigcwe.bodytrace"
  static let snapshotStorageKey = "bodytrace.widget.snapshot.v1"

  private var channel: FlutterMethodChannel?
  private var bufferedInitialDeepLink: String?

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
    case "updateSnapshot":
      let jsonString: String?
      if let dict = call.arguments as? [String: Any] {
        jsonString = dict["json"] as? String
      } else {
        jsonString = call.arguments as? String
      }
      guard let payload = jsonString, !payload.isEmpty else {
        result(false)
        return
      }
      guard let defaults = UserDefaults(suiteName: Self.appGroupIdentifier) else {
        result(false)
        return
      }
      defaults.set(payload, forKey: Self.snapshotStorageKey)
      reloadWidgets()
      result(true)

    case "clearSnapshot":
      if let defaults = UserDefaults(suiteName: Self.appGroupIdentifier) {
        defaults.removeObject(forKey: Self.snapshotStorageKey)
      }
      reloadWidgets()
      result(true)

    case "consumeInitialDeepLink":
      let link = bufferedInitialDeepLink
      bufferedInitialDeepLink = nil
      result(link)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// 处理来自 `SceneDelegate` 冷启动或热启动捕获的 `bodytrace://` 小组件深链。
  func handleIncomingURL(_ url: URL, isColdLaunch: Bool) {
    guard url.scheme?.lowercased() == "bodytrace" else { return }
    let urlString = url.absoluteString

    if isColdLaunch {
      // 冷启动仅写入缓冲并返回，由 Dart 侧挂载完成后通过 `consumeInitialDeepLink` 唯一消费，避免与 `onDeepLink` 双重投递。
      bufferedInitialDeepLink = urlString
      return
    }

    guard let activeChannel = channel else {
      bufferedInitialDeepLink = urlString
      return
    }

    DispatchQueue.main.async { [weak self] in
      activeChannel.invokeMethod("onDeepLink", arguments: urlString) { response in
        guard let self = self else { return }
        if (response as? NSObject) == FlutterMethodNotImplemented || response is FlutterError {
          // Dart 端监听器尚未挂载完成，保留缓冲等待 `consumeInitialDeepLink` 消费。
          self.bufferedInitialDeepLink = urlString
        } else if self.bufferedInitialDeepLink == urlString {
          // Dart 端已实时接收并处理，清空冷启动缓冲防止重复导航。
          self.bufferedInitialDeepLink = nil
        }
      }
    }
  }

  private func reloadWidgets() {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
  }
}
