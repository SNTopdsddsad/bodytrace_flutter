/// Step 10 · Apple HealthKit 原生只读通道网关抽象与 `MethodChannel` 实现。
///
/// 通过自研 `'com.aigcwe.bodytrace/health_sync'` 通道只读获取活动能量、基础能量、
/// 步数、训练记录及近 30 天体重/体脂率/血压样本；绝不向系统健康库写入数据，
/// 在 Android 无 GMS 设备或未挂载原生插件的测试环境中平滑降级为 `supported: false`。
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'health_models.dart';

/// 与 iOS `HealthKitPlugin.swift` 及 Android 空实现对齐的原生通信通道名。
const String kHealthSyncChannelName = 'com.aigcwe.bodytrace/health_sync';

/// 健康数据只读同步网关接口（便于集成测试与 Widget 测试无副作用替换桩实现）。
abstract class HealthSyncGateway {
  /// 查询当前设备是否支持原生健康数据读取。
  Future<HealthAvailability> getAvailability();

  /// 拉起系统只读授权面板（iOS HealthKit 隐私模型仅告知授权流程已请求完成）。
  Future<bool> requestReadAuthorization();

  /// 读取指定 `Asia/Shanghai` 业务日（`YYYY-MM-DD`）的累计能量消耗、步数与训练记录。
  Future<HealthDailyActivity> readDailyActivity(String date);

  /// 读取近 [days] 天（默认 30 天，`Asia/Shanghai` 边界）的体重、体脂率与血压样本。
  Future<List<HealthMeasurementSample>> readRecentMeasurements({int days = 30});
}

/// 基于 Flutter [MethodChannel] 的默认健康同步网关实现。
///
/// 注意：不在未模拟通道上启动额外的 Dart `Timer`（如 `.timeout`），
/// 保证无头 Widget 测试默认环境下不产生任何悬挂定时器。
class MethodChannelHealthSyncGateway implements HealthSyncGateway {
  const MethodChannelHealthSyncGateway({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kHealthSyncChannelName);

  final MethodChannel _channel;

  @override
  Future<HealthAvailability> getAvailability() async {
    if (kIsWeb) return HealthAvailability.unsupported;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getAvailability',
      );
      return HealthAvailability.fromMap(raw);
    } on MissingPluginException {
      return HealthAvailability.unsupported;
    } on PlatformException catch (error) {
      return HealthAvailability(
        supported: false,
        platform: 'unknown',
        reason: error.code,
      );
    } on TypeError {
      return HealthAvailability.unsupported;
    }
  }

  @override
  Future<bool> requestReadAuthorization() async {
    if (kIsWeb) return false;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'requestReadAuthorization',
      );
      return raw?['requested'] == true;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<HealthDailyActivity> readDailyActivity(String date) async {
    if (kIsWeb) return HealthDailyActivity.empty(date);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'readDailyActivity',
        <String, dynamic>{'date': date},
      );
      return HealthDailyActivity.fromMap(raw, fallbackDate: date);
    } on MissingPluginException {
      return HealthDailyActivity.empty(date);
    }
  }

  @override
  Future<List<HealthMeasurementSample>> readRecentMeasurements({
    int days = 30,
  }) async {
    if (kIsWeb) return const <HealthMeasurementSample>[];
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'readRecentMeasurements',
        <String, dynamic>{'days': days},
      );
      final rawList = raw?['samples'];
      if (rawList is! List) return const <HealthMeasurementSample>[];
      final results = <HealthMeasurementSample>[];
      for (final item in rawList) {
        if (item is Map) {
          final parsed = HealthMeasurementSample.tryFromMap(item);
          if (parsed != null) {
            results.add(parsed);
          }
        }
      }
      return List<HealthMeasurementSample>.unmodifiable(results);
    } on MissingPluginException {
      return const <HealthMeasurementSample>[];
    }
  }
}
