import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';

/// Shows where a tap brought you: scrolls [child] into view and lights it
/// for about a second, then lets go. Used by every screen that a tap
/// elsewhere opens at one item, so "here it is" always looks the same.
///
/// With reduce-motion the light simply comes and goes, with no scroll
/// animation.
class AscentSpotlight extends StatefulWidget {
  const AscentSpotlight({
    super.key,
    required this.on,
    required this.child,
    this.onDone,
    this.radius = 14,
    this.borderRadius,
  });

  final bool on;
  final Widget child;

  /// After the light goes out, so the screen can forget the item and not
  /// light it again when its row is rebuilt.
  final VoidCallback? onDone;
  final double radius;

  /// Optional exact corner shape (e.g. asymmetric chat-bubble corners) so the
  /// highlight hugs the card contour seamlessly with zero corner mismatch.
  final BorderRadiusGeometry? borderRadius;

  /// Walks a lazily built list from the top until [found] (the row has been
  /// built), so a far item can be lit. The row then centres itself.
  static Future<void> reveal(
    ScrollController list,
    bool Function() found,
  ) async {
    for (var i = 0; i < 200; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (found() || !list.hasClients) return;
      final p = list.position;
      if (p.pixels >= p.maxScrollExtent) return;
      list.jumpTo(
        (p.pixels + p.viewportDimension * .8).clamp(0, p.maxScrollExtent),
      );
    }
  }

  @override
  State<AscentSpotlight> createState() => _AscentSpotlightState();
}

class _AscentSpotlightState extends State<AscentSpotlight>
    with SingleTickerProviderStateMixin {
  late final _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
    // The light is the message, so it keeps its time with reduce-motion.
    animationBehavior: AnimationBehavior.preserve,
  );

  /// Up fast, held for a second, then out.
  late final _glow = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 12,
    ),
    TweenSequenceItem(tween: ConstantTween(1), weight: 66),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: 22,
    ),
  ]).animate(_light);

  @override
  void initState() {
    super.initState();
    if (widget.on) _start();
  }

  @override
  void didUpdateWidget(AscentSpotlight old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on) _start();
  }

  void _start() => WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (!mounted) return;
    if (Scrollable.maybeOf(context) != null) {
      await Scrollable.ensureVisible(
        context,
        alignment: .35,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) return;
    await _light.forward(from: 0).orCancel.catchError((_) {});
    if (mounted) widget.onDone?.call();
  });

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final resolvedRadius =
        (widget.borderRadius ?? BorderRadius.circular(widget.radius)).resolve(
          Directionality.of(context),
        );
    return AnimatedBuilder(
      animation: _glow,
      builder: (_, child) => DecoratedBox(
        key: _glow.value > 0 ? const ValueKey('spotlight_lit') : null,
        // The selection tint behind the row, so its words stay crisp.
        decoration: BoxDecoration(
          color: t.actionTint.withValues(alpha: _glow.value),
          borderRadius: resolvedRadius,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: resolvedRadius,
            border: Border.all(
              color: t.action.withValues(alpha: .65 * _glow.value),
              width: 1.5,
            ),
          ),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}
