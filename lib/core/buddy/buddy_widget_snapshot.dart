/// 饭搭子桌面小组件脱敏快照载荷与设备推送/提醒响应模型。
///
/// 严格对齐 SwiftUI `BodyTraceBuddyWidget`（`bodytrace.widget.buddy.v1`）：
/// 仅包含可安全渲染的脱敏饮食摘要与短标识，绝不包含账号主 Token、AI Key 或联系方式。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'buddy_models.dart';

/// 写入 App Group `bodytrace.widget.buddy.v1` 的脱敏饭搭子桌面小组件快照。
@immutable
class BuddyWidgetSnapshotPayload {
  const BuddyWidgetSnapshotPayload({
    this.version = 1,
    required this.isAuthenticated,
    required this.isBound,
    required this.bizDate,
    required this.streakDays,
    required this.needsRemindBuddy,
    this.cooldownUntilUtc,
    this.incomingNudge,
    this.buddyJson,
    required this.meJson,
    required this.updatedAtUtc,
  });

  final int version;
  final bool isAuthenticated;
  final bool isBound;
  final String bizDate;
  final int streakDays;
  final bool needsRemindBuddy;
  final String? cooldownUntilUtc;
  final Map<String, dynamic>? incomingNudge;
  final Map<String, dynamic>? buddyJson;
  final Map<String, dynamic> meJson;
  final String updatedAtUtc;

  /// 由今日完整看板推导脱敏小组件快照（不含签名 URL 与整天餐单明细）。
  factory BuddyWidgetSnapshotPayload.fromDashboard(
    BuddyTodayDashboard dashboard,
    DateTime nowUtc,
  ) {
    final cooldownUntil = dashboard.nudgeCooldownSeconds > 0
        ? nowUtc
              .add(Duration(seconds: dashboard.nudgeCooldownSeconds))
              .toUtc()
              .toIso8601String()
        : null;
    final unread =
        dashboard.latestReceivedNudge != null &&
            dashboard.latestReceivedNudge!.isUnread
        ? dashboard.latestReceivedNudge
        : null;
    return BuddyWidgetSnapshotPayload(
      isAuthenticated: true,
      isBound: dashboard.isBound,
      bizDate: dashboard.bizDate,
      streakDays: dashboard.streakDays,
      needsRemindBuddy: dashboard.needsRemindBuddy,
      cooldownUntilUtc: cooldownUntil,
      incomingNudge: unread == null
          ? null
          : <String, dynamic>{
              'id': unread.id,
              'senderName': unread.senderName,
              'presetKey': unread.presetKey.wireKey,
              'message': unread.message,
              'createdAtUtc': unread.createdAt,
            },
      buddyJson: dashboard.buddy?.toWidgetJson(),
      meJson: dashboard.me.toWidgetJson(),
      updatedAtUtc: nowUtc.toUtc().toIso8601String(),
    );
  }

  /// 生成不含 `updatedAtUtc` 的确定性可见内容字典（用于写前内容去重）。
  Map<String, dynamic> toContentJson() => <String, dynamic>{
    'version': version,
    'isAuthenticated': isAuthenticated,
    'isBound': isBound,
    'bizDate': bizDate,
    'streakDays': streakDays,
    'needsRemindBuddy': needsRemindBuddy,
    'cooldownUntilUtc': cooldownUntilUtc,
    'incomingNudge': incomingNudge,
    'buddy': buddyJson,
    'me': meJson,
  };

  String toContentSignatureJson() => jsonEncode(toContentJson());

  String toRawJson() => jsonEncode(<String, dynamic>{
    ...toContentJson(),
    'updatedAtUtc': updatedAtUtc,
  });
}

/// 服务端注册设备 APNs 推送后返回的受限小组件令牌响应。
@immutable
class DevicePushRegistration {
  const DevicePushRegistration({
    required this.deviceId,
    required this.widgetToken,
    required this.apnsConfigured,
    required this.hasApnsToken,
  });

  final String deviceId;
  final String widgetToken;
  final bool apnsConfigured;
  final bool hasApnsToken;

  factory DevicePushRegistration.fromJson(Map<String, dynamic> json) {
    return DevicePushRegistration(
      deviceId: (json['deviceId'] as String?) ?? '',
      widgetToken: (json['widgetToken'] as String?) ?? '',
      apnsConfigured: json['apnsConfigured'] == true,
      hasApnsToken: json['hasApnsToken'] == true,
    );
  }
}

/// 发送提醒打卡后的接口响应。
@immutable
class BuddyNudgeSendResult {
  const BuddyNudgeSendResult({
    required this.nudge,
    required this.cooldownSeconds,
    required this.remainingToday,
    required this.pushStatus,
  });

  final BuddyNudgeItem nudge;
  final int cooldownSeconds;
  final int remainingToday;
  final String pushStatus;

  factory BuddyNudgeSendResult.fromJson(Map<String, dynamic> json) {
    return BuddyNudgeSendResult(
      nudge: BuddyNudgeItem.fromJson(
        Map<String, dynamic>.from(json['nudge'] as Map),
      ),
      cooldownSeconds: (json['cooldownSeconds'] as num?)?.toInt() ?? 0,
      remainingToday: (json['remainingToday'] as num?)?.toInt() ?? 0,
      pushStatus: (json['pushStatus'] as String?) ?? 'skipped_unconfigured',
    );
  }
}
