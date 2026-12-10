import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/buddy/buddy_provider.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import 'widgets/buddy_bind_view.dart';
import 'widgets/buddy_nudge_panel.dart';
import 'widgets/buddy_today_meal_list.dart';

/// 饭搭子空间二级页面：承载 1 对 1 邀请码绑定、双人今日食光对比、温和催打卡与共享隐私设置。
class BuddySpaceScreen extends ConsumerStatefulWidget {
  const BuddySpaceScreen({super.key, this.initialInviteCode});

  /// 通过 `bodytrace://buddy/join?code=XXXXXX` 深链传入的可选预填 6 位绑定码。
  final String? initialInviteCode;

  @override
  ConsumerState<BuddySpaceScreen> createState() => _BuddySpaceScreenState();
}

class _BuddySpaceScreenState extends ConsumerState<BuddySpaceScreen> {
  bool _permissionAsked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(buddyControllerProvider.notifier);
      unawaited(
        notifier.refresh(silent: false).then((_) {
          if (!mounted) return;
          unawaited(notifier.markNudgesRead());
          if (!_permissionAsked && ref.read(buddyControllerProvider).isBound) {
            _permissionAsked = true;
            unawaited(notifier.requestPushPermissionIfNeeded());
          }
        }),
      );
    });
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    showBodyTraceToast(context, msg, isError: isError, aboveDock: false);
  }

  Future<void> _generateInvite() async {
    try {
      await ref.read(buddyControllerProvider.notifier).createInvite();
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _toast('已生成新的 6 位专属口令');
      _askPushPermissionOnce();
    } catch (error) {
      _toast(formatUserError(error, fallback: '生成口令失败，请稍后重试。'), isError: true);
    }
  }

  void _askPushPermissionOnce() {
    if (_permissionAsked || !mounted) return;
    _permissionAsked = true;
    unawaited(
      ref.read(buddyControllerProvider.notifier).requestPushPermissionIfNeeded(),
    );
  }

  Future<void> _copyInvite(BuddyInviteInfo invite) async {
    await Clipboard.setData(
      ClipboardData(
        text: '来做我的 BodyTrace 饭搭子吧！在「饭搭子」页面输入 6 位口令 ${invite.code} 即可绑定 ✦',
      ),
    );
    HapticFeedback.lightImpact();
    _toast('已复制口令 ${invite.code}，快发给好友吧');
  }

  Future<void> _bindByCode(String code) async {
    try {
      await ref.read(buddyControllerProvider.notifier).bindByCode(code);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _toast('绑定成功！已开启双人共享食光 ✦');
      _askPushPermissionOnce();
    } catch (error) {
      _toast(formatUserError(error, fallback: '绑定失败，请核对口令后重试。'), isError: true);
    }
  }

  Future<void> _sendNudge(BuddyNudgePresetKey preset) async {
    try {
      final result = await ref
          .read(buddyControllerProvider.notifier)
          .sendNudge(preset);
      if (!mounted) return;
      final hint = result.pushStatus == 'sent'
          ? '已向对方发送推送提醒 ✦'
          : '已记录温和提醒 ✦';
      _toast(hint);
    } catch (error) {
      _toast(formatUserError(error, fallback: '发送提醒失败，请稍后再试。'), isError: true);
    }
  }

  Future<void> _updatePrefs({bool? sharePhotos, bool? shareCalories}) async {
    try {
      await ref
          .read(buddyControllerProvider.notifier)
          .updatePreferences(
            sharePhotos: sharePhotos,
            shareCalories: shareCalories,
          );
      if (!mounted) return;
      HapticFeedback.selectionClick();
      _toast('已更新共享隐私设置');
    } catch (error) {
      _toast(formatUserError(error, fallback: '更新设置失败，请稍后重试。'), isError: true);
    }
  }

  Future<void> _confirmUnbind() async {
    final tokens = context.tokens;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return BodyTraceSheetFrame(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '解除饭搭子绑定？',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '解除后将立即停止共享每日饮食，并清空双方桌面上的饭搭子小组件。',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Material(
                      color: tokens.pill,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        onTap: () => Navigator.of(sheetCtx).pop(false),
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          child: Text(
                            '先留着',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Material(
                      color: tokens.coralSoft,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        key: const ValueKey('buddy-confirm-unbind-sheet-btn'),
                        onTap: () => Navigator.of(sheetCtx).pop(true),
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          child: Text(
                            '确认解绑',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: tokens.coral,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != true || !mounted) return;
    try {
      await ref.read(buddyControllerProvider.notifier).unbind();
      if (!mounted) return;
      _toast('已解除绑定并清空共享小组件');
    } catch (error) {
      _toast(formatUserError(error, fallback: '解绑失败，请稍后重试。'), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // 监听从“未绑定 -> 已绑定”切换（如邀请方停留本页等待对方输入口令），及时补弹通知授权框。
    ref.listen<bool>(
      buddyControllerProvider.select((s) => s.isBound),
      (prev, next) {
        if (next && prev != true) _askPushPermissionOnce();
      },
    );
    // 仅订阅非秒级变化字段，将 15 分钟冷却倒计时的每秒刷新隔离到 BuddyNudgePanel 内部。
    final viewTuple = ref.watch(
      buddyControllerProvider.select(
        (s) => (s.loading, s.busy, s.dashboard),
      ),
    );
    final isLoading = viewTuple.$1;
    final isBusy = viewTuple.$2;
    final dashboard = viewTuple.$3;
    final isBound = dashboard?.isBound == true;
    final isDemo = ref.watch(
      bodyTraceControllerProvider.select((s) => s.isDemo),
    );
    final wash = isBound ? AmbientWash.green : AmbientWash.peach;

    return AmbientScaffold(
      wash: wash,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                // 顶部返回胶囊 + 标题
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BodyTraceTokens.pagePaddingH,
                    8,
                    BodyTraceTokens.pagePaddingH,
                    8,
                  ),
                  child: Row(
                    children: [
                      AiryCard(
                        radius: 999,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        onTap: () => Navigator.of(context).maybePop(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 14,
                              color: tokens.inkPrimary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '返回',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '饭搭子',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      if (isDemo) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.card,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '演示',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: tokens.sage,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      const SizedBox(width: 64),
                    ],
                  ),
                ),

                // 主体内容（支持下拉刷新）
                Expanded(
                  child: RefreshIndicator(
                    color: tokens.charcoal,
                    onRefresh: () => ref
                        .read(buddyControllerProvider.notifier)
                        .refresh(silent: false),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        BodyTraceTokens.pagePaddingH,
                        8,
                        BodyTraceTokens.pagePaddingH,
                        32,
                      ),
                      children: [
                        if (isLoading && dashboard == null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 80),
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: tokens.charcoal,
                              ),
                            ),
                          )
                        else if (dashboard == null)
                          AiryCard(
                            radius: BodyTraceTokens.cardRadius,
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                Text(
                                  '暂时无法加载饭搭子信息',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '请检查网络连接后下拉重试。',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: tokens.charcoal,
                                    foregroundColor: tokens.inkOnDark,
                                    shape: const StadiumBorder(),
                                  ),
                                  onPressed: () => ref
                                      .read(buddyControllerProvider.notifier)
                                      .refresh(silent: false),
                                  child: const Text('重新加载'),
                                ),
                              ],
                            ),
                          )
                        else if (!dashboard.isBound || dashboard.buddy == null)
                          BuddyBindView(
                            activeInvite: dashboard.activeInvite,
                            busy: isBusy,
                            initialInviteCode: widget.initialInviteCode,
                            onGenerateInvite: _generateInvite,
                            onCopyInvite: _copyInvite,
                            onSubmitCode: _bindByCode,
                          )
                        else ...[
                          BuddyComparisonSummaryCard(
                            buddy: dashboard.buddy!,
                            me: dashboard.me,
                            streakDays: dashboard.streakDays,
                          ),
                          const SizedBox(height: 14),
                          Consumer(
                            builder: (context, panelRef, _) {
                              final cooldownSec = panelRef.watch(
                                buddyControllerProvider.select(
                                  (s) => s.cooldownRemainingSeconds,
                                ),
                              );
                              return BuddyNudgePanel(
                                buddyName: dashboard.buddy!.displayName,
                                cooldownRemainingSeconds: cooldownSec,
                                remainingToday: dashboard.nudgeRemainingToday,
                                busy: isBusy,
                                latestReceived: dashboard.latestReceivedNudge,
                                latestSent: dashboard.latestSentNudge,
                                onSendNudge: _sendNudge,
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          BuddyTodayMealListCard(buddy: dashboard.buddy!),
                          const SizedBox(height: 14),
                          BuddyPrivacyAndWidgetCard(
                            preferences: dashboard.myPreferences,
                            busy: isBusy,
                            onTogglePhotos: (v) =>
                                _updatePrefs(sharePhotos: v),
                            onToggleCalories: (v) =>
                                _updatePrefs(shareCalories: v),
                            onUnbind: _confirmUnbind,
                          ),
                        ],
                      ],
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
}
