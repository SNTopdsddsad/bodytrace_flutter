import CoreMotion
import Flutter
import Foundation

/// iOS 原生体感倾角与晃动通道插件（基于 `CoreMotion`）。
///
/// 通过 `EventChannel("com.bodytrace/motion_tilt")` 向 Flutter 输出统一屏幕坐标系下的
/// 物理加速度向量 `[fx, fy]`（单位 `g`，`+X` 向右、`+Y` 向下；竖屏静止为 `[0.0, 1.0]`）。
final class MotionTiltPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let motionManager = CMMotionManager()
  private var eventSink: FlutterEventSink?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterEventChannel(
      name: "com.bodytrace/motion_tilt",
      binaryMessenger: registrar.messenger()
    )
    let instance = MotionTiltPlugin()
    channel.setStreamHandler(instance)
  }

  deinit {
    stopUpdates()
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    startUpdates()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stopUpdates()
    eventSink = nil
    return nil
  }

  private func startUpdates() {
    stopUpdates()
    // 仅在设备具备真实运动传感器时启动，模拟器下静默返回不报错。
    if motionManager.isDeviceMotionAvailable {
      motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
      motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
        guard let self, let motion, let sink = self.eventSink else { return }
        // 叠加重力倾角与手部晃动惯性力，让左右倾倒与上下摇晃都灵敏跟随。
        let fx = motion.gravity.x - motion.userAcceleration.x * 1.65
        let fy = -motion.gravity.y + motion.userAcceleration.y * 1.65
        sink([fx, fy])
      }
      return
    }
    if motionManager.isAccelerometerAvailable {
      motionManager.accelerometerUpdateInterval = 1.0 / 60.0
      motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
        guard let self, let data, let sink = self.eventSink else { return }
        sink([data.acceleration.x, -data.acceleration.y])
      }
    }
  }

  private func stopUpdates() {
    if motionManager.isDeviceMotionActive {
      motionManager.stopDeviceMotionUpdates()
    }
    if motionManager.isAccelerometerActive {
      motionManager.stopAccelerometerUpdates()
    }
  }
}
