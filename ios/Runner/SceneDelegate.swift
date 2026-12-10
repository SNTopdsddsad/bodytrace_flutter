import Flutter
import UIKit

/// 主窗口场景代理：承接桌面与锁屏小组件点击触发的 `bodytrace://` 冷启动及热启动深链。
class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let url = connectionOptions.urlContexts.first(where: {
      $0.url.scheme?.lowercased() == "bodytrace"
    })?.url {
      WidgetBridgePlugin.shared.handleIncomingURL(url, isColdLaunch: true)
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    if let url = URLContexts.first(where: {
      $0.url.scheme?.lowercased() == "bodytrace"
    })?.url {
      WidgetBridgePlugin.shared.handleIncomingURL(url, isColdLaunch: false)
    }
  }
}
