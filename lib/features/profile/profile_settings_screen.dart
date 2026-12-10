import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/buddy/buddy_provider.dart';
import '../../core/config/app_config.dart';
import '../../core/legal/legal_documents.dart';
import '../../core/models/meal_models.dart';
import '../../core/models/profile_models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/debug_log_store.dart';
import '../../core/notifications/supplement_reminder_models.dart';
import '../../core/notifications/supplement_reminder_provider.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/debug_log_sheet.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../ai/deepseek_config_sheet.dart';
import '../legal/legal_document_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../supplements/supplement_reminder_sheet.dart';
import 'profile_editor_sheets.dart';

/// Secondary Settings & Account page pushed from the top-right gear capsule on
/// [ProfileScreen]. Keeps preferences, privacy/data, and debug controls neatly
/// out of the main editorial profile surface while reserving room for Pro.
class ProfileSettingsScreen extends ConsumerStatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  ConsumerState<ProfileSettingsScreen> createState() =>
      _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends ConsumerState<ProfileSettingsScreen> {
  bool _clearing = false;
  bool _mutatingAccount = false;
  bool _deletingAccount = false;

  bool get _busy => _clearing || _mutatingAccount || _deletingAccount;

  void _safePop() {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == true &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  String _platformCutoutLabel() {
    if (kIsWeb) return 'Web 端侧预览';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => '本地 U²-Netp',
      TargetPlatform.iOS => 'Apple Vision',
      _ => '端侧离线引擎',
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final reminder = ref.watch(
      supplementReminderControllerProvider.select(
        (s) => (
          s.preferences.masterEnabled,
          s.preferences.mode,
          s.preferences.eveningTime,
          s.preferences.enabledSlotCount,
          s.permissionStatus,
        ),
      ),
    );
    final reminderEnabled = reminder.$1;
    final reminderDenied = reminder.$5 == ReminderPermissionStatus.denied;
    final reminderUnsupported =
        reminder.$5 == ReminderPermissionStatus.unsupported;
    final reminderActive =
        reminderEnabled && !reminderDenied && !reminderUnsupported;
    final reminderSubtitle = reminderUnsupported
        ? '当前版本本地推送优先支持 iOS（偏好可先保存）'
        : !reminderEnabled
        ? '晚间统一或按昼夜时段提醒，打卡后自动静音'
        : reminderDenied
        ? '系统通知未开启 · 点此前往系统设置授权'
        : reminder.$2 == SupplementReminderMode.eveningDigest
        ? '晚间 ${reminder.$3.formatted} 统一汇总当日未打卡项'
        : '按昼夜时段分开提醒 · 已开 ${reminder.$4} 个时段';
    final reminderChipLabel = reminderUnsupported
        ? '仅 iOS'
        : reminderActive
        ? '已开启'
        : reminderEnabled && reminderDenied
        ? '待授权'
        : '未开启';
    final aiConfig = ref.read(bodyTraceControllerProvider.notifier).aiConfig;
    final aiSubtitle = aiConfig == null
        ? '未配置 · 支持 DeepSeek 官方与 OpenAI 兼容视觉模型'
        : aiConfig.isOfficialDeepSeek
        ? '${aiConfig.model} · 直连 DeepSeek 官方（自动联网）'
        : '${aiConfig.model} · ${aiConfig.hostLabel}${aiConfig.supportsVision ? " · 支持看图" : ""}';
    final topFadeColor = tokens
        .ambientGradient(AmbientWash.lavender)
        .colors
        .first;
    final showDebugSection =
        kDebugMode || state.baseUrl != AppConfig.defaultBaseUrl();

    return PopScope(
      canPop: !_busy,
      child: AmbientScaffold(
        wash: AmbientWash.lavender,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Stack(
              children: [
                ListView(
                  padding: const EdgeInsets.fromLTRB(
                    BodyTraceTokens.pagePaddingH,
                    10,
                    BodyTraceTokens.pagePaddingH,
                    32,
                  ),
                  children: [
                    // Top Navigation Header
                    Row(
                      children: [
                        Material(
                          color: tokens.card.withValues(alpha: 0.78),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _busy
                                ? null
                                : () => Navigator.of(context).maybePop(),
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Icon(
                                Icons.chevron_left_rounded,
                                size: 22,
                                color: _busy
                                    ? tokens.inkMuted
                                    : tokens.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '设置与账号',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ],
                    ),
                  const SizedBox(height: 18),

                  // Group 1: AI & Membership
                  const _SettingsSectionHeader('AI 与手账扩展'),
                  AiryCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        _SettingsTile(
                          icon: Icons.auto_awesome_rounded,
                          iconBg: tokens.blueSoft,
                          iconColor: tokens.blue,
                          title: 'AI 模型与本机 API Key',
                          subtitle: aiSubtitle,
                          trailing: _StatusChip(
                            label: state.deepSeekKeyConfigured ? '已就绪' : '未配置',
                            active: state.deepSeekKeyConfigured,
                          ),
                          onTap: _busy ? null : () => showDeepSeekConfig(context),
                        ),
                        if (AppConfig.enableProPreview) ...[
                          const Divider(),
                          _SettingsTile(
                            icon: Icons.workspace_premium_rounded,
                            iconBg: tokens.honeySoft,
                            iconColor: tokens.proGoldAccent,
                            title: 'BodyTrace Pro 会员计划',
                            subtitle: '健康自动同步 · 桌面小组件 · 手账皮肤',
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                gradient: tokens.proBookmarkGradient,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '筹备中',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.proGoldInk,
                                ),
                              ),
                            ),
                            onTap: () => showProPreviewSheet(context),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Group 2: Preferences & On-device Capabilities
                  const _SettingsSectionHeader('偏好与本机能力'),
                  AiryCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        _SettingsSegmentedRow<ThemeMode>(
                          key: const ValueKey('settings-theme-mode-row'),
                          icon: switch (state.themeMode) {
                            ThemeMode.dark => Icons.dark_mode_outlined,
                            ThemeMode.light => Icons.light_mode_outlined,
                            ThemeMode.system => Icons.contrast_rounded,
                          },
                          iconBg: tokens.lavenderSoft,
                          iconColor: tokens.lavender,
                          title: '外观主题',
                          subtitle: switch (state.themeMode) {
                            ThemeMode.system => '跟随系统外观，自动在浅色与暗夜手账间切换',
                            ThemeMode.light => '固定浅色手账 · 暖奶白纸面与柔粉晕染',
                            ThemeMode.dark => '固定暗夜手账 · 暖深炭纸面与低眩光层次',
                          },
                          selected: state.themeMode,
                          items: const [
                            (ThemeMode.system, '跟随系统'),
                            (ThemeMode.light, '浅色'),
                            (ThemeMode.dark, '深色'),
                          ],
                          onChanged: _busy
                              ? null
                              : (mode) => ref
                                    .read(bodyTraceControllerProvider.notifier)
                                    .setThemeMode(mode),
                        ),
                        const Divider(),
                        _SettingsSegmentedRow<CaptureDefaultMode>(
                          key: const ValueKey('settings-capture-default-row'),
                          icon: Icons.add_circle_outline_rounded,
                          iconBg: tokens.sageSoft,
                          iconColor: tokens.sage,
                          title: '底部 + 默认打开',
                          subtitle: switch (state.captureDefaultMode) {
                            CaptureDefaultMode.lastUsed =>
                              '记住上次在相机与输入台之间的选择',
                            CaptureDefaultMode.input =>
                              '每次点底部 + 直接进入文字、搜库与 AI 输入台',
                            CaptureDefaultMode.camera =>
                              '每次点底部 + 直接打开一拍即贴餐照相机',
                          },
                          selected: state.captureDefaultMode,
                          items: const [
                            (CaptureDefaultMode.lastUsed, '上次使用'),
                            (CaptureDefaultMode.input, '输入台'),
                            (CaptureDefaultMode.camera, '相机'),
                          ],
                          onChanged: _busy
                              ? null
                              : (mode) => ref
                                    .read(bodyTraceControllerProvider.notifier)
                                    .setCaptureDefaultMode(mode),
                        ),
                        const Divider(),
                        _SettingsTile(
                          key: const ValueKey(
                            'settings-supplement-reminder-tile',
                          ),
                          icon: Icons.notifications_none_rounded,
                          iconBg: tokens.honeySoft,
                          iconColor: tokens.proGoldAccent,
                          title: '补剂昼夜提醒',
                          subtitle: reminderSubtitle,
                          trailing: _StatusChip(
                            label: reminderChipLabel,
                            active: reminderActive,
                          ),
                          onTap: _busy
                              ? null
                              : () => showSupplementReminderSheet(context),
                        ),
                        const Divider(),
                        _SettingsTile(
                          icon: Icons.schedule_rounded,
                          iconBg: tokens.lavenderSoft,
                          iconColor: tokens.lavender,
                          title: '饮食业务时区',
                          subtitle: '统一 UTC+8 避免跨时区错位',
                          trailingValue: 'Asia/Shanghai',
                        ),
                        const Divider(),
                        _SettingsTile(
                          icon: Icons.auto_fix_high_rounded,
                          iconBg: tokens.honeySoft,
                          iconColor: tokens.proGoldAccent,
                          title: '一拍即贴端侧抠图引擎',
                          subtitle: '当前设备离线运行，不上传原图',
                          trailingValue: _platformCutoutLabel(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Group 3: Data & Account
                  const _SettingsSectionHeader('数据与账号'),
                  AiryCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        _SettingsTile(
                          icon: Icons.delete_sweep_outlined,
                          iconBg: tokens.coralSoft,
                          iconColor: tokens.coral,
                          title: '清空全部历史记录',
                          titleColor: tokens.coral,
                          subtitle: '保留个人食物库、补剂配置与每日目标',
                          trailing: _clearing
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: tokens.coral,
                                  ),
                                )
                              : null,
                          onTap: _busy ? null : _confirmClearRecords,
                        ),
                        if (!state.isDemo) ...[
                          const Divider(),
                          _SettingsTile(
                            key: const ValueKey('settings-delete-account-tile'),
                            icon: Icons.person_remove_outlined,
                            iconBg: tokens.coralSoft,
                            iconColor: tokens.coral,
                            title: '注销账号',
                            titleColor: tokens.coral,
                            subtitle: '7 天冷静期 · 期满封存账号并释放手机号',
                            trailing: _deletingAccount
                                ? SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: tokens.coral,
                                    ),
                                  )
                                : null,
                            onTap: _busy
                                ? null
                                : () => _confirmDeleteAccount(
                                    state.user?.displayAccountLabel,
                                  ),
                          ),
                        ],
                        const Divider(),
                        _SettingsTile(
                          icon: Icons.logout_rounded,
                          iconBg: tokens.pill,
                          iconColor: tokens.inkSecondary,
                          title: state.isDemo ? '返回登录页（连接真实账号）' : '退出当前账号',
                          subtitle: state.isDemo
                              ? '结束本地贴纸演示，登录云端账号'
                              : '将同步清除本机保存的 AI 密钥',
                          onTap: _busy
                              ? null
                              : () => _confirmSignOut(isDemo: state.isDemo),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Group 4: Legal & Compliance
                  const _SettingsSectionHeader('关于与合规'),
                  AiryCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        _SettingsTile(
                          key: const ValueKey('settings-privacy-tile'),
                          icon: Icons.privacy_tip_outlined,
                          iconBg: tokens.sageSoft,
                          iconColor: tokens.sage,
                          title: '隐私政策',
                          subtitle: '数据收集范围、端侧离线抠图与本机加密 AI 密钥说明',
                          onTap: _busy
                              ? null
                              : () => openLegalDocument(
                                  context,
                                  LegalDocType.privacy,
                                ),
                        ),
                        const Divider(),
                        _SettingsTile(
                          key: const ValueKey('settings-terms-tile'),
                          icon: Icons.description_outlined,
                          iconBg: tokens.lavenderSoft,
                          iconColor: tokens.lavender,
                          title: '用户协议',
                          subtitle: '服务使用规范、7 天注销冷静期与非医疗健康声明',
                          onTap: _busy
                              ? null
                              : () => openLegalDocument(
                                  context,
                                  LegalDocType.terms,
                                ),
                        ),
                        const Divider(),
                        _SettingsTile(
                          key: const ValueKey('settings-replay-onboarding-tile'),
                          icon: Icons.collections_bookmark_outlined,
                          iconBg: tokens.honeySoft,
                          iconColor: tokens.proGoldAccent,
                          title: '欢迎引导页',
                          subtitle: '重温 BodyTrace 贴纸手账首次体验',
                          onTap: _busy
                              ? null
                              : () => Navigator.of(context).push(
                                  PageRouteBuilder<void>(
                                    pageBuilder: (_, _, _) =>
                                        const OnboardingScreen(isReplay: true),
                                    transitionsBuilder: (_, anim, _, child) =>
                                        FadeTransition(
                                          opacity: anim,
                                          child: child,
                                        ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),

                  // Group 4: Developer Debugging (Isolated at bottom)
                  if (showDebugSection) ...[
                    const SizedBox(height: 16),
                    const _SettingsSectionHeader('开发者调试'),
                    AiryCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Column(
                        children: [
                          if (kDebugMode)
                            _SettingsTile(
                              icon: Icons.dns_outlined,
                              iconBg: tokens.pill,
                              iconColor: tokens.inkSecondary,
                              title: 'BodyTrace 服务端地址',
                              subtitle: state.baseUrl,
                              onTap: _busy
                                  ? null
                                  : () => _editServerUrl(state.baseUrl),
                            )
                          else if (state.baseUrl != AppConfig.defaultBaseUrl())
                            _SettingsTile(
                              icon: Icons.restore_rounded,
                              iconBg: tokens.pill,
                              iconColor: tokens.inkSecondary,
                              title: '恢复默认服务端',
                              subtitle: state.baseUrl,
                              onTap: _busy
                                  ? null
                                  : () => _saveServerUrl(
                                      AppConfig.defaultBaseUrl(),
                                    ),
                            ),
                          if (kDebugMode) ...[
                            const Divider(),
                            ListenableBuilder(
                              listenable: DebugLogStore.instance,
                              builder: (ctx, _) => _SettingsTile(
                                icon: Icons.bug_report_outlined,
                                iconBg: tokens.pill,
                                iconColor: tokens.inkSecondary,
                                title: '接口调试日志（Debug）',
                                subtitle:
                                    '已记录 ${DebugLogStore.instance.entries.length} 条脱敏 HTTP 请求',
                                onTap: () => showDebugLogSheet(ctx),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),

              // Top 12pt soft lavender dissolve matching SupplementsScreen & BodyScreen
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 12,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          topFadeColor,
                          topFadeColor.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Future<void> _editServerUrl(String current) async {
    if (_busy) return;
    final saved = await showServerUrlEditorSheet(context, currentUrl: current);
    if (saved == null || saved.isEmpty || !mounted) return;
    await _saveServerUrl(saved);
  }

  Future<void> _saveServerUrl(String url) async {
    if (_busy) return;
    final state = ref.read(bodyTraceControllerProvider);
    final target = AppConfig.serverUri(AppConfig.normalizeBaseUrl(url));
    final currentOrigin = AppConfig.serverUri(state.baseUrl)?.origin;
    final switchingOrigin =
        state.isAuthenticated &&
        target != null &&
        currentOrigin != null &&
        target.origin != currentOrigin;
    if (switchingOrigin) {
      final confirmed = await showProfileConfirmSheet(
        context,
        title: '切换服务端？',
        message:
            '切换到 ${target.origin} 将退出当前账号，并清除本机 AI 密钥、贴纸缓存和待核对餐照的本地原图。',
        confirmLabel: '确认切换',
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    setState(() => _mutatingAccount = true);
    try {
      if (switchingOrigin) {
        await ref
            .read(buddyControllerProvider.notifier)
            .unregisterCurrentDeviceBeforeSignOut();
      }
      await ref.read(bodyTraceControllerProvider.notifier).updateBaseUrl(url);
      if (!mounted) return;
      final after = ref.read(bodyTraceControllerProvider);
      if (!after.isAuthenticated) {
        _safePop();
      } else {
        showProfileFloatingFeedback(
          context,
          '服务端地址已更新',
          aboveDock: false,
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      showProfileFloatingFeedback(
        context,
        error.message,
        isError: true,
        aboveDock: false,
      );
    } finally {
      if (mounted) setState(() => _mutatingAccount = false);
    }
  }

  Future<void> _confirmClearRecords() async {
    if (_busy) return;
    final ok = await showProfileConfirmSheet(
      context,
      title: '清空全部历史记录？',
      message: '将删除饮食记录、餐次照片、身体指标、补剂服用记录与力量训练打卡。',
      note: '个人食物库、补剂配置、训练动作清单、每日目标和基础资料会完整保留。',
      confirmLabel: '确认清空',
      destructive: true,
    );
    if (!ok || !mounted) return;

    setState(() => _clearing = true);
    late final ClearRecordsResult result;
    try {
      result = await ref
          .read(bodyTraceControllerProvider.notifier)
          .clearAllRecords();
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '清空失败，请稍后重试。';
      showProfileFloatingFeedback(
        context,
        message,
        isError: true,
        aboveDock: false,
      );
      return;
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    showProfileFloatingFeedback(
      context,
      '已清空：饮食 ${result.mealEntries} · 指标 ${result.measurements} · 补剂 ${result.supplementIntakes} · 训练 ${result.workoutLogs}',
      aboveDock: false,
    );
  }

  Future<void> _confirmSignOut({required bool isDemo}) async {
    if (_busy) return;
    if (isDemo) {
      setState(() => _mutatingAccount = true);
      HapticFeedback.selectionClick();
      try {
        await ref.read(bodyTraceControllerProvider.notifier).signOut();
        _safePop();
      } finally {
        if (mounted) setState(() => _mutatingAccount = false);
      }
      return;
    }

    final ok = await showProfileConfirmSheet(
      context,
      title: '退出当前账号？',
      message: '云端饮食与身体记录会完整保留；退出后将清除本机加密保存的 AI API Key 与本地贴纸缓存。',
      cancelLabel: '先不退出',
      confirmLabel: '确认退出',
    );
    if (!ok || !mounted) return;
    setState(() => _mutatingAccount = true);
    HapticFeedback.selectionClick();
    try {
      await ref
          .read(buddyControllerProvider.notifier)
          .unregisterCurrentDeviceBeforeSignOut();
      await ref.read(bodyTraceControllerProvider.notifier).signOut();
      _safePop();
    } finally {
      if (mounted) setState(() => _mutatingAccount = false);
    }
  }

  Future<void> _confirmDeleteAccount(String? accountLabel) async {
    if (_busy) return;
    final confirmed = await showAccountDeletionConfirmSheet(
      context,
      accountLabel: accountLabel,
    );
    if (!confirmed || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .requestAccountDeletion();
      HapticFeedback.mediumImpact();
      _safePop();
    } catch (error) {
      if (!mounted) return;
      showProfileFloatingFeedback(
        context,
        formatUserError(error, fallback: '注销申请提交失败，请检查网络后重试。'),
        isError: true,
        aboveDock: false,
      );
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }
}

class _SettingsSectionHeader extends StatelessWidget {
  const _SettingsSectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: tokens.inkMuted,
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.titleColor,
    this.trailingValue,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Color? titleColor;
  final String? trailingValue;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: titleColor ?? tokens.inkPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailingValue != null) ...[
            const SizedBox(width: 8),
            Text(
              trailingValue!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: tokens.inkSecondary,
              ),
            ),
          ],
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: tokens.inkMuted,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: content,
    );
  }
}

class _SettingsSegmentedRow<T> extends StatelessWidget {
  const _SettingsSegmentedRow({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final disabled = onChanged == null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 17, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.pill,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                for (final (value, label) in items)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: value == selected,
                      enabled: !disabled,
                      label: '$title $label',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: disabled || value == selected
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                onChanged!(value);
                              },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: value == selected
                                ? (disabled
                                      ? tokens.pillMuted
                                      : tokens.charcoal)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: value == selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: value == selected
                                  ? (disabled
                                        ? tokens.inkMuted
                                        : tokens.inkOnDark)
                                  : (disabled
                                        ? tokens.inkMuted
                                        : tokens.inkSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: active ? tokens.sageSoft : tokens.pill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(
              color: active ? tokens.sage : tokens.inkMuted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: active ? tokens.sage : tokens.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
