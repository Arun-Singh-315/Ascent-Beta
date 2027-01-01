import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../core/providers/appearance_provider.dart';
import 'panel_origin.dart';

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
  bool fullScreen = false,
  bool closeButton = false,

  /// Inner padding around [child] when [framed] is true. New sheets should
  /// pass `EdgeInsets.fromLTRB(20, 16, 20, 20)` so content never clips
  /// against the rounded 24 px card corners.
  EdgeInsetsGeometry? contentPadding,

  /// The tapped card ([panelOriginOf]); the panel grows out of it.
  Rect? origin,
}) {
  if (fullScreen) {
    // Forms where you type details get the whole screen.
    return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
      MaterialPageRoute<T>(
        fullscreenDialog: true,
        builder: (ctx) => AscentFormPage(
          closeButton: closeButton,
          child: Builder(builder: builder),
        ),
      ),
    );
  }
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: isDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: .4),
    transitionDuration: Duration(milliseconds: reduce ? 0 : 260),
    pageBuilder: (ctx, _, _) => AscentCenteredPanel(
      framed: framed,
      contentPadding: contentPadding,
      child: Builder(builder: builder),
    ),
    transitionBuilder: (ctx, animation, _, child) => panelEntrance(
      context: ctx,
      curved: CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      origin: origin,
      child: child,
    ),
  );
}

/// The centred card a [showAscentSheet] panel lives in: up to 560 wide,
/// as tall as the space above the keyboard allows, rounded 24.
class AscentCenteredPanel extends StatelessWidget {
  const AscentCenteredPanel({
    super.key,
    required this.child,
    this.framed = true,
    this.contentPadding,
  });
  final Widget child;

  /// Draw the opaque surface; off when the content brings its own.
  final bool framed;

  /// Optional inner padding inside the framed surface (defaults to vertical
  /// `8 px` to preserve spacing for legacy callers that supply their own
  /// horizontal padding).
  final EdgeInsetsGeometry? contentPadding;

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
                          padding:
                              contentPadding ??
                              const EdgeInsets.only(top: 8, bottom: 8),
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

/// A full-screen page for entering details (new promise, new trip, a bill):
/// the page colour behind, the form's own Cancel / title row on top, room
/// to type, and the keyboard never covering the field.
class AscentFormPage extends StatelessWidget {
  const AscentFormPage({
    super.key,
    required this.child,
    this.closeButton = false,
  });
  final Widget child;

  /// Adds a Close button for content without its own Cancel row.
  final bool closeButton;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (closeButton)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: TextButton(
                        key: const ValueKey('form_page_close'),
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: Text(
                          'Close',
                          style: TextStyle(
                            color: t.action,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 8),
                Expanded(child: child),
              ],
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
  Widget build(BuildContext context) {
    final g = context.glass;
    final intensity = GlassIntensityScope.of(context);
    final useGlass =
        g.isDark && intensity.sigma > 0 && !MediaQuery.highContrastOf(context);
    final radius = BorderRadius.circular(24);
    if (!useGlass) {
      return Material(
        color: g.elevated,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: intensity.sigma,
          sigmaY: intensity.sigma,
        ),
        child: Material(
          color: g.elevated.withValues(
            alpha: (intensity.darkAlpha + 0.14).clamp(0.68, 0.96),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: Colors.white.withValues(alpha: intensity.rimAlpha),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}
