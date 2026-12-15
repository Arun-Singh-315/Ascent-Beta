import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// How Home's header answers the scroll. All of it is transform and
/// opacity on layers that are already painted, so it costs no layout.
///
/// Over the first [distance] pixels the greeting fades and lags a little,
/// and the top card settles back. The compact bar comes in once the top
/// card has mostly gone, so it never covers the card's buttons.
/// Pulling down past the top stretches the card; the list's own spring
/// brings it back. With reduce motion only the fade stays.
abstract final class HomeScrollMotion {
  static const distance = 120.0;

  /// The scroll offset the header cares about; past it nothing moves.
  static double clamp(double offset) => offset.clamp(-distance, distance);

  /// The compact bar fades in over 48 px, ending 72 px before a header of
  /// [headerHeight] has left the screen.
  static double barOpacity(double offset, {required double headerHeight}) =>
      ((offset - (headerHeight - 120)) / 48).clamp(0.0, 1.0);

  static double greetingOpacity(double offset) =>
      (1 - offset / distance).clamp(0.0, 1.0);

  /// The greeting lags by up to the 16 px between it and the top card, so
  /// it never slips behind the card.
  static double greetingLag(double offset) =>
      offset <= 0 ? 0 : 16 * (offset / distance).clamp(0.0, 1.0);

  /// 1 at rest, 0.96 once settled, up to 1.03 while pulled down.
  static double cardScale(double offset) => offset >= 0
      ? 1 - .04 * (offset / distance).clamp(0.0, 1.0)
      : 1 + .03 * (-offset / distance).clamp(0.0, 1.0);

  /// The card lags too, but never into the row under it: the gap there is
  /// 12 and the smaller card frees a few pixels more.
  static double cardLag(double offset) =>
      offset <= 0 ? 0 : 12 * (offset / distance).clamp(0.0, 1.0);
}

/// Fades the greeting out as Home scrolls (see [HomeScrollMotion]).
class HomeGreetingMotion extends StatelessWidget {
  const HomeGreetingMotion({
    super.key,
    required this.offset,
    required this.child,
  });
  final ValueListenable<double> offset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ValueListenableBuilder<double>(
      valueListenable: offset,
      child: RepaintBoundary(child: child),
      builder: (context, y, child) => Transform.translate(
        offset: Offset(0, still ? 0 : HomeScrollMotion.greetingLag(y)),
        child: Opacity(
          opacity: HomeScrollMotion.greetingOpacity(y),
          child: child,
        ),
      ),
    );
  }
}

/// Settles the top card back as Home scrolls and stretches it on a pull
/// (see [HomeScrollMotion]).
class HomeTopCardMotion extends StatelessWidget {
  const HomeTopCardMotion({
    super.key,
    required this.offset,
    required this.child,
  });
  final ValueListenable<double> offset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final body = RepaintBoundary(child: child);
    if (MediaQuery.disableAnimationsOf(context)) return body;
    return ValueListenableBuilder<double>(
      valueListenable: offset,
      child: body,
      builder: (context, y, child) => Transform.translate(
        offset: Offset(0, HomeScrollMotion.cardLag(y)),
        child: Transform.scale(
          scale: HomeScrollMotion.cardScale(y),
          alignment: Alignment.topCenter,
          child: child,
        ),
      ),
    );
  }
}
