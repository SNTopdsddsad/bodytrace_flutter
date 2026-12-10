import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/deepseek_config.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';
import '../theme/app_theme.dart';
import '../theme/bodytrace_tokens.dart';

/// Sanitizes any thrown [error] into a clean, user-friendly Chinese message
/// without leaking internal exception class names or raw stack traces.
String formatUserError(
  Object error, {
  String fallback = '操作失败，请稍后重试。',
}) {
  final String? candidate = switch (error) {
    ApiException e => e.message,
    FormatException e => e.message,
    AiError e => e.message,
    _ => null,
  };
  final trimmed = candidate?.trim();
  if (trimmed != null && trimmed.isNotEmpty) return trimmed;
  return fallback;
}

/// 遵循 `docs/design.md` 第五条铁律的统一悬浮胶囊提示。
/// 当宿主 `Scaffold` 已通过 `bottomNavigationBar` 挂载 `FloatingDock` 时，
/// Flutter 会自动将浮动 `SnackBar` 置于底栏上方，仅保留轻量间距避免重复叠加高度遮挡页面按钮。
void showBodyTraceToast(
  BuildContext context,
  String message, {
  bool isError = false,
  bool aboveDock = true,
  Duration duration = const Duration(seconds: 3),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final tokens = context.tokens;
  final bottomInset = MediaQuery.paddingOf(context).bottom;
  final hasScaffoldBottomBar =
      Scaffold.maybeOf(context)?.widget.bottomNavigationBar != null;
  final marginBottom = aboveDock
      ? (hasScaffoldBottomBar
            ? 8.0
            : (bottomInset > 0 ? bottomInset + 6.0 : 16.0) + 58.0 + 12.0)
      : (bottomInset > 0 ? bottomInset + 12.0 : 18.0);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(20, 0, 20, marginBottom),
        backgroundColor: isError ? tokens.coral : tokens.charcoal,
        shape: const StadiumBorder(),
        duration: duration,
        content: Text(
          message,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: tokens.inkOnDark,
          ),
        ),
      ),
    );
}

/// Borderless v2 confirmation bottom sheet replacing native Material dialogs.
Future<bool> showBodyTraceConfirmSheet(
  BuildContext context, {
  required String title,
  required String description,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool destructive = true,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final tokens = sheetCtx.tokens;
      final confirmBg = destructive ? tokens.coralSoft : tokens.charcoal;
      final confirmFg = destructive ? tokens.coral : tokens.inkOnDark;
      return BodyTraceSheetFrame(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(sheetCtx).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: cancelLabel,
                    child: Material(
                      color: tokens.pill,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(sheetCtx).pop(false),
                        child: SizedBox(
                          height: 44,
                          child: Center(
                            child: Text(
                              cancelLabel,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: confirmLabel,
                    child: Material(
                      color: confirmBg,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          Navigator.of(sheetCtx).pop(true);
                        },
                        child: SizedBox(
                          height: 44,
                          child: Center(
                            child: Text(
                              confirmLabel,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: confirmFg,
                              ),
                            ),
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
  return confirmed == true;
}

/// Borderless soft-pill text field with an external top micro-label so floating
/// Material labels never clip or collide with surrounding content.
class BodyTraceLabeledField extends StatelessWidget {
  const BodyTraceLabeledField({
    super.key,
    required this.label,
    this.controller,
    this.initialValue,
    this.fieldKey,
    this.hintText,
    this.suffixText,
    this.suffixIcon,
    this.errorText,
    this.enabled = true,
    this.obscureText = false,
    this.enableSuggestions = true,
    this.autocorrect = true,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.fontSize = 14.5,
    this.fontWeight = FontWeight.w500,
    this.tabularNumbers = false,
    this.compact = false,
    this.maxLength,
    this.validator,
    this.onSaved,
  });

  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final Key? fieldKey;
  final String? hintText;
  final String? suffixText;
  final Widget? suffixIcon;
  final String? errorText;
  final bool enabled;
  final bool obscureText;
  final bool enableSuggestions;
  final bool autocorrect;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double fontSize;
  final FontWeight fontWeight;
  final bool tabularNumbers;
  final bool compact;
  final int? maxLength;
  final FormFieldValidator<String>? validator;
  final FormFieldSetter<String>? onSaved;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: enabled ? tokens.inkPrimary : tokens.inkMuted,
      fontFeatures: tabularNumbers ? AppTheme.tabularNums : null,
    );
    final decoration = InputDecoration(
      hintText: hintText,
      suffixText: suffixText,
      suffixStyle: TextStyle(
        fontSize: compact ? 11.5 : 12.5,
        color: tokens.inkMuted,
        fontWeight: FontWeight.w400,
      ),
      suffixIcon: suffixIcon,
      errorText: errorText,
      filled: true,
      fillColor: tokens.pill,
      counterText: maxLength == null ? null : '',
      isDense: compact,
      contentPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 15,
        vertical: compact ? 11 : 13,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: tokens.charcoal.withValues(alpha: 0.22),
          width: 1.2,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: tokens.coral.withValues(alpha: 0.65),
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: tokens.coral, width: 1.2),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tokens.inkMuted,
            ),
          ),
        ),
        if (controller != null && validator == null && onSaved == null)
          TextField(
            key: fieldKey,
            controller: controller,
            enabled: enabled,
            maxLength: maxLength,
            obscureText: obscureText,
            enableSuggestions: enableSuggestions,
            autocorrect: autocorrect,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            style: style,
            decoration: decoration,
          )
        else
          TextFormField(
            key: fieldKey,
            controller: controller,
            initialValue: controller == null ? initialValue : null,
            enabled: enabled,
            maxLength: maxLength,
            obscureText: obscureText,
            enableSuggestions: enableSuggestions,
            autocorrect: autocorrect,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            onChanged: onChanged,
            validator: validator,
            onSaved: onSaved,
            style: style,
            decoration: decoration,
          ),
      ],
    );
  }
}

