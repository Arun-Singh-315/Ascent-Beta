import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/services/haptics.dart';

/// One place a held item can be thrown: "Done", "Tomorrow", "Call".
@immutable
class ThrowTarget {
  const ThrowTarget({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
    required this.onThrow,
  });

  final String id, label;
  final IconData icon;
  final Color color;
  final VoidCallback onThrow;
}

/// Which of [targets] an item let go at [from] lands on, or null.
///
/// Let go on one (within [reach]) and it lands there. Otherwise a quick
/// flick lands on the one it is heading for, however far away it is.
int? throwHit({
  required Offset from,
  required Offset velocity,
  required List<Offset> targets,
  double reach = 40,
}) {
  int? best;
  var near = reach;
  for (final (i, p) in targets.indexed) {
    final d = (p - from).distance;
    if (d <= near) {
      near = d;
      best = i;
    }
  }
  final speed = velocity.distance;
  if (best != null || speed < 600) return best;
  var aim = .87; // Within about 30° of the flick.
  for (final (i, p) in targets.indexed) {
    final way = p - from;
    final cos =
        (way.dx * velocity.dx + way.dy * velocity.dy) / (way.distance * speed);
    if (cos >= aim) {
      aim = cos;
      best = i;
    }
  }
  return best;
}

/// Where the targets float: a shallow arc above the finger, or below it
/// when there is no room above.
List<Offset> throwSpots({
  required Size size,
  required EdgeInsets padding,
  required Offset from,
  required int count,
}) {
  const reach = 150.0, edge = 48.0, bend = 22.0;
  final above = from.dy - reach - edge > padding.top;
  final slot = throwSlot(size, count);
  final left = (size.width - slot * count) / 2;
  final middle = (count - 1) / 2;
  final top = padding.top + edge;
  final bottom = math.max(top, size.height - padding.bottom - edge * 1.5);
  return [
    for (var i = 0; i < count; i++)
      () {
        final t = middle == 0 ? 0.0 : (i - middle) / middle;
        final drop = t * t * bend;
        final y = above ? from.dy - reach + drop : from.dy + reach - drop;
        return Offset(left + slot * (i + .5), y.clamp(top, bottom));
      }(),
  ];
}

/// The width each floating target gets.
double throwSlot(Size size, int count) =>
    math.min(84, (size.width - AppSpace.s16 * 2) / math.max(1, count));

/// Hold an item and it lifts off the page as a small floating card while its
/// actions float up around it. Drag it onto one, or flick it that way, and
/// it flies there. Let go without moving and [onHold] runs (select, menu).
/// Let go anywhere else and it springs back, nothing changed.
///
/// Nothing runs until the hold; while held, only the floating card repaints.
/// Screen readers get every target as an action of the item.
class AscentThrowable extends StatefulWidget {
  const AscentThrowable({
    super.key,
    required this.title,
    required this.targets,
    required this.child,
    this.onHold,
    this.holdHint,
    this.enabled = true,
  });

  final String title;
  final List<ThrowTarget> targets;
  final Widget child;
  final VoidCallback? onHold;

  /// What letting go does, after "or let go": "to select".
  final String? holdHint;
  final bool enabled;

  @override
  State<AscentThrowable> createState() => _AscentThrowableState();
}

class _AscentThrowableState extends State<AscentThrowable> {
  OverlayEntry? _entry;
  GlobalKey<_ThrowLayerState>? _layer;
  bool _lifted = false;

  Offset _local(Offset global) {
    final box = Overlay.of(
      context,
      rootOverlay: true,
    ).context.findRenderObject();
    return box is RenderBox ? box.globalToLocal(global) : global;
  }

  void _start(LongPressStartDetails d) {
    _remove();
    if (widget.targets.isEmpty) {
      widget.onHold?.call();
      return;
    }
    AscentHaptics.mediumImpact();
    final key = _layer = GlobalKey<_ThrowLayerState>();
    final entry = OverlayEntry(
      builder: (_) => _ThrowLayer(
        key: key,
        title: widget.title,
        origin: _origin,
        targets: _held,
        hint: widget.onHold == null || widget.holdHint == null
            ? 'Throw it to one'
            : 'Throw it to one, or let go ${widget.holdHint}',
        onLanded: _landed,
        onClosed: () {
          if (_layer == key) _remove();
        },
      ),
    );
    _origin = _local(d.globalPosition);
    _held = widget.targets;
    _entry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
    setState(() => _lifted = true);
  }

