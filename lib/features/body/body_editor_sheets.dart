import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../core/models/measurement_models.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/segmented_pill.dart';

typedef MeasurementSheetSubmit =
    Future<void> Function(MeasurementWritePayload payload, String? requestId);

/// Unified create / edit bottom sheet for Weight, Body Fat, and Blood Pressure.
/// Built on `BodyTraceSheetFrame`, `BodyTraceLabeledField`, `BodyTraceSheetCloseButton`,
/// and `SegmentedPillStyle.onCard` for crisp visual consistency across the app.
Future<MeasurementWritePayload?> showMeasurementEditorSheet({
  required BuildContext context,
  required MeasurementKind kind,
  required String today,
  MeasurementEntry? existing,
  MeasurementEntry? referenceLatest,
  String? initialDate,
  BpPeriod initialBpPeriod = BpPeriod.morning,
  Set<String> recordedDates = const <String>{},
  Future<Set<String>> Function()? loadRecordedDates,
  MeasurementSheetSubmit? onSubmit,
}) {
  return showModalBottomSheet<MeasurementWritePayload>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MeasurementEditorSheet(
      kind: kind,
      today: today,
      existing: existing,
      referenceLatest: referenceLatest,
      initialDate: initialDate,
      initialBpPeriod: initialBpPeriod,
      recordedDates: recordedDates,
      loadRecordedDates: loadRecordedDates,
      onSubmit: onSubmit,
    ),
  );
}

class _MeasurementEditorSheet extends StatefulWidget {
  const _MeasurementEditorSheet({
    required this.kind,
    required this.today,
    this.existing,
    this.referenceLatest,
    this.initialDate,
    this.initialBpPeriod = BpPeriod.morning,
    this.recordedDates = const <String>{},
    this.loadRecordedDates,
    this.onSubmit,
  });

  final MeasurementKind kind;
  final String today;
  final MeasurementEntry? existing;
  final MeasurementEntry? referenceLatest;
  final String? initialDate;
  final BpPeriod initialBpPeriod;
  final Set<String> recordedDates;
  final Future<Set<String>> Function()? loadRecordedDates;
  final MeasurementSheetSubmit? onSubmit;

  @override
  State<_MeasurementEditorSheet> createState() =>
      _MeasurementEditorSheetState();
}

class _MeasurementEditorSheetState extends State<_MeasurementEditorSheet> {
  late final TextEditingController _valCtrl;
  late final TextEditingController _sysCtrl;
  late final TextEditingController _diaCtrl;
  late final TextEditingController _timeCtrl;
  late final TextEditingController _noteCtrl;

  late String _selectedDate;
  late BpPeriod _bpPeriod;
  String? _inputError;
  bool _submitting = false;
  String? _submitRequestId;
  String? _submitFingerprint;
  static const _uuid = Uuid();

  bool get _isEdit => widget.existing != null;
  double get _maxVal => widget.kind == MeasurementKind.weight ? 500.0 : 100.0;
  static const double _stepSize = 0.1;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final initial = widget.initialDate;
    _selectedDate =
        existing?.date ??
        ((initial != null &&
                !BizDate.isFuture(initial, referenceToday: widget.today))
            ? initial
            : widget.today);
    _bpPeriod = existing?.period ?? widget.initialBpPeriod;

