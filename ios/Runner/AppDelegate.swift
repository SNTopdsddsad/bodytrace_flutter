import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    let ok = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // 启动即向苹果 APNs 登记远程通知通道（静默注册不弹授权框，缩短冷启动拿令牌耗时）。
    application.registerForRemoteNotifications()
    return ok
  }

  /// 在隐式 Flutter 引擎初始化时注册所有自研一等原生 MethodChannel 插件。
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "StickerCutoutPlugin") {
      StickerCutoutPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HealthKitPlugin") {
      HealthKitPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "WidgetBridgePlugin") {
      WidgetBridgePlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BuddyPushBridgePlugin") {
      BuddyPushBridgePlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MotionTiltPlugin") {
      MotionTiltPlugin.register(with: registrar)
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    BuddyPushBridgePlugin.shared.handleDidRegisterDeviceToken(deviceToken)
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    BuddyPushBridgePlugin.shared.handleDidFailToRegisterDeviceToken(error)
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    let handled = BuddyPushBridgePlugin.shared.handleRemoteNotification(
      userInfo,
      completionHandler: completionHandler
    )
    if !handled {
      super.application(
        application,
        didReceiveRemoteNotification: userInfo,
        fetchCompletionHandler: completionHandler
      )
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if BuddyPushBridgePlugin.shared.isVisibleBuddyAlertNotification(
      userInfo: notification.request.content.userInfo
    ) {
      if #available(iOS 14.0, *) {
        completionHandler([.banner, .list, .sound])
      } else {
        completionHandler([.alert, .sound])
      }
      return
    }
    super.userNotificationCenter(
      center,
      willPresent: notification,
      withCompletionHandler: completionHandler
    )
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    BuddyPushBridgePlugin.shared.handleNotificationTap(
      userInfo: response.notification.request.content.userInfo
    )
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }
}
