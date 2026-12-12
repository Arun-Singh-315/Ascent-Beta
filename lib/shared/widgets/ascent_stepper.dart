import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../core/services/haptics.dart';
import '../icons/app_icons.dart';

/// The one − | + control: a small pill like iOS's stepper, 32 high with a
/// hairline between the halves. Each half still answers a 44 px tap.
/// A side with no callback is dimmed.
class AscentStepper extends StatelessWidget {
  const AscentStepper({
    super.key,
    required this.lessLabel,
    required this.moreLabel,
    this.onLess,
    this.onMore,
    this.lessKey,
    this.moreKey,
  });

  /// What each half does, for screen readers and the long-press tip.
  final String lessLabel, moreLabel;
  final VoidCallback? onLess, onMore;
  final Key? lessKey, moreKey;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget half(Key? key, IconData icon, String label, VoidCallback? onTap) =>
        Semantics(
          button: true,
          enabled: onTap != null,
          label: label,
          excludeSemantics: true,
          child: Tooltip(
            message: label,
            child: InkResponse(
              key: key,
              radius: 22,
              onTap: onTap == null
                  ? null
                  : () {
                      AscentHaptics.selectionClick();
                      onTap();
                    },
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  icon,
                  size: 16,
                  color: onTap == null
                      ? t.labelTertiary.withValues(alpha: .4)
                      : t.action,
                ),
              ),
            ),
          ),
        );
    return SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The pill you see: smaller than what you can tap.
          Container(
            width: 84,
            height: 32,
            decoration: BoxDecoration(
              color: t.recessed,
              borderRadius: BorderRadius.circular(999),
            ),
            alignment: Alignment.center,
            child: Container(width: 1, height: 16, color: t.separator),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              half(lessKey, AppIcons.remove, lessLabel, onLess),
              half(moreKey, AppIcons.add, moreLabel, onMore),
            ],
          ),
        ],
      ),
    );
  }
}
