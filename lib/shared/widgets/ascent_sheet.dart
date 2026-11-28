import 'package:flutter/material.dart';
import '../../app/theme/glass_theme.dart';

/// Shows a create/edit/pick panel as a card in the middle of the screen
/// (never a half-height sheet from the bottom). It fades and scales in,
/// stays above the keyboard so typing is easy, and scrolls inside when its
/// content is tall. Tap outside or Cancel to close.
///
/// The name is kept from when these were bottom sheets, so every caller
/// moved over at once.
Future<T?> showAscentSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = true,
  bool framed = true,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: isDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: .4),
    transitionDuration: Duration(milliseconds: reduce ? 0 : 260),
    pageBuilder: (ctx, _, _) =>
        AscentCenteredPanel(framed: framed, child: Builder(builder: builder)),
    transitionBuilder: (ctx, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: .96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// The centred card a [showAscentSheet] panel lives in: up to 560 wide,
/// as tall as the space above the keyboard allows, rounded 24.
class AscentCenteredPanel extends StatelessWidget {
  const AscentCenteredPanel({
    super.key,
    required this.child,
    this.framed = true,
  });
  final Widget child;

  /// Draw the opaque surface; off when the content brings its own.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + keyboard),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Material(
              type: MaterialType.transparency,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: framed
                    ? AscentSheetSurface(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 8),
                          child: Scrollbar(child: child),
                        ),
                      )
                    : child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AscentSheetSurface extends StatelessWidget {
  const AscentSheetSurface({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: context.glass.elevated,
    borderRadius: BorderRadius.circular(24),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}
