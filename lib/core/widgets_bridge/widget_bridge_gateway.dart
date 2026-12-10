/// iOS WidgetKit 桌面与锁屏小组件原生桥接网关定义与 MethodChannel 实现。
///
/// 通过第一方通道 `com.aigcwe.bodytrace/widget_bridge` 将端侧脱敏后的今日摘要快照同步至
/// App Group `group.com.aigcwe.bodytrace`，并接收来自桌面小组件的 `bodytrace://` 深链唤起事件。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 小组件原生 MethodChannel 通道名称（双端统一注册，Android 端优雅空实现）。
const String kWidgetBridgeChannelName = 'com.aigcwe.bodytrace/widget_bridge';

/// iOS 主应用与 `BodyTraceWidgetExtension` 共享的 App Group 容器标识。
const String kWidgetAppGroupId = 'group.com.aigcwe.bodytrace';

/// App Group `UserDefaults` 中存储小组件脱敏 JSON 快照的固定键名。
const String kWidgetSnapshotStorageKey = 'bodytrace.widget.snapshot.v1';

/// 桌面与锁屏小组件点击唤起主应用时支持的目标路由枚举。
enum WidgetDeepLinkTarget {
  /// 跳转至底部 Tab 0「今日食光」（`bodytrace://journal`）。
  journal,

  /// 打开极速拍记 / AI 补记弹窗（`bodytrace://capture`）。
  capture,

  /// 跳转至底部 Tab 2「身体变化」（`bodytrace://body`）。
  body,

  /// 跳转至底部 Tab 1「每日补剂」（`bodytrace://supplements`）。
  supplements,

  /// 打开「饭搭子空间」二级页（`bodytrace://buddy` 或 `bodytrace://buddy/join?code=XXXXXX`）。
  buddy;

  /// 对应的标准 `bodytrace://` 深链地址字符串。
  String get uriString => 'bodytrace://$name';

  /// 解析原生传入的 `bodytrace://` 深链字符串；不匹配或非法协议时安全返回 `null`。
  static WidgetDeepLinkTarget? tryParse(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'bodytrace') return null;

    final segment = uri.host.isNotEmpty
        ? uri.host.toLowerCase()
        : (uri.pathSegments.isNotEmpty
              ? uri.pathSegments.first.toLowerCase()
              : '');
    return switch (segment) {
      'journal' => WidgetDeepLinkTarget.journal,
      'capture' => WidgetDeepLinkTarget.capture,
      'body' => WidgetDeepLinkTarget.body,
      'supplements' => WidgetDeepLinkTarget.supplements,
      'buddy' => WidgetDeepLinkTarget.buddy,
      _ => null,
    };
  }

  /// 从 `bodytrace://buddy/join?code=482916` 提取 6 位数字绑定邀请码；不匹配时返回 `null`。
  static String? tryExtractBuddyInviteCode(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'bodytrace') return null;
    if (uri.host.toLowerCase() != 'buddy') return null;
    final code = uri.queryParameters['code']?.trim();
    if (code != null && RegExp(r'^\d{6}$').hasMatch(code)) {
      return code;
    }
    return null;
  }
}

/// 小组件桥接抽象网关接口，便于单元测试与 Widget 测试注入内存桩。
abstract class WidgetBridgeGateway {
  /// 原生热启动或前台唤起时推送的深链目标广播流。
  Stream<WidgetDeepLinkTarget> get onDeepLink;

  /// 将脱敏后的 JSON 快照写入 App Group 并通知系统刷新全部小组件时间线。
  Future<bool> updateSnapshot(String json);

  /// 立即擦除 App Group 中的小组件快照并刷新时间线（用于登出、401、清空记录与注销账号）。
  Future<bool> clearSnapshot();

  /// 读取并一次性消费冷启动阶段由原生 `SceneDelegate` 缓存的初始深链目标。
  Future<WidgetDeepLinkTarget?> consumeInitialDeepLink();

  /// 释放底层通道回调与广播流资源。
  void dispose() {}
}

