import 'package:flutter/material.dart';

import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../app/theme/color_tokens.dart';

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
    final content = [
      Icon(icon, color: color, size: 20),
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
        color: color.withValues(alpha: context.isDark ? 0.20 : 0.12),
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
