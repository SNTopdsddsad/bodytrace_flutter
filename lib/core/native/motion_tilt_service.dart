import 'dart:async';

import 'package:flutter/services.dart';

/// 原生设备体感倾角与摇晃力量服务。
///
/// 通过 `EventChannel('com.bodytrace/motion_tilt')` 接收 iOS CoreMotion 与
/// Android SensorManager 上报的屏幕坐标二维物理向量 `Offset(fx, fy)`
/// （单位 `g`，`+X` 向右、`+Y` 向下；竖屏静止正立约为 `Offset(0.0, 1.0)`）。
/// 在不支持原生传感器的平台（Web / 桌面 / Widget 测试）中安全降级为空流。
class MotionTiltService {
  const MotionTiltService._();

  static const EventChannel _channel = EventChannel(
    'com.bodytrace/motion_tilt',
  );

  /// 订阅实时体感重力与晃动加速度向量流，异常时静默收敛为空流。
  static Stream<Offset> stream() {
    return Stream<Offset>.multi((controller) {
      StreamSubscription<dynamic>? sub;
      try {
        sub = _channel.receiveBroadcastStream().listen(
          (dynamic event) {
            final parsed = _parseOffset(event);
            if (parsed != null && !controller.isClosed) {
              controller.add(parsed);
            }
          },
          onError: (Object _) {
            // 模拟器或无传感器设备上静默收敛，不打断界面渲染。
            if (!controller.isClosed) controller.close();
          },
          onDone: () {
            if (!controller.isClosed) controller.close();
          },
        );
      } on MissingPluginException {
        if (!controller.isClosed) controller.close();
      } on PlatformException {
        if (!controller.isClosed) controller.close();
      }

      controller.onCancel = () async {
        try {
          await sub?.cancel();
        } catch (_) {}
      };
    });
  }

  static Offset? _parseOffset(dynamic raw) {
    if (raw is! List || raw.length < 2) return null;
    final x = (raw[0] as num?)?.toDouble();
    final y = (raw[1] as num?)?.toDouble();
    if (x == null || y == null || !x.isFinite || !y.isFinite) return null;
    // 限幅防传感器极端尖峰把贴纸弹飞出物理边界。
    return Offset(x.clamp(-3.2, 3.2), y.clamp(-3.2, 3.2));
  }
}