/// 基于第一方 [MethodChannel] 的小组件桥接网关实现。
///
/// 在 Web、未绑定 `ServicesBinding` 的纯 Dart 单元测试以及不支持 WidgetKit 的平台上
/// 自动降级为静默空操作，绝不抛出未捕获异常或遗留挂起定时器。
class MethodChannelWidgetBridgeGateway implements WidgetBridgeGateway {
  MethodChannelWidgetBridgeGateway({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kWidgetBridgeChannelName) {
    _ensureHandlerAttached();
  }

  final MethodChannel _channel;
  final StreamController<WidgetDeepLinkTarget> _deepLinkController =
      StreamController<WidgetDeepLinkTarget>.broadcast();
  bool _handlerAttached = false;
  bool _disposed = false;
  String? _pendingBuddyInviteCode;

  /// 消费伴随 `bodytrace://buddy/join?code=XXXXXX` 深链携带的 6 位邀请码（如有）。
  String? consumePendingBuddyInviteCode() {
    final code = _pendingBuddyInviteCode;
    _pendingBuddyInviteCode = null;
    return code;
  }

  @override
  Stream<WidgetDeepLinkTarget> get onDeepLink {
    _ensureHandlerAttached();
    return _deepLinkController.stream;
  }

  /// 在 Flutter 服务绑定就绪时挂载原生主动回调处理器；纯单元测试环境未初始化绑定时静默跳过。
  void _ensureHandlerAttached() {
    if (_handlerAttached || _disposed || kIsWeb) return;
    try {
      _channel.setMethodCallHandler(_handleMethodCall);
      _handlerAttached = true;
    } catch (_) {
      // 纯 Dart 单元测试尚未初始化 ServicesBinding 时保持惰性挂载，待后续调用时重试。
    }
  }

  /// 处理来自原生 `SceneDelegate` / `WidgetBridgePlugin` 的反向方法调用。
  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (_disposed) return null;
    if (call.method == 'onDeepLink') {
      final rawUrl = _extractRawUrl(call.arguments);
      final inviteCode = WidgetDeepLinkTarget.tryExtractBuddyInviteCode(rawUrl);
      if (inviteCode != null) {
        _pendingBuddyInviteCode = inviteCode;
      }
      final target = WidgetDeepLinkTarget.tryParse(rawUrl);
      if (target != null && !_deepLinkController.isClosed) {
        _deepLinkController.add(target);
      }
    }
    return null;
  }

  /// 兼容原生直接传字符串或包装在字典 `{ "url": ... }` 中的深链参数。
  static String? _extractRawUrl(Object? raw) {
    if (raw is String) return raw;
    if (raw is Map) {
      final candidate = raw['url'] ?? raw['uri'] ?? raw['deepLink'];
      return candidate is String ? candidate : null;
    }
    return null;
  }

  /// 解析原生返回的布尔或字典确认标志。
  static bool _parseBoolAck(Object? result) {
    if (result is bool) return result;
    if (result is Map) return result['ok'] == true || result['updated'] == true;
    return false;
  }

  @override
  Future<bool> updateSnapshot(String json) async {
    if (_disposed || kIsWeb) return false;
    _ensureHandlerAttached();
    try {
      final result = await _channel.invokeMethod<Object?>(
        'updateSnapshot',
        <String, dynamic>{'json': json},
      );
      return _parseBoolAck(result);
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> clearSnapshot() async {
    if (_disposed || kIsWeb) return false;
    _ensureHandlerAttached();
    try {
      final result = await _channel.invokeMethod<Object?>('clearSnapshot');
      return _parseBoolAck(result);
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<WidgetDeepLinkTarget?> consumeInitialDeepLink() async {
    if (_disposed || kIsWeb) return null;
    _ensureHandlerAttached();
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'consumeInitialDeepLink',
      );
      final rawUrl = _extractRawUrl(raw);
      final inviteCode = WidgetDeepLinkTarget.tryExtractBuddyInviteCode(rawUrl);
      if (inviteCode != null) {
        _pendingBuddyInviteCode = inviteCode;
      }
      return WidgetDeepLinkTarget.tryParse(rawUrl);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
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
        // 忽略测试环境销毁时的绑定卸载异常。
      }
    }
    unawaited(_deepLinkController.close());
  }
}

/// 可在测试中通过 `overrideWithValue` 替换的小组件桥接网关 Provider。
final widgetBridgeGatewayProvider = Provider<WidgetBridgeGateway>((ref) {
  final gateway = MethodChannelWidgetBridgeGateway();
  ref.onDispose(gateway.dispose);
  return gateway;
});
