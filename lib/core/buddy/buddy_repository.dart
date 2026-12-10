/// 1 对 1 饭搭子与 APNs 推送设备仓储层（复用主 [BodyTraceApiClient] 会话与 401 钩子）。
library;

import 'package:uuid/uuid.dart';

import '../network/api_client.dart';
import 'buddy_models.dart';

/// 封装 `/api/v1/buddy/*` 与 `/api/v1/devices/push-token` HTTP 契约。
class BuddyRepository {
  BuddyRepository(this._api, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final BodyTraceApiClient _api;
  final Uuid _uuid;

  /// 获取当前用户与搭子今日食光看板。
  Future<BuddyTodayDashboard> fetchToday() async {
    final data = await _api.get('/api/v1/buddy/today');
    return BuddyTodayDashboard.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  /// 生成 6 位绑定邀请码（24 小时有效）。
  Future<BuddyInviteInfo> createInvite() async {
    final data = await _api.post('/api/v1/buddy/invite');
    final map = Map<String, dynamic>.from(data as Map);
    return BuddyInviteInfo.fromJson(
      Map<String, dynamic>.from(map['invite'] as Map),
    );
  }

  /// 输入 6 位邀请码绑定 1 对 1 专属饭搭子。
  Future<BuddyTodayDashboard> bindByCode(String code) async {
    final data = await _api.post(
      '/api/v1/buddy/bind',
      data: <String, dynamic>{'code': code.trim()},
    );
    return BuddyTodayDashboard.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  /// 更新本人向搭子共享餐照缩略图或具体热量数值的隐私开关。
  Future<BuddyPreferences> updatePreferences({
    bool? sharePhotos,
    bool? shareCalories,
  }) async {
    final body = <String, dynamic>{};
    if (sharePhotos != null) body['sharePhotos'] = sharePhotos;
    if (shareCalories != null) body['shareCalories'] = shareCalories;
    final data = await _api.patch('/api/v1/buddy/preferences', data: body);
    final map = Map<String, dynamic>.from(data as Map);
    return BuddyPreferences.fromJson(
      Map<String, dynamic>.from(map['preferences'] as Map),
    );
  }

  /// 立即解除当前 1 对 1 饭搭子关系。
  Future<void> unbind() async {
    await _api.delete('/api/v1/buddy');
  }

  /// 向搭子发送一条温和预设提醒打卡（自动附带 UUID 幂等请求编号）。
  Future<BuddyNudgeSendResult> sendNudge(
    BuddyNudgePresetKey preset, {
    String? requestId,
  }) async {
    final data = await _api.post(
      '/api/v1/buddy/nudge',
      data: <String, dynamic>{
        'presetKey': preset.wireKey,
        'requestId': requestId ?? _uuid.v4(),
      },
    );
    return BuddyNudgeSendResult.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  /// 将全部未读搭子提醒标记为已读。
  Future<void> markNudgesRead() async {
    await _api.post('/api/v1/buddy/nudges/read');
  }

  /// 注册/更新本机 APNs 推送令牌并换取受限小组件同步令牌 `widgetToken`。
  Future<DevicePushRegistration> registerDevicePushToken({
    required String deviceId,
    required String platform,
    String? apnsToken,
    String apnsEnvironment = 'production',
  }) async {
    final body = <String, dynamic>{
      'deviceId': deviceId,
      'platform': platform,
      'apnsEnvironment': apnsEnvironment,
    };
    if (apnsToken != null && apnsToken.trim().isNotEmpty) {
      body['apnsToken'] = apnsToken.trim();
    }
    final data = await _api.put('/api/v1/devices/push-token', data: body);
    final map = Map<String, dynamic>.from(data as Map);
    return DevicePushRegistration.fromJson(
      Map<String, dynamic>.from(map['device'] as Map),
    );
  }

  /// 退出登录或切服时注销本机推送令牌与受限小组件令牌。
  Future<void> unregisterDevicePushToken({String? deviceId}) async {
    await _api.delete(
      '/api/v1/devices/push-token',
      data: deviceId == null ? null : <String, dynamic>{'deviceId': deviceId},
    );
  }
}