/// Unified bottom-sheet frame with a soft drag handle, safe bottom inset, and
/// smooth keyboard avoidance. When [footer] is provided, [child] scrolls inside
/// a [Flexible] viewport while [footer] remains pinned above the keyboard.
class BodyTraceSheetFrame extends StatelessWidget {
  const BodyTraceSheetFrame({
    super.key,
    required this.child,
    this.footer,
    this.backgroundColor,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 22),
  });

  final Widget child;
  final Widget? footer;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final handle = Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: tokens.pillMuted,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor ?? tokens.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: footer == null
              ? SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: padding,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [handle, child],
                  ),
                )
              : Padding(
                  padding: padding,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      handle,
                      Flexible(
                        child: SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: child,
                        ),
                      ),
                      footer!,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Editorial borderless text tabs with a subtle bottom indicator bar.
/// Replaces nested charcoal pills for secondary filtering.
class BodyTraceUnderlineTabs<T> extends StatelessWidget {
  const BodyTraceUnderlineTabs({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.trailing,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: 18),
                  _UnderlineTabItem(
                    label: items[i].$2,
                    active: items[i].$1 == selected,
                    onTap: () {
                      if (items[i].$1 != selected) {
                        HapticFeedback.selectionClick();
                        onChanged(items[i].$1);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          DefaultTextStyle.merge(
            style: TextStyle(fontSize: 12, color: tokens.inkMuted),
            child: trailing!,
          ),
        ],
      ],
    );
  }
}

