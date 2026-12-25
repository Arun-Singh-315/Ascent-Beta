import 'package:flutter/material.dart';

/// Builds a truly borderless, transparent [InputDecoration] that overrides
/// Ascent's global `ThemeData.inputDecorationTheme` completely (`filled: false`,
/// `enabledBorder: none`, `focusedBorder: none`, `errorBorder: none`).
///
/// Use whenever a [TextField] sits inside a custom bordered `Container` so
/// Flutter never paints a second inner rectangle border on focus.
InputDecoration borderlessInputDecoration({
  String? hintText,
  TextStyle? hintStyle,
  EdgeInsetsGeometry contentPadding = EdgeInsets.zero,
  bool isDense = true,
  Widget? prefixIcon,
  Widget? suffixIcon,
}) => InputDecoration(
  hintText: hintText,
  hintStyle: hintStyle,
  isDense: isDense,
  contentPadding: contentPadding,
  filled: false,
  fillColor: Colors.transparent,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  errorBorder: InputBorder.none,
  focusedErrorBorder: InputBorder.none,
  prefixIcon: prefixIcon,
  suffixIcon: suffixIcon,
);
