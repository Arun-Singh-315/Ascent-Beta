import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_button.dart';

/// "How a promise works" in three numbered steps, so the first visit is
/// never a guess. [onDismiss] adds a "Got it" that hides it.
class PromiseGuide extends StatelessWidget {
  const PromiseGuide({super.key, this.onDismiss});
  final VoidCallback? onDismiss;

  static const _steps = [
    (
      AppIcons.edit,
      'Pick one small thing',
      'Something you can do every day, like a 20-minute walk.',
    ),
    (
      AppIcons.touchApp,
      'Answer each evening',
      'Tap Kept it or Not today. It takes a second, and you can undo it.',
    ),
    (
      AppIcons.calendarMonth,
      'Watch the days fill in',
      'Kept days turn green. A missed day uses a grace day, so one slip '
          'never breaks your streak.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Above a running promise: one quiet line, not a lesson.
    if (onDismiss != null) {
      return Container(
        key: const ValueKey('promise_guide'),
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        decoration: BoxDecoration(
          color: t.actionTint,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(AppIcons.touchApp, size: 18, color: t.action),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Answer once each evening. One slip uses a grace day, '
                'never your streak.',
                style: AscentTextStyles.meta.copyWith(
                  color: t.label,
                  fontSize: 14,
                ),
              ),
            ),
            AscentButton.ghost(
              key: const ValueKey('promise_guide_dismiss'),
              label: 'Got it',
              compact: true,
              onPressed: onDismiss,
            ),
          ],
        ),
      );
    }
    return Container(
      key: const ValueKey('promise_guide'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'HOW A PROMISE WORKS',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 10),
          for (final (i, s) in _steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: t.actionTint,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: AscentTextStyles.label.copyWith(color: t.action),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.$2,
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.$3,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (onDismiss != null)
            Align(
              alignment: Alignment.centerRight,
              child: AscentButton.ghost(
                key: const ValueKey('promise_guide_dismiss'),
                label: 'Got it',
                compact: true,
                onPressed: onDismiss,
              ),
            ),
        ],
      ),
    );
  }
}
