import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/profile_models.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/journal_form_widgets.dart';

/// 打开身体基础资料编辑底部弹层（性别、身高、目标体重；允许留空，当前体重由身体变化自动同步）。
Future<bool?> showBodyProfileEditorSheet(
  BuildContext context, {
  required UserProfile current,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BodyProfileEditorSheet(current: current),
  );
}

class _BodyProfileEditorSheet extends ConsumerStatefulWidget {
  const _BodyProfileEditorSheet({required this.current});

  final UserProfile current;

  @override
  ConsumerState<_BodyProfileEditorSheet> createState() =>
      _BodyProfileEditorSheetState();
}

class _BodyProfileEditorSheetState
    extends ConsumerState<_BodyProfileEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late String? _gender;
  double? _height;
  double? _targetWeight;
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _gender = widget.current.gender;
    _height = widget.current.heightCm;
    _targetWeight = widget.current.targetWeightKg;
  }

  /// 校验可留空的数值输入区间（空字符串视为合法留空 `null`）。
  String? _validateNumber(String? raw, int min, int max) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite || value < min || value > max) {
      return '请输入 $min–$max 的数值';
    }
    return null;
  }

  /// 提交个人资料变更至 `PUT /api/v1/profile`（由仓库层保证不回传冲突的 `weightKg`）。
  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();
    final next = widget.current.copyWith(
      gender: _gender,
      heightCm: _height,
      targetWeightKg: _targetWeight,
    );
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await ref.read(bodyTraceControllerProvider.notifier).saveProfile(next);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = formatUserError(error, fallback: '资料保存失败，请重试。');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final initialHeightText = widget.current.heightCm == null
        ? ''
        : NutritionMath.formatNumber(widget.current.heightCm!);
    final initialTargetText = widget.current.targetWeightKg == null
        ? ''
        : widget.current.targetWeightKg!.toStringAsFixed(1);

    return PopScope(
      canPop: !_saving,
      child: BodyTraceSheetFrame(
        child: Form(
          key: _formKey,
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
                          '编辑身体资料',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '字段均可留空；当前体重自动同步自「身体变化」',
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  BodyTraceSheetCloseButton(
                    onTap: _saving ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 7),
                child: Text(
                  '性别',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (code, label) in const [
                    ('female', '女'),
                    ('male', '男'),
                    ('other', '其他'),
                    (null, '留空'),
                  ])
                    BodyTraceSoftChip(
                      label: label,
                      selected: _gender == code,
                      onTap: _saving
                          ? null
                          : () => setState(() => _gender = code),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '身高',
                      initialValue: initialHeightText,
                      hintText: '例如 176',
                      suffixText: 'cm',
                      enabled: !_saving,
                      tabularNumbers: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (raw) => _validateNumber(raw, 50, 280),
                      onSaved: (raw) =>
                          _height = double.tryParse(raw?.trim() ?? ''),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '目标体重',
                      initialValue: initialTargetText,
                      hintText: '例如 75.0',
                      suffixText: 'kg',
                      enabled: !_saving,
                      tabularNumbers: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (raw) => _validateNumber(raw, 20, 500),
                      onSaved: (raw) =>
                          _targetWeight = double.tryParse(raw?.trim() ?? ''),
                    ),
                  ),
                ],
              ),

              if (_saveError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _saveError!,
                  style: TextStyle(fontSize: 12, color: tokens.coral),
                ),
              ],
              const SizedBox(height: 18),

              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.inkOnDark,
                        ),
                      )
                    : const Text('保存资料'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
