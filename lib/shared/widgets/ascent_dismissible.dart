import 'package:flutter/material.dart';

import '../../core/services/haptics.dart';

/// How far a row is swiped, for the [SwipeHint] behind it.
@immutable
class SwipeProgress {
  const SwipeProgress({
    this.direction = DismissDirection.none,
    this.progress = 0,
    this.reached = false,
  });

  final DismissDirection direction;

  /// 0 at rest, growing as the row slides.
  final double progress;

  /// Past the point where letting go acts.
  final bool reached;
}

/// Exposes the live [SwipeProgress] to the hint behind a row.
class SwipeProgressScope
    extends InheritedNotifier<ValueNotifier<SwipeProgress>> {
  const SwipeProgressScope({
    super.key,
    required ValueNotifier<SwipeProgress> super.notifier,
    required super.child,
  });

  static SwipeProgress? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SwipeProgressScope>()
      ?.notifier
      ?.value;
}

/// Every swipeable row's [Dismissible]: the same API, plus touch feedback.
/// One tick as the swipe crosses the point where letting go acts (and a
/// softer one if it is pulled back), and the [SwipeHint] icon grows toward
/// that point, then pops.
class AscentDismissible extends StatefulWidget {
  const AscentDismissible({
    required super.key,
    required this.child,
    this.background,
    this.secondaryBackground,
    this.confirmDismiss,
    this.onDismissed,
    this.direction = DismissDirection.horizontal,
    this.dismissThresholds = const {},
  });

  final Widget child;
  final Widget? background, secondaryBackground;
  final ConfirmDismissCallback? confirmDismiss;
  final DismissDirectionCallback? onDismissed;
  final DismissDirection direction;
  final Map<DismissDirection, double> dismissThresholds;

  @override
  State<AscentDismissible> createState() => _AscentDismissibleState();
}

class _AscentDismissibleState extends State<AscentDismissible> {
  final _progress = ValueNotifier(const SwipeProgress());

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _onUpdate(DismissUpdateDetails d) {
    if (d.reached && !d.previousReached) {
      AscentHaptics.mediumImpact();
    } else if (!d.reached && d.previousReached) {
      AscentHaptics.selectionClick();
    }
    _progress.value = SwipeProgress(
      direction: d.direction,
      progress: d.progress,
      reached: d.reached,
    );
  }

  @override
  Widget build(BuildContext context) => SwipeProgressScope(
    notifier: _progress,
    child: Dismissible(
      key: ValueKey(widget.key),
      direction: widget.direction,
      dismissThresholds: widget.dismissThresholds,
      confirmDismiss: widget.confirmDismiss,
      onDismissed: widget.onDismissed,
      onUpdate: _onUpdate,
      background: widget.background,
      secondaryBackground: widget.secondaryBackground,
      child: widget.child,
    ),
  );
}
