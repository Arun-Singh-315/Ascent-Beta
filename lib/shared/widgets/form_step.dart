import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';

/// A numbered step in a full-screen form ("1  What will you do every
/// day?"), with an optional quiet hint under it. One pattern for every
/// guided form (promise, trip, bill).
class FormStep extends StatelessWidget {
  const FormStep({
    super.key,
    required this.number,
    required this.title,
    this.hint,
    this.color,
  });

  final int number;
  final String title;
  final String? hint;

  /// The feature colour for the number; navy when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color ?? t.actionFill,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: AscentTextStyles.meta.copyWith(
                color: t.onAction,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    hint!,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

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
