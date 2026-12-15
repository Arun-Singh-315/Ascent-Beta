import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';

/// The canonical single-enclosure text input widget across Ascent.
///
/// Follows the Global Input Rule:
/// - ONE input = ONE container.
/// - Single [TextField] (or [TextFormField]) with [InputDecoration].
/// - No fill by default: it takes the colour of the screen or card it sits
///   on, so it reads as part of that surface.
/// - 1px warm hairline border (`#E9E1D5`).
/// - 14px corner radius ([Rd.field]).
/// - [prefixIcon] and [suffixIcon] rendered inside the decoration, NOT outside.
/// - NEVER wrap this in another bordered or filled container.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.hintText,
    this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.obscureText = false,
    this.enabled = true,
    this.autofocus = false,
    this.maxLines = 1,
    this.minLines,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.inputFormatters,
    this.fillColor,
    this.contentPadding,
    this.style,
    this.hintStyle,
    this.radius,
  });

  /// Corner radius; defaults to the field radius. Home's capture bar uses a
  /// fully round one.
  final double? radius;

  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final String? hintText;
  final String? labelText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final bool obscureText;
  final bool enabled;
  final bool autofocus;
  final int? maxLines;
  final int? minLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FormFieldValidator<String>? validator;
  final List<TextInputFormatter>? inputFormatters;
  final Color? fillColor;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? style;
  final TextStyle? hintStyle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final colorScheme = Theme.of(context).colorScheme;

    final resolvedFill = fillColor ?? Colors.transparent;
    final resolvedBorderColor = c.border;
    final resolvedFocusColor = colorScheme.primary;
    final resolvedErrorColor = colorScheme.error;

    final defaultBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius ?? Rd.field),
      borderSide: BorderSide(color: resolvedBorderColor, width: 1.0),
    );

    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius ?? Rd.field),
      borderSide: BorderSide(color: resolvedFocusColor, width: 1.5),
    );

    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius ?? Rd.field),
      borderSide: BorderSide(color: resolvedErrorColor, width: 1.0),
    );

    final effectiveTextStyle =
        style ??
        TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
          letterSpacing: -0.1,
        );

    final effectiveHintStyle =
        hintStyle ??
        TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: c.textTertiary,
          letterSpacing: -0.1,
        );

    final decoration = InputDecoration(
      isDense: true,
      filled: true,
      fillColor: resolvedFill,
      hintText: hintText,
      hintStyle: effectiveHintStyle,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      contentPadding:
          contentPadding ??
          EdgeInsets.symmetric(
            horizontal: prefixIcon != null ? 12 : 16,
            vertical: 14,
          ),
      border: defaultBorder,
      enabledBorder: defaultBorder,
      focusedBorder: focusedBorder,
      errorBorder: errorBorder,
      focusedErrorBorder: errorBorder.copyWith(
        borderSide: BorderSide(color: resolvedErrorColor, width: 1.5),
      ),
      disabledBorder: defaultBorder.copyWith(
        borderSide: BorderSide(
          color: resolvedBorderColor.withValues(alpha: 0.5),
          width: 1.0,
        ),
      ),
    );

    final Widget field;
    if (validator != null) {
      field = TextFormField(
        controller: controller,
        initialValue: initialValue,
        focusNode: focusNode,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        textCapitalization: textCapitalization,
        obscureText: obscureText,
        enabled: enabled,
        autofocus: autofocus,
        maxLines: maxLines,
        minLines: minLines,
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
        validator: validator,
        inputFormatters: inputFormatters,
        style: effectiveTextStyle,
        decoration: decoration,
      );
    } else {
      field = TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        textCapitalization: textCapitalization,
        obscureText: obscureText,
        enabled: enabled,
        autofocus: autofocus,
        maxLines: maxLines,
        minLines: minLines,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        inputFormatters: inputFormatters,
        style: effectiveTextStyle,
        decoration: decoration,
      );
    }
    // A label sits above the field in small text, never on its border.
    if (labelText == null) return field;
    return FieldLabel(label: labelText!, child: field);
  }
}

/// A quiet label above a field (docs/DESIGN_SYSTEM.md §6.2): small, readable, and
/// never drawn on the field's border.
class FieldLabel extends StatelessWidget {
  const FieldLabel({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: context.c.textSecondary,
          ),
        ),
      ),
      child,
    ],
  );
}