class _UnderlineTabItem extends StatelessWidget {
  const _UnderlineTabItem({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? tokens.inkPrimary : tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 5),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  height: 2,
                  width: active ? 18 : 0,
                  decoration: BoxDecoration(
                    color: tokens.charcoal,
                    borderRadius: BorderRadius.circular(999),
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

/// Borderless soft capsule button/chip adhering strictly to v2 design rules.
class BodyTraceSoftChip extends StatelessWidget {
  const BodyTraceSoftChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.backgroundColor,
    this.foregroundColor,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
    this.fontSize = 12.5,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final IconData? icon;
  final EdgeInsetsGeometry padding;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bg = selected
        ? tokens.charcoal
        : (backgroundColor ?? tokens.pill);
    final fg = selected
        ? tokens.inkOnDark
        : (foregroundColor ?? tokens.inkPrimary);
    return Material(
      color: onTap == null ? tokens.pillMuted : bg,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: fontSize + 1.5,
                  color: onTap == null ? tokens.inkMuted : fg,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: onTap == null ? tokens.inkMuted : fg,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Accessible circular sheet close button with a 40x40pt hit target around a
/// refined 30x30pt visual pill circle.
class BodyTraceSheetCloseButton extends StatelessWidget {
  const BodyTraceSheetCloseButton({
    super.key,
    required this.onTap,
    this.backgroundColor,
  });

  final VoidCallback? onTap;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: '关闭',
      child: Tooltip(
        message: '关闭',
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: backgroundColor ?? tokens.pill,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: onTap == null ? tokens.inkMuted : tokens.inkSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Borderless 4-column open-air nutrition summary strip (`热量 / 蛋白 / 碳水 / 脂肪`).
class BodyTraceNutritionStrip extends StatelessWidget {
  const BodyTraceNutritionStrip({
    super.key,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.caloriesLabel = '热量 kcal',
    this.backgroundColor,
  });

  final String calories;
  final String protein;
  final String carbs;
  final String fat;
  final String caloriesLabel;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final cells = [
      (caloriesLabel, calories, true),
      ('蛋白 g', protein, false),
      ('碳水 g', carbs, false),
      ('脂肪 g', fat, false),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
      decoration: BoxDecoration(
        color: backgroundColor ?? tokens.canvas,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          for (final (label, value, highlight) in cells)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: highlight ? 16 : 15,
                      fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
                      color: tokens.inkPrimary,
                      fontFeatures: AppTheme.tabularNums,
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

/// Opens a pastel-themed date picker strictly clamped to non-future business
/// dates (`Asia/Shanghai` UTC+8) up to [today], supporting 3 years of history
/// (or earlier if [initialDate] predates that window).
Future<String?> pickPastBizDate(
  BuildContext context, {
  required String initialDate,
  required String today,
  String helpText = '选择日期（不可选未来）',
}) async {
  final todayUtc = BizDate.parse(today);
  final selectedUtc = BizDate.parse(initialDate);
  final lastLocal = DateTime(todayUtc.year, todayUtc.month, todayUtc.day);
  final initialLocal = DateTime(
    selectedUtc.year,
    selectedUtc.month,
    selectedUtc.day,
  );
  final threeYearsAgo = DateTime(todayUtc.year - 3, 1, 1);
  final firstLocal = initialLocal.isBefore(threeYearsAgo)
      ? initialLocal
      : threeYearsAgo;
  final clampedInitial = initialLocal.isAfter(lastLocal)
      ? lastLocal
      : initialLocal;

  final tokens = context.tokens;
  final picked = await showDatePicker(
    context: context,
    initialDate: clampedInitial,
    currentDate: lastLocal,
    firstDate: firstLocal,
    lastDate: lastLocal,
    helpText: helpText,
    cancelText: '取消',
    confirmText: '确定',
    builder: (ctx, child) {
      final base = Theme.of(ctx);
      return Theme(
        data: base.copyWith(
          colorScheme: base.colorScheme.copyWith(
            primary: tokens.charcoal,
            onPrimary: tokens.inkOnDark,
            surface: tokens.card,
            onSurface: tokens.inkPrimary,
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: tokens.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          datePickerTheme: DatePickerThemeData(
            backgroundColor: tokens.card,
            surfaceTintColor: Colors.transparent,
            headerBackgroundColor: tokens.canvas,
            headerForegroundColor: tokens.inkPrimary,
            dividerColor: tokens.hairline,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
        ),
        child: child!,
      );
    },
  );
  if (picked == null) return null;
  final ymd = BizDate.formatYmd(picked.year, picked.month, picked.day);
  if (BizDate.isFuture(ymd, referenceToday: today)) return null;
  return ymd;
}
