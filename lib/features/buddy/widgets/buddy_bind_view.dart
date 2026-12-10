import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/buddy/buddy_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 未绑定状态下的 1 对 1 饭搭子 6 位邀请码生成与输入绑定视图。
class BuddyBindView extends StatefulWidget {
  const BuddyBindView({
    super.key,
    required this.activeInvite,
    required this.busy,
    this.initialInviteCode,
    required this.onGenerateInvite,
    required this.onCopyInvite,
    required this.onSubmitCode,
  });

  final BuddyInviteInfo? activeInvite;
  final bool busy;
  final String? initialInviteCode;
  final VoidCallback onGenerateInvite;
  final ValueChanged<BuddyInviteInfo> onCopyInvite;
  final ValueChanged<String> onSubmitCode;

  @override
  State<BuddyBindView> createState() => _BuddyBindViewState();
}

class _BuddyBindViewState extends State<BuddyBindView> {
  late final TextEditingController _codeController;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController(
      text: widget.initialInviteCode ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant BuddyBindView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialInviteCode != null &&
        widget.initialInviteCode != oldWidget.initialInviteCode &&
        widget.initialInviteCode!.isNotEmpty) {
      _codeController.text = widget.initialInviteCode!;
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  String _formatCodeWithGap(String code) {
    final clean = code.trim();
    if (clean.length != 6) return clean;
    return '${clean.substring(0, 3)} ${clean.substring(3)}';
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    widget.onSubmitCode(_codeController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final invite = widget.activeInvite;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部双贴纸视觉主角
        Column(
          children: [
            SizedBox(
              height: 92,
              width: 158,
              child: Stack(
                alignment: Alignment.center,
                children: const [
                  Positioned(
                    left: 8,
                    child: StickerHero(
                      assetPath: StickerAssets.salmon,
                      size: 84,
                      showSparkles: false,
                    ),
                  ),
                  Positioned(
                    right: 8,
                    child: StickerHero(
                      assetPath: StickerAssets.salad,
                      size: 84,
                      showSparkles: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '把两个人的餐桌放上桌面',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '1 对 1 专属饭搭子，互看每日三餐并温柔提醒打卡',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // 卡片 1：我的 6 位专属邀请码
        AiryCard(
          radius: BodyTraceTokens.cardRadius,
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Text(
                invite == null ? '生成我的 6 位专属口令' : '我的 6 位专属口令（24 小时有效）',
                style: TextStyle(fontSize: 12, color: tokens.inkMuted),
              ),
              const SizedBox(height: 10),
              if (invite != null) ...[
                Text(
                  _formatCodeWithGap(invite.code),
                  key: const ValueKey('buddy-active-invite-code'),
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 4,
                    color: tokens.inkPrimary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _CharcoalPillButton(
                      label: '复制口令发给 TA',
                      busy: false,
                      onTap: () => widget.onCopyInvite(invite),
                    ),
                    _SoftPillButton(
                      label: '换一个',
                      onTap: widget.busy ? null : widget.onGenerateInvite,
                    ),
                  ],
                ),
              ] else ...[
                Text(
                  '把口令发给好友，对方输入后即可双人绑定',
                  style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
                ),
                const SizedBox(height: 14),
                _CharcoalPillButton(
                  key: const ValueKey('buddy-generate-invite-btn'),
                  label: '生成 6 位口令',
                  busy: widget.busy,
                  onTap: widget.onGenerateInvite,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 卡片 2：输入好友口令绑定
        AiryCard(
          radius: BodyTraceTokens.cardRadius,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '已有好友口令？直接输入绑定',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: tokens.pill,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        key: const ValueKey('buddy-bind-code-input'),
                        controller: _codeController,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        onSubmitted: (_) => _submit(),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 3,
                          color: tokens.inkPrimary,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                        decoration: InputDecoration(
                          counterText: '',
                          border: InputBorder.none,
                          hintText: '6 位数字口令',
                          hintStyle: TextStyle(
                            fontSize: 14,
                            letterSpacing: 0,
                            fontWeight: FontWeight.w400,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _CharcoalPillButton(
                    key: const ValueKey('buddy-confirm-bind-btn'),
                    label: '确认绑定',
                    busy: widget.busy,
                    onTap: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 隐私边界 tips 卡
        AiryCard(
          radius: BodyTraceTokens.tipsRadius,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'tips · 隐私边界',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.sage,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '仅共享今日饮食记录与餐次打卡状态，绝不共享你的体重、体脂率、血压、手机号或本机 AI 密钥；绑定后可随时单独关闭餐照或热量共享，也可一键解绑。',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.6,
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

class _CharcoalPillButton extends StatelessWidget {
  const _CharcoalPillButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: tokens.charcoal,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: busy
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.inkOnDark,
                  ),
                )
              : Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkOnDark,
                  ),
                ),
        ),
      ),
    );
  }
}

class _SoftPillButton extends StatelessWidget {
  const _SoftPillButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: tokens.pill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
