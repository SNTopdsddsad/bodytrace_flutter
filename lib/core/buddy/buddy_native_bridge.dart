/// iOS APNs 远程推送注册、共享 Keychain 受限令牌与搭子小组件快照/缩略图原生桥接。
///
/// 通过独立第一方通道 `com.aigcwe.bodytrace/buddy_bridge` 与 `BuddyPushBridgePlugin.swift` 通信；
/// 在 Android、Web 或纯 Dart 单测环境下自动静默降级，零异常且无挂起句柄。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 饭搭子与 APNs 推送桥接 MethodChannel 名称。
const String kBuddyBridgeChannelName = 'com.aigcwe.bodytrace/buddy_bridge';

/// iOS 系统回调的 APNs 设备令牌事件。
@immutable
class BuddyPushTokenEvent {
  const BuddyPushTokenEvent({
    required this.token,
    required this.environment,
  });

  /// 十六进制编码的 APNs Device Token。
  final String token;

  /// 构建环境：`sandbox`（Xcode Debug）或 `production`（Release / TestFlight / App Store）。
  final String environment;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyPushTokenEvent &&
          token == other.token &&
          environment == other.environment;

  @override
  int get hashCode => Object.hash(token, environment);
}

/// 饭搭子小组件与 APNs 原生桥接抽象网关（便于单测注入内存桩）。
abstract class BuddyNativeBridgeGateway {
  /// iOS 原生注册 APNs 成功后推送的设备令牌流。
  Stream<BuddyPushTokenEvent> get onPushToken;

  /// App 前台或后台收到搭子 APNs 推送时发出的即时刷新信号流。
  Stream<void> get onRemoteBuddySync;

  /// 触发 iOS `registerForRemoteNotifications()`（静默通道无需弹窗即可获取 Device Token）。
  Future<BuddyPushTokenEvent?> registerForRemoteNotifications();

  /// 在用户进入饭搭子空间时礼貌申请 iOS 通知横幅权限（用于展示「提醒打卡」锁屏横幅）。
  Future<bool> requestNotificationPermission();

  /// 将脱敏搭子快照 JSON 写入 App Group，下载最新餐照缩略图至沙盒目录，
  /// 并将受限 `widgetToken` + `baseUrl` 写入硬件加密的 Shared Keychain 后刷新桌面小组件。
  Future<bool> syncBuddyWidget({
    required String snapshotJson,
    String? buddyThumbUrl,
    String? buddyThumbKey,
    String? meThumbUrl,
    String? meThumbKey,
    String? baseUrl,
    String? widgetToken,
  });

  /// 立即擦除 App Group 搭子快照、物理删除本机缩略图并清空 Shared Keychain 受限令牌。
  Future<bool> clearBuddyWidget();

  void dispose() {}
}

/// 基于 [MethodChannel] 的第一方原生桥接实现。
class MethodChannelBuddyNativeBridgeGateway implements BuddyNativeBridgeGateway {
  MethodChannelBuddyNativeBridgeGateway({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kBuddyBridgeChannelName) {
    _ensureHandlerAttached();
  }

  final MethodChannel _channel;
  final StreamController<BuddyPushTokenEvent> _tokenController =
      StreamController<BuddyPushTokenEvent>.broadcast();
  final StreamController<void> _remoteSyncController =
      StreamController<void>.broadcast();
  bool _handlerAttached = false;
  bool _disposed = false;

  @override
  Stream<BuddyPushTokenEvent> get onPushToken {
    _ensureHandlerAttached();
    return _tokenController.stream;
  }

  @override
  Stream<void> get onRemoteBuddySync {
    _ensureHandlerAttached();
    return _remoteSyncController.stream;
  }

  void _ensureHandlerAttached() {
    if (_handlerAttached || _disposed || kIsWeb) return;
    try {
      _channel.setMethodCallHandler(_handleCall);
      _handlerAttached = true;
    } catch (_) {
      // 纯 Dart 单测未初始化 ServicesBinding 时静默跳过。
    }
  }

  Future<dynamic> _handleCall(MethodCall call) async {
    if (_disposed) return null;
    if (call.method == 'onPushToken') {
      final event = _parseTokenEvent(call.arguments);
      if (event != null && !_tokenController.isClosed) {
        _tokenController.add(event);
      }
    } else if (call.method == 'onRemoteBuddySync') {
      if (!_remoteSyncController.isClosed) {
        _remoteSyncController.add(null);
      }
    }
    return null;
  }

  static BuddyPushTokenEvent? _parseTokenEvent(
    Object? raw, {
    bool allowEmptyToken = false,
  }) {
    if (raw is! Map) return null;
    final token = (raw['token'] as String?)?.trim() ?? '';
    if (!allowEmptyToken && token.isEmpty) return null;
    final env = (raw['environment'] as String?)?.trim() == 'sandbox'
        ? 'sandbox'
        : 'production';
    return BuddyPushTokenEvent(token: token, environment: env);
  }

  @override
  Future<BuddyPushTokenEvent?> registerForRemoteNotifications() async {
    if (_disposed || kIsWeb) return null;
    _ensureHandlerAttached();
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'registerForRemoteNotifications',
      );
      return _parseTokenEvent(raw, allowEmptyToken: true);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (_disposed || kIsWeb) return false;
    _ensureHandlerAttached();
    try {
      final granted = await _channel.invokeMethod<Object?>(
        'requestNotificationPermission',
      );
      return granted == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> syncBuddyWidget({
    required String snapshotJson,
    String? buddyThumbUrl,
    String? buddyThumbKey,
    String? meThumbUrl,
    String? meThumbKey,
    String? baseUrl,
    String? widgetToken,
  }) async {
    if (_disposed || kIsWeb) return false;
    _ensureHandlerAttached();
    try {
      final ok = await _channel.invokeMethod<Object?>(
        'syncBuddyWidget',
        <String, dynamic>{
          'json': snapshotJson,
          'buddyThumbUrl': buddyThumbUrl,
          'buddyThumbKey': buddyThumbKey,
          'meThumbUrl': meThumbUrl,
          'meThumbKey': meThumbKey,
          'baseUrl': baseUrl,
          'widgetToken': widgetToken,
        },
      );
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> clearBuddyWidget() async {
    if (_disposed || kIsWeb) return false;
    _ensureHandlerAttached();
    try {
      final ok = await _channel.invokeMethod<Object?>('clearBuddyWidget');
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_handlerAttached && !kIsWeb) {
      try {
        _channel.setMethodCallHandler(null);
      } catch (_) {
        // ignore
      }
    }
    unawaited(_tokenController.close());
    unawaited(_remoteSyncController.close());
  }
}

/// 可在测试中通过 `overrideWithValue` 替换的饭搭子原生桥接 Provider。
final buddyNativeBridgeProvider = Provider<BuddyNativeBridgeGateway>((ref) {
  final gateway = MethodChannelBuddyNativeBridgeGateway();
  ref.onDispose(gateway.dispose);
  return gateway;
});
