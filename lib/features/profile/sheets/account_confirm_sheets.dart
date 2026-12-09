import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 柔和手账风二次确认底部弹层（替代生硬的系统原生 AlertDialog，危险操作采用陶土红强调）。
Future<bool> showProfileConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  String? note,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool destructive = false,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final tokens = ctx.tokens;
      return BodyTraceSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: destructive ? tokens.coral : tokens.inkPrimary,
                    ),
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(ctx).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: tokens.inkSecondary,
              ),
            ),
            if (note != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: tokens.canvas,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  note,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: TextButton.styleFrom(
                      backgroundColor: tokens.pill,
                      foregroundColor: tokens.inkPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 13.5),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      cancelLabel,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    style: TextButton.styleFrom(
                      backgroundColor: destructive
                          ? tokens.coralSoft
                          : tokens.charcoal,
                      foregroundColor: destructive
                          ? tokens.coral
                          : tokens.inkOnDark,
                      padding: const EdgeInsets.symmetric(vertical: 13.5),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      confirmLabel,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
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
  return result == true;
}

/// 账号注销（7 天冷静期 `DELETE /api/v1/account`）两步勾选确认底部弹层。
Future<bool> showAccountDeletionConfirmSheet(
  BuildContext context, {
  String? accountLabel,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AccountDeletionConfirmSheet(accountLabel: accountLabel),
  );
  return result == true;
}

class _AccountDeletionConfirmSheet extends StatefulWidget {
  const _AccountDeletionConfirmSheet({this.accountLabel});

  final String? accountLabel;

  @override
  State<_AccountDeletionConfirmSheet> createState() =>
      _AccountDeletionConfirmSheetState();
}

class _AccountDeletionConfirmSheetState
    extends State<_AccountDeletionConfirmSheet> {
  bool _acknowledged = false;

  /// 过滤空串与后端 `.invalid` 内部占位邮箱，严禁将占位邮箱暴露到 UI。
  String? get _safeAccountLabel {
    final raw = widget.accountLabel?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.toLowerCase().endsWith('.invalid')) return null;
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final label = _safeAccountLabel;

    return BodyTraceSheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '申请注销账号',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.coral,
                      ),
                    ),
                    if (label != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '当前账号：$label',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 无边框三段注销规则说明卡。
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.canvas,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                _AccountDeletionRuleRow(
                  icon: Icons.devices_outlined,
                  iconBg: tokens.pill,
                  iconColor: tokens.inkSecondary,
                  title: '立即退出并清理本机数据',
                  description:
                      '立即退出当前设备，并同步清除本机保存的 AI 密钥、离线快照、贴纸缓存与本地提醒。',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(),
                ),
                _AccountDeletionRuleRow(
                  icon: Icons.schedule_rounded,
                  iconBg: tokens.sageSoft,
                  iconColor: tokens.sage,
                  title: '进入 7 天注销冷静期',
                  description: '7 天内使用原手机号或邮箱重新登录，自动撤销注销并恢复全部记录。',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(),
                ),
                _AccountDeletionRuleRow(
                  icon: Icons.person_off_outlined,
                  iconBg: tokens.coralSoft,
                  iconColor: tokens.coral,
                  title: '期满正式封存并释放账号',
                  description:
                      '满 7 天未登录正式封存账号、释放手机号/邮箱并解除关联绑定；此后同号登录为全新账号。',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 合规必选知情确认勾选行（保留 Step 02 合规测试 Key）。
          Semantics(
            checked: _acknowledged,
            button: true,
            label: '我已知晓上述规则，确认申请注销当前账号',
            child: Material(
              color: _acknowledged ? tokens.coralSoft : tokens.pill,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('account-delete-ack-checkbox'),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _acknowledged = !_acknowledged);
                },
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _acknowledged
                              ? tokens.coral
                              : tokens.pillMuted,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: _acknowledged
                            ? Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: tokens.inkOnDark,
                              )
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '我已知晓上述规则，确认申请注销当前账号',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            color: _acknowledged
                                ? tokens.coral
                                : tokens.inkPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),

          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.pill,
                    foregroundColor: tokens.inkPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 13.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '我再想想',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextButton(
                  key: const ValueKey('account-delete-confirm-btn'),
                  onPressed: _acknowledged
                      ? () {
                          HapticFeedback.mediumImpact();
                          Navigator.of(context).pop(true);
                        }
                      : null,
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.coralSoft,
                    foregroundColor: tokens.coral,
                    disabledBackgroundColor: tokens.pillMuted,
                    disabledForegroundColor: tokens.inkMuted,
                    padding: const EdgeInsets.symmetric(vertical: 13.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '申请注销账号',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AccountDeletionRuleRow extends StatelessWidget {
  const _AccountDeletionRuleRow({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
