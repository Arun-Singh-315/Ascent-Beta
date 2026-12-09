import 'package:flutter/material.dart';

import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../app/theme/color_tokens.dart';
import 'ascent_dismissible.dart';

/// What a row says while it is swiped ("Complete", "To-do", "Archive"):
/// a soft tint of [color] with the icon and label on the side the swipe
/// starts from. Every swipeable row uses this one look (CLAUDE.md §2.2).
class SwipeHint extends StatelessWidget {
  const SwipeHint({
    super.key,
    required this.leading,
    required this.color,
    required this.icon,
    required this.label,
    this.radius = 14,
  });

  /// True for a swipe to the right (hint on the left).
  final bool leading;
  final Color color;
  final IconData icon;
  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    // Inside an AscentDismissible: the icon grows toward the point where
    // letting go acts, then pops, and the tint deepens once it is reached.
    final swipe = SwipeProgressScope.maybeOf(context);
    final mine =
        swipe != null &&
        swipe.direction ==
            (leading
                ? DismissDirection.startToEnd
                : DismissDirection.endToStart);
    final reached = mine && swipe.reached;
    final toward = mine ? (swipe.progress / 0.35).clamp(0.0, 1.0) : 1.0;
    final still = MediaQuery.disableAnimationsOf(context);
    final content = [
      AnimatedScale(
        scale: still ? 1 : (reached ? 1.18 : 0.8 + 0.2 * toward),
        duration: const Duration(milliseconds: 220),
        curve: reached ? Curves.easeOutBack : Curves.easeOut,
        child: Icon(icon, color: color, size: 20),
      ),
      const SizedBox(width: AppSpace.s6),
      Text(label, style: AscentTextStyles.labelMedium.copyWith(color: color)),
    ];
    final alignment = leading ? Alignment.centerLeft : Alignment.centerRight;
    return Container(
      alignment: alignment,
      padding: EdgeInsets.only(
        left: leading ? AppSpace.s16 : 0,
        right: leading ? 0 : AppSpace.s16,
      ),
      decoration: BoxDecoration(
        color: color.withValues(
          alpha: reached
              ? (context.isDark ? 0.30 : 0.20)
              : (context.isDark ? 0.20 : 0.12),
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: leading ? content : content.reversed.toList(),
        ),
      ),
    );
  }
}
