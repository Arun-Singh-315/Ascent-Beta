import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';

/// Serene **Evening Shutdown Ritual** card shown calmly after 7 pm ONLY on
/// today when open items remain — zero guilt, zero confetti, 1-tap wrap.
class EveningShutdownStrip extends StatelessWidget {
  const EveningShutdownStrip({
    super.key,
    required this.completedToday,
    required this.openCount,
    required this.onMoveToTomorrow,
    required this.onDismiss,
  });

  final int completedToday;
  final int openCount;
  final VoidCallback onMoveToTomorrow;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const ValueKey('evening_shutdown_strip'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark
            ? CalmBluePalette.darkSummaryTop.withValues(alpha: 0.85)
            : t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark
              ? CalmBluePalette.glassHeaderRimLight.withValues(alpha: 0.5)
              : t.action.withValues(alpha: 0.24),
        ),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: CalmBluePalette.cardShadow.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(AppIcons.nightlight, size: 17, color: t.action),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'EVENING SHUTDOWN',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.action,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  AscentHaptics.selectionClick();
                  onDismiss();
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(AppIcons.close, size: 16, color: t.labelTertiary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            completedToday > 0
                ? '$completedToday win${completedToday == 1 ? '' : 's'} logged today · $openCount still open.'
                : '$openCount item${openCount == 1 ? '' : 's'} still open for tonight.',
            style: AscentTextStyles.label.copyWith(
              color: t.label,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Rest easy — move remaining items to tomorrow in one tap.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('evening_shutdown_move_btn'),
            onPressed: () {
              AscentHaptics.lightImpact();
              onMoveToTomorrow();
            },
            icon: const Icon(AppIcons.arrowForward, size: 16),
            label: Text(
              'Move $openCount open to tomorrow',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: FilledButton.styleFrom(
              backgroundColor: t.action,
              foregroundColor: t.onAction,
              minimumSize: const Size(44, 42),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