  Offset _origin = Offset.zero;
  List<ThrowTarget> _held = const [];

  void _end(LongPressEndDetails d) {
    if (_entry == null) return;
    final layer = _layer?.currentState;
    if (layer == null) {
      // Let go before the first frame: a plain hold.
      _remove();
      _landed(null, held: true);
      return;
    }
    layer.release(d.velocity.pixelsPerSecond);
  }

  void _landed(ThrowTarget? target, {bool held = false}) {
    if (!mounted) return;
    setState(() => _lifted = false);
    if (held) {
      widget.onHold?.call();
    } else {
      target?.onThrow();
    }
  }

  void _cancel() {
    if (!_lifted) return;
    _remove();
    if (mounted) setState(() => _lifted = false);
  }

  void _remove() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _layer = null;
  }

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.enabled;
    return Semantics(
      onLongPress: on ? widget.onHold : null,
      customSemanticsActions: on && widget.targets.isNotEmpty
          ? {
              for (final t in widget.targets)
                CustomSemanticsAction(label: t.label): t.onThrow,
            }
          : null,
      child: Listener(
        onPointerCancel: (_) => _cancel(),
        child: GestureDetector(
          excludeFromSemantics: true,
          onLongPressStart: on ? _start : null,
          onLongPressMoveUpdate: on
              ? (d) => _layer?.currentState?.moveTo(_local(d.globalPosition))
              : null,
          onLongPressEnd: on ? _end : null,
          child: AnimatedOpacity(
            opacity: _lifted ? .35 : 1,
            duration: const Duration(milliseconds: 160),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// The page while an item is held: a veil, the floating targets, the card.
class _ThrowLayer extends StatefulWidget {
  const _ThrowLayer({
    super.key,
    required this.title,
    required this.origin,
    required this.targets,
    required this.hint,
    required this.onLanded,
    required this.onClosed,
  });

  final String title, hint;
  final Offset origin;
  final List<ThrowTarget> targets;
  final void Function(ThrowTarget? target, {bool held}) onLanded;
  final VoidCallback onClosed;

  @override
  State<_ThrowLayer> createState() => _ThrowLayerState();
}

class _ThrowLayerState extends State<_ThrowLayer>
    with TickerProviderStateMixin {
  /// The card sits above the finger, so the thumb never hides it.
  static const _lift = Offset(0, -36);

  late final AnimationController _show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 160),
  )..forward();
  late final CurvedAnimation _rise = CurvedAnimation(
    parent: _show,
    curve: Curves.easeOutCubic,
  );
  late final Ticker _ticker = createTicker(_follow);
  late final ValueNotifier<(Offset, double)> _pose = ValueNotifier((_home, 0));
  final _over = ValueNotifier<int?>(null);

  late final Offset _home = widget.origin + _lift;
  late Offset _want = _home;
  Duration _last = Duration.zero;
  bool _moved = false, _released = false, _gone = false;
  ThrowFlight? _flight;
  List<Offset> _spots = const [];

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _spots = throwSpots(
      size: MediaQuery.sizeOf(context),
      padding: MediaQuery.paddingOf(context),
      from: widget.origin,
      count: widget.targets.length,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _rise.dispose();
    _show.dispose();
    _pose.dispose();
    _over.dispose();
    super.dispose();
  }

  void moveTo(Offset finger) {
    if (_released) return;
    _want = finger + _lift;
    if ((finger - widget.origin).distance > 14) _moved = true;
    final over = _moved
        ? throwHit(from: _want, velocity: Offset.zero, targets: _spots)
        : null;
    if (over != _over.value) {
      _over.value = over;
      if (over != null) AscentHaptics.selectionClick();
    }
    if (_still) {
      _pose.value = (_want, 0);
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// The card trails the finger a touch and leans into the move. The ticker
  /// stops as soon as it has caught up.
  void _follow(Duration at) {
    final dt = ((at - _last).inMicroseconds / 1e6).clamp(0.0, .032);
    _last = at;
    final pos = Offset.lerp(_pose.value.$1, _want, 1 - math.exp(-26 * dt))!;
    if ((_want - pos).distance < .4) {
      _pose.value = (_want, 0);
      _ticker.stop();
    } else {
      _pose.value = (pos, ((_want.dx - pos.dx) * .008).clamp(-.2, .2));
    }
  }

  void release(Offset velocity) {
    if (_released) return;
    _released = true;
    _ticker.stop();
    if (!_moved) {
      _close(null, held: true);
      return;
    }
    final hit = throwHit(from: _want, velocity: velocity, targets: _spots);
    _over.value = hit;
    if (hit != null) AscentHaptics.lightImpact();
    if (_still) {
      _close(hit);
      return;
    }
    setState(
      () => _flight = ThrowFlight(
        title: widget.title,
        from: _pose.value.$1,
        velocity: velocity,
        to: hit == null ? _home : _spots[hit],
        lands: hit != null,
        onEnd: () => _close(hit),
      ),
    );
  }

  Future<void> _close(int? hit, {bool held = false}) async {
    if (!mounted) return;
    setState(() => _gone = true);
    widget.onLanded(hit == null ? null : widget.targets[hit], held: held);
    if (!mounted) return;
    await _show.reverse();
    if (mounted) widget.onClosed();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final size = MediaQuery.sizeOf(context);
    final above = _spots.first.dy < widget.origin.dy;
    final ys = _spots.map((p) => p.dy);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: FadeTransition(
            opacity: _rise,
            child: Stack(
              key: const ValueKey('throw_layer'),
              children: [
                Positioned.fill(
                  child: ColoredBox(color: t.canvas.withValues(alpha: .88)),
                ),
                Positioned(
                  left: AppSpace.s16,
                  right: AppSpace.s16,
                  top: above ? null : ys.reduce(math.max) + 64,
                  bottom: above ? size.height - ys.reduce(math.min) + 44 : null,
                  // Over a target, this names it: the card covers its label.
                  child: ValueListenableBuilder(
                    valueListenable: _over,
                    builder: (_, over, _) => Text(
                      over == null ? widget.hint : widget.targets[over].label,
                      key: const ValueKey('throw_hint'),
                      textAlign: TextAlign.center,
                      style: over == null
                          ? AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            )
                          : AscentTextStyles.label.copyWith(color: t.label),
                    ),
                  ),
                ),
                for (final (i, target) in widget.targets.indexed)
                  _spot(i, target, throwSlot(size, widget.targets.length)),
                if (_flight case final f?)
                  if (_gone) const SizedBox.shrink() else f
                else if (!_gone)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: ValueListenableBuilder(
                        valueListenable: _pose,
                        child: ValueListenableBuilder(
                          valueListenable: _over,
                          child: _ThrowCard(title: widget.title),
                          builder: (_, over, card) => AnimatedScale(
                            scale: over == null ? 1 : .7,
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            child: card,
                          ),
                        ),
                        builder: (_, pose, card) =>
                            _Placed(at: pose.$1, tilt: pose.$2, child: card!),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _spot(int i, ThrowTarget target, double slot) {
    final spot = _spots[i];
    return Positioned(
      left: spot.dx - slot / 2,
      top: spot.dy - _ThrowSpot.size / 2,
      width: slot,
      child: AnimatedBuilder(
        animation: _rise,
        // Each one floats out from the finger to its place.
        builder: (context, child) => Transform.translate(
          offset: _still || _released
              ? Offset.zero
              : (widget.origin - spot) * (1 - _rise.value) * .5,
          child: child,
        ),
        child: ValueListenableBuilder(
          valueListenable: _over,
          builder: (_, over, _) => _ThrowSpot(target: target, over: over == i),
        ),
      ),
    );
  }
}

class _ThrowSpot extends StatelessWidget {
  const _ThrowSpot({required this.target, required this.over});
  final ThrowTarget target;
  final bool over;
  static const size = 52.0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      key: ValueKey('throw_${target.id}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedScale(
          scale: over ? 1.18 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: over ? target.color : t.raised,
              border: Border.all(color: over ? target.color : t.separator),
            ),
            child: Icon(
              target.icon,
              size: 22,
              color: over ? t.raised : target.color,
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s8),
        // Five share a narrow screen, so labels grow only a little.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              target.label,
              maxLines: 1,
              style: AscentTextStyles.meta.copyWith(color: t.label),
            ),
          ),
        ),
      ],
    );
  }
}

/// The item while it floats: its words on a small raised card.
class _ThrowCard extends StatelessWidget {
  const _ThrowCard({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      key: const ValueKey('throw_card'),
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s16,
        vertical: AppSpace.s12,
      ),
      decoration: BoxDecoration(
        color: t.raised,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
        boxShadow: [
          BoxShadow(
            color: context.glass.shadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AscentTextStyles.label.copyWith(color: t.label),
      ),
    );
  }
}

/// [child] centred on a point, leaning by [tilt].
class _Placed extends StatelessWidget {
  const _Placed({
    required this.at,
    required this.child,
    this.tilt = 0,
    this.scale = 1,
  });
  final Offset at;
  final double tilt, scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Transform.translate(
      offset: at,
      child: FractionalTranslation(
        translation: const Offset(-.5, -.5),
        child: Transform.rotate(
          angle: tilt,
          child: Transform.scale(scale: scale, child: child),
        ),
      ),
    ),
  );
}

/// A card in the air. Thrown ([lands]), it curves the way it was flicked and
/// shrinks into [to]; missed, it springs back to [to].
class ThrowFlight extends StatefulWidget {
  const ThrowFlight({
    super.key,
    required this.title,
    required this.from,
    required this.velocity,
    required this.to,
    required this.onEnd,
    this.lands = true,
  });

  final String title;
  final Offset from, velocity, to;
  final bool lands;
  final VoidCallback onEnd;

  /// Flies a card over the page from a drag that has its own lifted card
  /// (Mind's board), then runs [then]. With reduced motion it just runs it.
  static void launch(
    BuildContext context, {
    required String title,
    required Offset from,
    required Offset velocity,
    required Offset to,
    required VoidCallback then,
  }) {
    AscentHaptics.lightImpact();
    if (MediaQuery.disableAnimationsOf(context)) return then();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: ExcludeSemantics(
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                ThrowFlight(
                  title: title,
                  from: from,
                  velocity: velocity,
                  to: to,
                  onEnd: () {
                    entry.remove();
                    entry.dispose();
                    then();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  @override
  State<ThrowFlight> createState() => _ThrowFlightState();
}

class _ThrowFlightState extends State<ThrowFlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
  );

  /// Pulls the path toward the flick first, so a throw curves in.
  late final Offset _bend = () {
    final way = (widget.to - widget.from).distance;
    final push = widget.velocity * .08;
    final most = way * .5;
    return widget.from +
        (push.distance > most && push.distance > 0
            ? push * (most / push.distance)
            : push);
  }();

  @override
  void initState() {
    super.initState();
    _fly();
  }

  Future<void> _fly() async {
    if (widget.lands) {
      final speed = math.max(widget.velocity.distance, 600);
      final ms = (widget.to - widget.from).distance / speed * 1000;
      await _c.animateTo(
        1,
        duration: Duration(milliseconds: ms.clamp(160, 280).round()),
        curve: Curves.easeOutCubic,
      );
    } else {
      await _c.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 300, damping: 30),
          0,
          1,
          0,
          tolerance: const Tolerance(distance: .01, velocity: .1),
        ),
      );
    }
    if (mounted) widget.onEnd();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        child: _ThrowCard(title: widget.title),
        builder: (_, card) {
          final v = _c.value;
          if (!widget.lands) {
            return _Placed(
              at: Offset.lerp(widget.from, widget.to, v)!,
              child: card!,
            );
          }
          final a = Offset.lerp(widget.from, _bend, v)!;
          final b = Offset.lerp(_bend, widget.to, v)!;
          return _Placed(
            at: Offset.lerp(a, b, v)!,
            tilt: (widget.velocity.dx * .0001).clamp(-.2, .2) * (1 - v),
            scale: 1 - .8 * v,
            child: card!,
          );
        },
      ),
    ),
  );
}
