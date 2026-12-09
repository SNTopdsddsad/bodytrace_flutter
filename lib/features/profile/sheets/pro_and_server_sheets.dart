import 'package:flutter/material.dart';

import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../../../core/widgets/sticker_hero.dart';

/// 展示 BodyTrace Pro 手账计划筹备预览底部弹层（Phase 3C 预留扩展）。
Future<void> showProPreviewSheet(BuildContext context) {
  return showModalBottomSheet<void>(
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          gradient: tokens.proBookmarkGradient,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '✦ BODYTRACE PRO · 筹备中',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.proGoldInk,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '把每日轻盈感延伸到每一处',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Pro 路线图权益说明卡片。
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.canvas,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  _ProFeatureItem(
                    icon: Icons.favorite_outline_rounded,
                    iconBg: tokens.peachSoft,
                    iconColor: tokens.peach,
                    title: '健康数据自动同步',
                    subtitle: '体脂秤与血压计记录自动幂等写入，免手输',
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _ProFeatureItem(
                    icon: Icons.widgets_outlined,
                    iconBg: tokens.sageSoft,
                    iconColor: tokens.sage,
                    title: '桌面与锁屏手账小组件',
                    subtitle: '桌面直看剩余热量与补剂进度，轻点直达拍记',
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _ProFeatureItem(
                    icon: Icons.palette_outlined,
                    iconBg: tokens.lavenderSoft,
                    iconColor: tokens.lavender,
                    title: '90 天健康周报与手账皮肤',
                    subtitle: '奶油胶、牛皮纸质感皮肤与 Markdown / CSV 导出',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: tokens.sageSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const StickerHero(
                    assetPath: StickerAssets.profile,
                    size: 32,
                    showSparkles: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '核心饮食、补剂、力量训练与本机 DeepSeek AI 永久免费，绝不套收费墙。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    },
  );
}

class _ProFeatureItem extends StatelessWidget {
  const _ProFeatureItem({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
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
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 打开调试态自定义 BodyTrace 服务端 Base URL 编辑底部弹层。
Future<String?> showServerUrlEditorSheet(
  BuildContext context, {
  required String currentUrl,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ServerUrlEditorSheet(currentUrl: currentUrl),
  );
}

class _ServerUrlEditorSheet extends StatefulWidget {
  const _ServerUrlEditorSheet({required this.currentUrl});

  final String currentUrl;

  @override
  State<_ServerUrlEditorSheet> createState() => _ServerUrlEditorSheetState();
}

class _ServerUrlEditorSheetState extends State<_ServerUrlEditorSheet> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.currentUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 校验非空并返回去除首尾空白的 URL 字符串。
  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = '请输入完整的 HTTP 或 HTTPS 服务端地址。');
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return BodyTraceSheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'BodyTrace 服务端地址',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          BodyTraceLabeledField(
            label: 'Base URL',
            controller: _ctrl,
            hintText: 'https://your-domain.com',
            errorText: _errorText,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    backgroundColor: tokens.pill,
                    foregroundColor: tokens.inkPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 13.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    '取消',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _submit,
                  child: const Text('保存'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
