/// 饭搭子控制器不可变状态与首页顶栏窄粒度徽章切片模型。
library;

import 'package:flutter/foundation.dart';

import 'buddy_models.dart';

const Object _buddyStateUnset = Object();

/// 饭搭子模块不可变状态。
@immutable
class BuddyState {
  const BuddyState({
    this.scopeKey = '',
    this.dashboard,
    this.loading = false,
    this.busy = false,
    this.errorMessage,
    this.cooldownRemainingSeconds = 0,
    this.apnsRegistered = false,
    this.apnsConfiguredOnServer = false,
  });

  final String scopeKey;
  final BuddyTodayDashboard? dashboard;
  final bool loading;
  final bool busy;
  final String? errorMessage;
  final int cooldownRemainingSeconds;
  final bool apnsRegistered;
  final bool apnsConfiguredOnServer;

  bool get isBound => dashboard?.isBound == true;

  BuddyState copyWith({
    String? scopeKey,
    Object? dashboard = _buddyStateUnset,
    bool? loading,
    bool? busy,
    Object? errorMessage = _buddyStateUnset,
    int? cooldownRemainingSeconds,
    bool? apnsRegistered,
    bool? apnsConfiguredOnServer,
  }) {
    return BuddyState(
      scopeKey: scopeKey ?? this.scopeKey,
      dashboard: identical(dashboard, _buddyStateUnset)
          ? this.dashboard
          : dashboard as BuddyTodayDashboard?,
      loading: loading ?? this.loading,
      busy: busy ?? this.busy,
      errorMessage: identical(errorMessage, _buddyStateUnset)
          ? this.errorMessage
          : errorMessage as String?,
      cooldownRemainingSeconds:
          cooldownRemainingSeconds ?? this.cooldownRemainingSeconds,
      apnsRegistered: apnsRegistered ?? this.apnsRegistered,
      apnsConfiguredOnServer:
          apnsConfiguredOnServer ?? this.apnsConfiguredOnServer,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyState &&
          scopeKey == other.scopeKey &&
          dashboard == other.dashboard &&
          loading == other.loading &&
          busy == other.busy &&
          errorMessage == other.errorMessage &&
          cooldownRemainingSeconds == other.cooldownRemainingSeconds &&
          apnsRegistered == other.apnsRegistered &&
          apnsConfiguredOnServer == other.apnsConfiguredOnServer;

  @override
  int get hashCode => Object.hash(
    scopeKey,
    dashboard,
    loading,
    busy,
    errorMessage,
    cooldownRemainingSeconds,
    apnsRegistered,
    apnsConfiguredOnServer,
  );
}

/// 首页顶栏「饭搭子」轻胶囊使用的极窄切片（独立监听，零触发首页主屏重建）。
@immutable
class BuddyHeaderBadgeSlice {
  const BuddyHeaderBadgeSlice({
    required this.isBound,
    required this.buddyName,
    required this.buddyMealsCount,
    required this.unreadNudgeCount,
    required this.needsRemindBuddy,
  });

  final bool isBound;
  final String? buddyName;
  final int buddyMealsCount;
  final int unreadNudgeCount;
  final bool needsRemindBuddy;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuddyHeaderBadgeSlice &&
          isBound == other.isBound &&
          buddyName == other.buddyName &&
          buddyMealsCount == other.buddyMealsCount &&
          unreadNudgeCount == other.unreadNudgeCount &&
          needsRemindBuddy == other.needsRemindBuddy;

  @override
  int get hashCode => Object.hash(
    isBound,
    buddyName,
    buddyMealsCount,
    unreadNudgeCount,
    needsRemindBuddy,
  );
}
