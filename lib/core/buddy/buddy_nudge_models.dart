/// 饭搭子温和提醒、绑定邀请码与隐私偏好子模型。
library;

import 'package:flutter/foundation.dart';

/// 服务端受控的 4 枚温和手账风提醒打卡预设键。
enum BuddyNudgePresetKey {
  remindMeal('remind_meal', '提醒吃饭', '🥗', '记得按时吃饭，好好照顾自己呀 🥗'),
  sharePhoto('share_photo', '晒晒餐照', '📸', '今天吃了什么好吃的？快晒一张呀 📸'),
  remindSupplement('remind_supplement', '提醒补剂', '💊', '今天的每日补剂也别忘啦 💊'),
  cheer('cheer', '夸一夸', '✨', '今天打卡很认真，一起继续保持 ✨');

  const BuddyNudgePresetKey(
    this.wireKey,
    this.label,
    this.emoji,
    this.defaultMessage,
  );

  final String wireKey;
  final String label;
  final String emoji;
  final String defaultMessage;

  static BuddyNudgePresetKey fromWire(String? raw) => switch (raw) {
    'share_photo' => BuddyNudgePresetKey.sharePhoto,
    'remind_supplement' => BuddyNudgePresetKey.remindSupplement,
    'cheer' => BuddyNudgePresetKey.cheer,
    _ => BuddyNudgePresetKey.remindMeal,
  };
}

/// 一条收发提醒打卡流水记录。
@immutable
class BuddyNudgeItem {
  const BuddyNudgeItem({
    required this.id,
    required this.presetKey,
    required this.message,
    required this.senderName,
    required this.isFromMe,
    required this.createdAt,
    this.readAt,
  });

  final String id;
  final BuddyNudgePresetKey presetKey;
  final String message;
  final String senderName;
  final bool isFromMe;
  final String createdAt;
  final String? readAt;

  bool get isUnread => !isFromMe && readAt == null;

  /// 返回已标记已读时间戳的副本（供本地乐观更新并立即清除桌面未读提醒纸条）。
  BuddyNudgeItem markRead(String readAtIso) {
    return BuddyNudgeItem(
      id: id,
      presetKey: presetKey,
      message: message,
      senderName: senderName,
      isFromMe: isFromMe,
      createdAt: createdAt,
      readAt: readAt ?? readAtIso,
    );
  }

  factory BuddyNudgeItem.fromJson(Map<String, dynamic> json) {
    return BuddyNudgeItem(
      id: (json['id'] as String?) ?? '',
      presetKey: BuddyNudgePresetKey.fromWire(json['presetKey'] as String?),
      message: (json['message'] as String?) ?? '',
      senderName: (json['senderName'] as String?) ?? '食光好友',
      isFromMe: json['isFromMe'] == true,
      createdAt: (json['createdAt'] as String?) ?? '',
      readAt: json['readAt'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyNudgeItem &&
          id == other.id &&
          presetKey == other.presetKey &&
          message == other.message &&
          senderName == other.senderName &&
          isFromMe == other.isFromMe &&
          createdAt == other.createdAt &&
          readAt == other.readAt;

  @override
  int get hashCode => Object.hash(
    id,
    presetKey,
    message,
    senderName,
    isFromMe,
    createdAt,
    readAt,
  );
}

/// 6 位数字绑定邀请码信息。
@immutable
class BuddyInviteInfo {
  const BuddyInviteInfo({
    required this.code,
    required this.expiresAt,
    required this.deepLink,
  });

  final String code;
  final String expiresAt;
  final String deepLink;

  factory BuddyInviteInfo.fromJson(Map<String, dynamic> json) {
    final code = (json['code'] as String?) ?? '';
    return BuddyInviteInfo(
      code: code,
      expiresAt: (json['expiresAt'] as String?) ?? '',
      deepLink:
          (json['deepLink'] as String?) ?? 'bodytrace://buddy/join?code=$code',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyInviteInfo &&
          code == other.code &&
          expiresAt == other.expiresAt &&
          deepLink == other.deepLink;

  @override
  int get hashCode => Object.hash(code, expiresAt, deepLink);
}

/// 本人向搭子展示数据的细粒度隐私偏好。
@immutable
class BuddyPreferences {
  const BuddyPreferences({
    this.sharePhotos = true,
    this.shareCalories = true,
  });

  final bool sharePhotos;
  final bool shareCalories;

  factory BuddyPreferences.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const BuddyPreferences();
    return BuddyPreferences(
      sharePhotos: json['sharePhotos'] != false,
      shareCalories: json['shareCalories'] != false,
    );
  }

  BuddyPreferences copyWith({bool? sharePhotos, bool? shareCalories}) {
    return BuddyPreferences(
      sharePhotos: sharePhotos ?? this.sharePhotos,
      shareCalories: shareCalories ?? this.shareCalories,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyPreferences &&
          sharePhotos == other.sharePhotos &&
          shareCalories == other.shareCalories;

  @override
  int get hashCode => Object.hash(sharePhotos, shareCalories);
}
