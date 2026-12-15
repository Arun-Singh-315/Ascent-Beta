import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';

/// A tap-to-try example under an empty card ("Call mom", "Walk 20 minutes").
typedef HomeStarter = ({String label, VoidCallback onTap});

/// How a Home card looks before there's anything in it (docs/DESIGN_SYSTEM.md §6.1):
/// centred, never a lonely line at the left. A quiet outline icon, what
/// will live here, up to three examples that create real items, and one
/// clear button. The why is kept short for screen readers only (the
/// user's call, Dec 2026: no sub text on Home).
class HomeEmpty extends StatelessWidget {
  const HomeEmpty({
    super.key,
    required this.glyph,
    required this.color,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.actionGlyph = AscentGlyph.plus,
    this.starters = const [],
    this.actions = const [],
    this.starterKeyPrefix = 'home_starter_',
    this.actionKey,
  });

  /// Keys for tests: each starter is `ValueKey('$starterKeyPrefix$label')`.
  final String starterKeyPrefix;
  final Key? actionKey;

  final AscentGlyph glyph;
  final Color color;
  final String title;

  /// Read out with the title; not shown.
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final AscentGlyph actionGlyph;
  final List<HomeStarter> starters;

  /// Buttons of the card's own (like +250 ml and +500 ml), centred.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: t.separator),
            ),
            child: AscentIcon(glyph, size: 22, color: t.label),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            semanticsLabel: message == null ? null : '$title. $message',
            textAlign: TextAlign.center,
            style: AscentTextStyles.label.copyWith(
              color: t.label,
              fontSize: 17,
            ),
          ),
          if (starters.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in starters.take(3))
                  AscentSmallButton(
                    key: ValueKey('$starterKeyPrefix${s.label}'),
                    label: s.label,
                    glyph: AscentGlyph.plus,
                    onPressed: s.onTap,
                  ),
              ],
            ),
          ],
          if (actionLabel != null) ...[
            SizedBox(height: starters.isEmpty ? 16 : 10),
            AscentSmallButton.filled(
              key: actionKey ?? ValueKey('home_empty_action_$title'),
              label: actionLabel!,
              glyph: actionGlyph,
              color: color,
              onPressed: onAction,
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}
