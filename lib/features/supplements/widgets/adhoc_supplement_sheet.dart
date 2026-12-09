import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 临时补剂服用弹窗内置快捷填充预设。
const adhocSupplementPresets = [
  (name: '维 C 泡腾片', qty: '1', unit: '片'),
  (name: '电解质冲剂', qty: '1', unit: '袋'),
  (name: '益生菌', qty: '1', unit: '粒'),
];

/// 临时补剂服用表单校验通过后的提交结果记录。
typedef AdhocSupplementPayload = ({String name, double quantity, String unit});

/// 弹出「记录临时服用」底部面板，用户确认后返回 [AdhocSupplementPayload]，取消则返回 `null`。
Future<AdhocSupplementPayload?> showAdhocSupplementSheet(
  BuildContext context, {
  required String date,
  required bool isToday,
}) {
  return showModalBottomSheet<AdhocSupplementPayload>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AdhocSupplementSheet(date: date, isToday: isToday),
  );
}

class _AdhocSupplementSheet extends StatefulWidget {
  const _AdhocSupplementSheet({
    required this.date,
    required this.isToday,
  });

  final String date;
  final bool isToday;

  @override
  State<_AdhocSupplementSheet> createState() => _AdhocSupplementSheetState();
}

class _AdhocSupplementSheetState extends State<_AdhocSupplementSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController(text: '1');
  final TextEditingController _unitCtrl = TextEditingController(text: '片');
  String? _errorText;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    super.dispose();
  }

  /// 校验名称与数量合法性，通过后回传规范化的临时服用载荷。
  void _handleSubmit() {
    final name = _nameCtrl.text.trim();
    final qty = double.tryParse(_qtyCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _errorText = '请填写补剂名称。');
      return;
    }
    if (qty == null || !qty.isFinite || qty <= 0) {
      setState(() => _errorText = '请填写大于 0 的数量。');
      return;
    }
    final rawUnit = _unitCtrl.text.trim();
    final unit = rawUnit.isEmpty ? '粒' : rawUnit;
    Navigator.of(context).pop((name: name, quantity: qty, unit: unit));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dayText =
        widget.isToday ? '今天' : BizDate.displayMonthDay(widget.date);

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
                      '记录临时服用',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$dayText · 不改动常规计划清单',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Text(
              '快捷填充',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tokens.inkMuted,
              ),
            ),
          ),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final preset in adhocSupplementPresets)
                BodyTraceSoftChip(
                  label: preset.name,
                  selected: _nameCtrl.text.trim() == preset.name,
                  onTap: () => setState(() {
                    _nameCtrl.text = preset.name;
                    _qtyCtrl.text = preset.qty;
                    _unitCtrl.text = preset.unit;
                    _errorText = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          BodyTraceLabeledField(
            label: '补剂名称',
            controller: _nameCtrl,
            hintText: '例如：维 C 泡腾片、电解质',
            maxLength: 80,
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: BodyTraceLabeledField(
                  label: '数量',
                  controller: _qtyCtrl,
                  tabularNumbers: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) {
                    if (_errorText != null) {
                      setState(() => _errorText = null);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BodyTraceLabeledField(
                  label: '单位',
                  controller: _unitCtrl,
                  maxLength: 16,
                ),
              ),
            ],
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorText!,
              style: TextStyle(fontSize: 12, color: tokens.coral),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _handleSubmit,
            child: const Text('记录本次服用'),
          ),
        ],
      ),
    );
  }
}
