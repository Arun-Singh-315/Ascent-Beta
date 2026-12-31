import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';

/// The plain-language summary above a form's main button: what saving
/// will do, in one or two sentences.
class FormSummary extends StatelessWidget {
  const FormSummary({super.key, required this.text, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = color ?? t.action;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.withValues(alpha: .2)),
      ),
      child: Text(
        text,
        style: AscentTextStyles.meta.copyWith(color: t.label, fontSize: 14),
      ),
    );
  }
}
