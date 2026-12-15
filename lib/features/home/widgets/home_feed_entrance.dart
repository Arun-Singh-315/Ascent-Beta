import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;

/// Home sections fade and rise 12 px over 280 ms the first time each one
/// comes on screen (docs/DESIGN_SYSTEM.md §3.5): the first six sections,
/// once per app session. The ones already on screen when Home opens follow
/// each other 30 ms apart. Reduce motion shows everything at once.
class HomeFeedEntrance extends StatefulWidget {
  const HomeFeedEntrance({super.key, required this.index, required this.child});

  /// Position in the feed; 6 and later appear without animation.
  final int index;
  final Widget child;

  static final _played = <int>{};
  static bool _opened = false;

  /// For tests: let the next Home build play the entrance again.
  @visibleForTesting
  static void reset() {
    _played.clear();
    _opened = false;
  }

  @override
  State<HomeFeedEntrance> createState() => _HomeFeedEntranceState();
}

class _HomeFeedEntranceState extends State<HomeFeedEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );
  Timer? _delay;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce ||
        widget.index >= 6 ||
        (!_started && HomeFeedEntrance._played.contains(widget.index))) {
      _started = true;
      _delay?.cancel();
      _c.value = 1;
    }
  }

  /// The section was painted, so part of it is on screen.
  void _onSeen() {
    if (_started || !mounted) return;
    _started = true;
    HomeFeedEntrance._played.add(widget.index);
    if (HomeFeedEntrance._opened) {
      _c.forward();
      return;
    }
    _delay = Timer(Duration(milliseconds: 30 * widget.index), () {
      HomeFeedEntrance._opened = true;
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SeenOnPaint(
    onSeen: _onSeen,
    child: AnimatedBuilder(
      animation: _t,
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - _t.value)),
          child: child,
        ),
      ),
    ),
  );
}

/// Calls [onSeen] after the first frame that paints it. A list only paints
/// children that are on screen, so this needs no scroll listener.
class _SeenOnPaint extends SingleChildRenderObjectWidget {
  const _SeenOnPaint({required this.onSeen, required super.child});
  final VoidCallback onSeen;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSeenOnPaint(onSeen);

  @override
  void updateRenderObject(BuildContext context, _RenderSeenOnPaint object) =>
      object.onSeen = onSeen;
}

class _RenderSeenOnPaint extends RenderProxyBox {
  _RenderSeenOnPaint(this.onSeen);
  VoidCallback onSeen;
  bool _seen = false;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_seen) {
      _seen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => onSeen());
    }
    super.paint(context, offset);
  }
}