    _valCtrl = TextEditingController(
      text: existing != null && widget.kind != MeasurementKind.bloodPressure
          ? existing.displayPrimaryValue
          : '',
    );
    _sysCtrl = TextEditingController(text: existing?.systolic?.toString() ?? '');
    _diaCtrl = TextEditingController(
      text: existing?.diastolic?.toString() ?? '',
    );
    _timeCtrl = TextEditingController(text: existing?.time ?? '');
    _noteCtrl = TextEditingController(text: existing?.note ?? '');
  }

  @override
  void dispose() {
    _valCtrl.dispose();
    _sysCtrl.dispose();
    _diaCtrl.dispose();
    _timeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_inputError != null) {
      setState(() => _inputError = null);
    }
  }

  void _setTextAtEnd(TextEditingController ctrl, String text) {
    ctrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _stepNumeric(double delta) {
    HapticFeedback.selectionClick();
    final parsed = double.tryParse(_valCtrl.text.trim());
    final base = parsed ?? widget.referenceLatest?.numericValue;
    if (base == null) return;
    final next = (base + delta).clamp(0.05, _maxVal);
    final formatted = widget.kind == MeasurementKind.weight
        ? next.toStringAsFixed(2)
        : MeasurementEntry.formatBodyFatValue(next);
    _setTextAtEnd(_valCtrl, formatted);
    _clearError();
  }

  Future<void> _pickAnyPastDate() async {
    if (_submitting) return;
    final wash = switch (widget.kind) {
      MeasurementKind.weight => AmbientWash.sage,
      MeasurementKind.bodyFat => AmbientWash.peach,
      MeasurementKind.bloodPressure => AmbientWash.blue,
    };
    final picked = await pickPastBizDate(
      context,
      initialDate: _selectedDate,
      today: widget.today,
      helpText: '选择补记日期（不可选未来）',
      wash: wash,
      recordedDates: widget.recordedDates,
      loadRecordedDates: widget.loadRecordedDates,
      recordedLabel: '有${widget.kind.label}记录',
      confirmVerb: '确认',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDate = picked;
      _inputError = null;
    });
  }

  void _fillNowTime() {
    final nowSh = DateTime.now().toUtc().add(const Duration(hours: 8));
    final hh = nowSh.hour.toString().padLeft(2, '0');
    final mm = nowSh.minute.toString().padLeft(2, '0');
    setState(() {
      _setTextAtEnd(_timeCtrl, '$hh:$mm');
      _inputError = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (BizDate.isFuture(_selectedDate, referenceToday: widget.today)) {
      setState(() => _inputError = '不能记录未来日期的数据。');
      return;
    }
    if (!MeasurementWritePayload.isValidOptionalTime(_timeCtrl.text)) {
      setState(() => _inputError = '时间格式请按 HH:mm 填写（例如 08:15），或留空。');
      return;
    }
    if (_noteCtrl.text.trim().length > 500) {
      setState(() => _inputError = '备注最多 500 字。');
      return;
    }

    final MeasurementWritePayload payload;
    if (widget.kind == MeasurementKind.bloodPressure) {
      final sys = int.tryParse(_sysCtrl.text.trim());
      final dia = int.tryParse(_diaCtrl.text.trim());
      if (sys == null || dia == null || sys <= dia || sys > 400 || dia < 1) {
        setState(() => _inputError = '请输入 1–400 之间的整数，且高压应大于低压。');
        return;
      }
      payload = MeasurementWritePayload.bloodPressure(
        date: _selectedDate,
        systolic: sys,
        diastolic: dia,
        period: _bpPeriod,
        time: _timeCtrl.text,
        note: _noteCtrl.text,
      );
    } else {
      final val = double.tryParse(_valCtrl.text.trim());
      if (val == null ||
          !val.isFinite ||
          val <= 0 ||
          val > _maxVal ||
          val != double.parse(val.toStringAsFixed(2))) {
        setState(
          () => _inputError = '请输入大于 0 且不超过 ${_maxVal.round()} 的数值，最多两位小数。',
        );
        return;
      }
      payload = widget.kind == MeasurementKind.weight
          ? MeasurementWritePayload.weight(
              date: _selectedDate,
              kg: val,
              time: _timeCtrl.text,
              note: _noteCtrl.text,
            )
          : MeasurementWritePayload.bodyFat(
              date: _selectedDate,
              percent: val,
              time: _timeCtrl.text,
              note: _noteCtrl.text,
            );
    }

    final submitter = widget.onSubmit;
    if (submitter == null) {
      Navigator.of(context).pop(payload);
      return;
    }

    String? requestId;
    if (!_isEdit) {
      final fp = payload.idempotencyFingerprint;
      if (_submitRequestId == null || _submitFingerprint != fp) {
        _submitRequestId = _uuid.v4();
        _submitFingerprint = fp;
      }
      requestId = _submitRequestId;
    }

    setState(() {
      _submitting = true;
      _inputError = null;
    });
    try {
      await submitter(payload, requestId);
      if (!mounted) return;
      Navigator.of(context).pop(payload);
    } catch (error) {
      if (error is ApiException) {
        final status = error.statusCode;
        if (status != null && status != 408 && status < 500) {
          _submitRequestId = null;
          _submitFingerprint = null;
        }
      }
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _inputError = formatUserError(error, fallback: '保存失败，请稍后重试。');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final kind = widget.kind;
    final referenceLatest = widget.referenceLatest;
    final recentDates = [
      (widget.today, '今天'),
      (BizDate.shift(widget.today, -1), '昨天'),
      (BizDate.shift(widget.today, -2), '前天'),
    ];
    final isCustomDate = !recentDates.any((d) => d.$1 == _selectedDate);

    final noteHint = switch (kind) {
      MeasurementKind.weight => '例如：晨起空腹、运动后',
      MeasurementKind.bodyFat => '例如：体脂秤早测',
      MeasurementKind.bloodPressure => '例如：静坐 5 分钟 · 左臂',
    };

    final valueHint = switch (kind) {
      MeasurementKind.weight =>
        referenceLatest?.numericValue != null
            ? '上次 ${referenceLatest!.displayPrimaryValue}'
            : '例如 68.40',
      MeasurementKind.bodyFat =>
        referenceLatest?.numericValue != null
            ? '上次 ${referenceLatest!.displayPrimaryValue}'
            : '例如 21.4',
      MeasurementKind.bloodPressure => '',
    };

    return PopScope(
      canPop: !_submitting,
      child: BodyTraceSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isEdit ? '编辑${kind.label}记录' : '记录${kind.label}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${BizDate.displayHeader(_selectedDate)} · 仅支持今日及往日补记',
                        style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: _submitting ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 7),
              child: Text(
                '记录日期',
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
                for (final (ymd, label) in recentDates)
                  BodyTraceSoftChip(
                    label: label,
                    selected: _selectedDate == ymd,
                    onTap: _submitting
                        ? null
                        : () => setState(() {
                            _selectedDate = ymd;
                            _inputError = null;
                          }),
                  ),
                BodyTraceSoftChip(
                  label: isCustomDate
                      ? BizDate.displayMonthDay(_selectedDate)
                      : '选日期',
                  icon: Icons.calendar_today_rounded,
                  selected: isCustomDate,
                  onTap: _submitting ? null : _pickAnyPastDate,
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (kind == MeasurementKind.bloodPressure) ...[
              Center(
                child: SegmentedPill<BpPeriod>(
                  style: SegmentedPillStyle.onCard,
                  selected: _bpPeriod,
                  onChanged: (p) {
                    if (_submitting) return;
                    setState(() {
                      _bpPeriod = p;
                      _inputError = null;
                    });
                  },
                  items: const [
                    (BpPeriod.morning, '晨间'),
                    (BpPeriod.evening, '夜间'),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '收缩压（高压）',
                      controller: _sysCtrl,
                      enabled: !_submitting,
                      hintText: '例如 120',
                      suffixText: 'mmHg',
                      tabularNumbers: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => _clearError(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '舒张压（低压）',
                      controller: _diaCtrl,
                      enabled: !_submitting,
                      hintText: '例如 80',
                      suffixText: 'mmHg',
                      tabularNumbers: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => _clearError(),
                    ),
                  ),
                ],
              ),
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (referenceLatest?.numericValue != null || _isEdit) ...[
                    _StepperSquareButton(
                      icon: Icons.remove_rounded,
                      tooltip: '减少 $_stepSize',
                      onTap: _submitting
                          ? null
                          : () => _stepNumeric(-_stepSize),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: BodyTraceLabeledField(
                      label: '${kind.label}（${kind.unit}）',
                      controller: _valCtrl,
                      enabled: !_submitting,
                      hintText: valueHint,
                      suffixText: kind.unit,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      tabularNumbers: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => _clearError(),
                    ),
                  ),
                  if (referenceLatest?.numericValue != null || _isEdit) ...[
                    const SizedBox(width: 8),
                    _StepperSquareButton(
                      icon: Icons.add_rounded,
                      tooltip: '增加 $_stepSize',
                      onTap: _submitting ? null : () => _stepNumeric(_stepSize),
                    ),
                  ],
                ],
              ),
              if (!_isEdit && referenceLatest?.numericValue != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: BodyTraceSoftChip(
                    label:
                        '填入上次 ${referenceLatest!.displayPrimaryValue} ${kind.unit}',
                    fontSize: 11.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    onTap: _submitting
                        ? null
                        : () {
                            _setTextAtEnd(
                              _valCtrl,
                              referenceLatest.displayPrimaryValue,
                            );
                            _clearError();
                          },
                  ),
                ),
              ],
            ],

            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: 116,
                  child: BodyTraceLabeledField(
                    label: '时间（选填）',
                    controller: _timeCtrl,
                    enabled: !_submitting,
                    hintText: '08:00',
                    compact: true,
                    tabularNumbers: true,
                    keyboardType: TextInputType.datetime,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => _clearError(),
                    suffixIcon: IconButton(
                      onPressed: _submitting ? null : _fillNowTime,
                      tooltip: '填入当前时间',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.schedule_rounded,
                        size: 16,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: BodyTraceLabeledField(
                    label: '备注（选填）',
                    controller: _noteCtrl,
                    enabled: !_submitting,
                    hintText: noteHint,
                    compact: true,
                    maxLength: 500,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => _clearError(),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),

            if (_inputError != null) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  _inputError!,
                  style: TextStyle(fontSize: 12, color: tokens.coral),
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: Text(
                _submitting ? '保存中…' : (_isEdit ? '保存修改' : '保存记录'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Result wrapper distinguishing "cancelled" (`null`) from "cleared to null" (`TargetWeightChoice(null)`).
class TargetWeightChoice {
  const TargetWeightChoice(this.targetWeightKg);
  final double? targetWeightKg;
}

/// Lightweight sheet to adjust or clear `targetWeightKg` directly from BodyScreen.
Future<TargetWeightChoice?> showTargetWeightSheet({
  required BuildContext context,
  required double? currentTargetKg,
  double? latestWeightKg,
}) {
  return showModalBottomSheet<TargetWeightChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _TargetWeightSheet(
      currentTargetKg: currentTargetKg,
      latestWeightKg: latestWeightKg,
    ),
  );
}

class _TargetWeightSheet extends StatefulWidget {
  const _TargetWeightSheet({
    required this.currentTargetKg,
    this.latestWeightKg,
  });

  final double? currentTargetKg;
  final double? latestWeightKg;

  @override
  State<_TargetWeightSheet> createState() => _TargetWeightSheetState();
}

class _TargetWeightSheetState extends State<_TargetWeightSheet> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.currentTargetKg == null
          ? ''
          : widget.currentTargetKg!.toStringAsFixed(1),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _step(double delta) {
    HapticFeedback.selectionClick();
    final cur =
        double.tryParse(_ctrl.text.trim()) ??
        widget.currentTargetKg ??
        widget.latestWeightKg ??
        65.0;
    final next = (cur + delta).clamp(20.0, 500.0);
    final formatted = next.toStringAsFixed(1);
    setState(() {
      _ctrl.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
      _errorText = null;
    });
  }

  void _save() {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) {
      Navigator.of(context).pop(const TargetWeightChoice(null));
      return;
    }
    final parsed = double.tryParse(raw);
    if (parsed == null || !parsed.isFinite || parsed < 20 || parsed > 500) {
      setState(() => _errorText = '请输入 20–500 kg 之间的目标体重。');
      return;
    }
    Navigator.of(
      context,
    ).pop(TargetWeightChoice(double.parse(parsed.toStringAsFixed(1))));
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '目标体重',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '同步至个人档案与趋势图目标参考线',
                      style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                    ),
                  ],
                ),
              ),
              BodyTraceSheetCloseButton(
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _StepperSquareButton(
                icon: Icons.remove_rounded,
                tooltip: '减少 0.5 kg',
                onTap: () => _step(-0.5),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BodyTraceLabeledField(
                  label: '目标体重（留空可清除）',
                  controller: _ctrl,
                  hintText: '例如 65.0',
                  suffixText: 'kg',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  tabularNumbers: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) {
                    if (_errorText != null) {
                      setState(() => _errorText = null);
                    }
                  },
                  onSubmitted: (_) => _save(),
                ),
              ),
              const SizedBox(width: 8),
              _StepperSquareButton(
                icon: Icons.add_rounded,
                tooltip: '增加 0.5 kg',
                onTap: () => _step(0.5),
              ),
            ],
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                _errorText!,
                style: TextStyle(fontSize: 12, color: tokens.coral),
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(onPressed: _save, child: const Text('保存目标')),
        ],
      ),
    );
  }
}

class _StepperSquareButton extends StatelessWidget {
  const _StepperSquareButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: onTap == null ? tokens.pillMuted : tokens.pill,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 52,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null ? tokens.inkMuted : tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
