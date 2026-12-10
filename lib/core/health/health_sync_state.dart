/// Step 10 · Apple HealthKit 健康同步不可变状态快照与账号作用域持久化辅助。
///
/// 按 `sha256(origin|userId)`（演示模式为 `'demo'`）隔离持久化每个账号的：
/// 1. `connected` 连接开关；
/// 2. 已落库幂等标识集合（防止历史记录不在当前 30 天窗口时重复弹出）；
/// 3. 用户已忽略的候选样本集合。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import '../cache/local_snapshot_cache.dart';
import '../network/secure_store.dart';
import '../state/app_state.dart';
import 'health_models.dart';

/// 计算健康同步偏好在 `AppPreferences` 中的账号级隔离作用域 ID。
String healthSyncAccountScopeId({
  required AppSessionMode mode,
  required String baseUrl,
  required String? userId,
}) {
  if (mode == AppSessionMode.demo) return 'demo';
  if (mode != AppSessionMode.live) return '';
  final uid = userId?.trim() ?? '';
  if (uid.isEmpty) return '';
  final origin = normalizeSnapshotOrigin(baseUrl);
  return sha256Hex('$origin|$uid').substring(0, 24);
}

/// 读写按账号作用域隔离的健康同步 `AppPreferences` 键值工具。
abstract final class HealthSyncScopedPrefs {
  static String connectedKey(String scopeId) =>
      'bodytrace.health_sync.connected.v1.$scopeId';

  static String importedKey(String scopeId) =>
      'bodytrace.health_sync.imported.v1.$scopeId';

  static String dismissedKey(String scopeId) =>
      'bodytrace.health_sync.dismissed.v1.$scopeId';

  /// 读取当前作用域是否已开启 Apple 健康同步。
  static bool readConnected(AppPreferences? store, String scopeId) {
    if (store == null || scopeId.isEmpty) return false;
    return store.getString(connectedKey(scopeId)) == '1';
  }

  /// 读取 JSON 编码的字符串集合（损坏或为空时回退为空集合）。
  static Set<String> readStringSet(AppPreferences? store, String key) {
    final raw = store?.getString(key);
    if (raw == null || raw.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return <String>{
          for (final e in decoded)
            if (e is String && e.trim().isNotEmpty) e.trim(),
        };
      }
    } catch (_) {
      // 忽略损坏缓存，安全回退空集合。
    }
    return <String>{};
  }

  /// 持久化字符串集合（截断保留最近 [maxEntries] 条，避免本地存储膨胀）。
  static Future<Set<String>> writeBoundedSet(
    AppPreferences store,
    String key,
    Set<String> values, {
    int maxEntries = 400,
  }) async {
    final list = values.toList();
    final bounded = list.length > maxEntries
        ? list.sublist(list.length - maxEntries)
        : list;
    await store.setString(key, jsonEncode(bounded));
    return bounded.toSet();
  }

  /// 清空记录或注销账号时擦除指定账号作用域下的健康导入缓存。
  static Future<void> scrubScope(
    AppPreferences store,
    String scopeId, {
    required bool removeConnected,
  }) async {
    if (scopeId.isEmpty) return;
    await store.remove(importedKey(scopeId));
    await store.remove(dismissedKey(scopeId));
    if (removeConnected) {
      await store.remove(connectedKey(scopeId));
    }
  }
}

/// 健康同步不可变状态快照（对外暴露给 `BodyEnergyBalanceCard` 与 `WidgetSyncController`）。
class HealthSyncState {
  const HealthSyncState({
    this.supported = false,
    this.connected = false,
    this.loading = false,
    this.importing = false,
    this.todayBalance,
    this.selectedDateBalance,
    this.pendingImportCandidates = const <HealthMeasurementCandidate>[],
    this.errorMessage,
    this.lastSyncedAt,
    this.scopeId = '',
  });

  /// 当前设备是否支持原生健康数据读取（国产无 GMS Android 为 `false`）。
  final bool supported;

  /// 当前登录账号是否已关联开启 Apple 健康同步（按账号作用域隔离持久化）。
  final bool connected;

  /// 是否正在拉取健康权限或刷新今日活动/测量样本。
  final bool loading;

  /// 是否正在批量导入选中的身体指标候选。
  final bool importing;

  /// 始终锚定业务「今天」（`state.today`）计算的热量差汇总，供桌面 WidgetKit 直接订阅。
  final CalorieBalanceSummary? todayBalance;

  /// 针对当前查看日期（`selectedDate` 或 `today`）计算的热量差汇总，供 `BodyScreen` 展示。
  final CalorieBalanceSummary? selectedDateBalance;

  /// 近 30 天内尚未落库且未被忽略的 HealthKit 体重/体脂率/血压候选列表。
  final List<HealthMeasurementCandidate> pendingImportCandidates;

  /// 最近一次健康同步或导入异常的用户友好中文提示。
  final String? errorMessage;

  /// 最近一次成功从 HealthKit 同步活动与指标数据的 UTC 时间戳（会话重置或断开时清空）。
  final DateTime? lastSyncedAt;

  /// 当前绑定的账号隔离作用域标识。
  final String scopeId;

  HealthSyncState copyWith({
    bool? supported,
    bool? connected,
    bool? loading,
    bool? importing,
    Object? todayBalance = _healthUnset,
    Object? selectedDateBalance = _healthUnset,
    List<HealthMeasurementCandidate>? pendingImportCandidates,
    Object? errorMessage = _healthUnset,
    Object? lastSyncedAt = _healthUnset,
    String? scopeId,
  }) {
    return HealthSyncState(
      supported: supported ?? this.supported,
      connected: connected ?? this.connected,
      loading: loading ?? this.loading,
      importing: importing ?? this.importing,
      todayBalance: identical(todayBalance, _healthUnset)
          ? this.todayBalance
          : todayBalance as CalorieBalanceSummary?,
      selectedDateBalance: identical(selectedDateBalance, _healthUnset)
          ? this.selectedDateBalance
          : selectedDateBalance as CalorieBalanceSummary?,
      pendingImportCandidates:
          pendingImportCandidates ?? this.pendingImportCandidates,
      errorMessage: identical(errorMessage, _healthUnset)
          ? this.errorMessage
          : errorMessage as String?,
      lastSyncedAt: identical(lastSyncedAt, _healthUnset)
          ? this.lastSyncedAt
          : lastSyncedAt as DateTime?,
      scopeId: scopeId ?? this.scopeId,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HealthSyncState &&
          supported == other.supported &&
          connected == other.connected &&
          loading == other.loading &&
          importing == other.importing &&
          todayBalance == other.todayBalance &&
          selectedDateBalance == other.selectedDateBalance &&
          listEquals(pendingImportCandidates, other.pendingImportCandidates) &&
          errorMessage == other.errorMessage &&
          lastSyncedAt == other.lastSyncedAt &&
          scopeId == other.scopeId;

  @override
  int get hashCode => Object.hash(
    supported,
    connected,
    loading,
    importing,
    todayBalance,
    selectedDateBalance,
    Object.hashAll(pendingImportCandidates),
    errorMessage,
    lastSyncedAt,
    scopeId,
  );
}

const Object _healthUnset = Object();
