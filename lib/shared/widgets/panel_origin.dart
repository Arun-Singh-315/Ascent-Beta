import 'package:flutter/widgets.dart';

/// Where on screen a tapped card is, so the panel it opens can grow out of
/// that spot (docs/DESIGN_SYSTEM.md §3.5: card → detail feels connected). Null when the
/// card isn't laid out.
Rect? panelOriginOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The panel's way in: from [origin] when known (scale 0.8 → 1, anchored
/// at the card's centre), else from the screen centre (0.96 → 1). Always
/// with a fade; the caller sets the duration (zero under reduce-motion).
Widget panelEntrance({
  required BuildContext context,
  required Animation<double> curved,
  required Rect? origin,
  required Widget child,
}) {
  final size = MediaQuery.sizeOf(context);
  final anchor = origin == null || size.isEmpty
      ? Alignment.center
      : Alignment(
          (origin.center.dx / size.width * 2 - 1).clamp(-1.0, 1.0),
          (origin.center.dy / size.height * 2 - 1).clamp(-1.0, 1.0),
        );
  return FadeTransition(
    opacity: curved,
    child: ScaleTransition(
      alignment: anchor,
      scale: Tween(begin: origin == null ? .96 : .8, end: 1.0).animate(curved),
      child: child,
    ),
  );
}
