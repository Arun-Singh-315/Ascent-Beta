import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../core/services/haptics.dart';

/// A small live "screen" that turns through a few facts on its own, like a
/// TV ticker: each one rises and fades in, holds for [hold], then gives way
/// to the next. Dots show where you are. With [onOpen] a tap opens what the
/// fact is about and a swipe turns it; without, a tap turns it.
///
/// A quiet timer turns it, never an animation loop, and it doesn't turn
/// while its tickers are muted (another tab, a covered page). With
/// reduce-motion on it never turns by itself; a tap still does, with a
/// plain fade.
class LiveRotator extends StatefulWidget {
  const LiveRotator({
    super.key,
    required this.children,
    this.hold = const Duration(seconds: 5),
    this.dots = true,
    this.alignment = Alignment.centerLeft,
    this.tappable = true,
    this.onOpen,
  });

  /// Opens the fact at this index.
  final ValueChanged<int>? onOpen;

  final List<Widget> children;
  final Duration hold;
  final bool dots;
  final AlignmentGeometry alignment;

  /// False inside something that is itself a button (the tap goes to it).
  final bool tappable;

  @override
  State<LiveRotator> createState() => _LiveRotatorState();
}

class _LiveRotatorState extends State<LiveRotator> {
  Timer? _clock;
  int _at = 0;

  void _turn([int by = 1]) {
    if (widget.children.length < 2) return;
    setState(() => _at = (_at + by) % widget.children.length);
    _restart();
  }

  void _restart() {
    _clock?.cancel();
    _clock = null;
    if (!mounted) return;
    final still = MediaQuery.disableAnimationsOf(context);
    if (still || widget.children.length < 2) return;
    _clock = Timer(widget.hold, () {
      if (!mounted) return;
      // Off screen: wait, and look again next time.
      if (!TickerMode.valuesOf(context).enabled) {
        _restart();
        return;
      }
      _turn();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void didUpdateWidget(LiveRotator old) {
    super.didUpdateWidget(old);
    if (_at >= widget.children.length) _at = 0;
    if (old.children.length != widget.children.length) _restart();
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = widget.children.length;
    if (n == 0) return const SizedBox.shrink();
    final still = MediaQuery.disableAnimationsOf(context);
    final view = AnimatedSwitcher(
      duration: Duration(milliseconds: still ? 150 : 420),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(alignment: widget.alignment, children: [...previous, ?current]),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: still
            ? child
            : SlideTransition(
                position: Tween(
                  begin: const Offset(0, .35),
                  end: Offset.zero,
                ).animate(a),
                child: child,
              ),
      ),
      child: KeyedSubtree(
        key: ValueKey('live_rotator_$_at'),
        child: widget.children[_at],
      ),
    );
    final open = widget.onOpen;
    if (open == null && (n < 2 || (!widget.tappable && !widget.dots))) {
      return ClipRect(child: view);
    }
    return Semantics(
      button: true,
      hint: open == null ? 'Tap for the next one' : 'Opens it',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AscentHaptics.selectionClick();
          open == null ? _turn() : open(_at);
        },
        onHorizontalDragEnd: open == null || n < 2
            ? null
            : (d) {
                final v = d.primaryVelocity ?? 0;
                if (v.abs() > 80) _turn(v < 0 ? 1 : -1);
              },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRect(child: view),
            if (widget.dots && n > 1) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < n; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.only(right: 4),
                      width: i == _at ? 14 : 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: i == _at ? t.action : t.separator,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One fact on a [LiveRotator]: a small tinted icon, a line, and an
/// optional second line.
class LiveFact extends StatelessWidget {
  const LiveFact({
    super.key,
    required this.icon,
    required this.text,
    this.detail,
    this.tint,
    this.style,
    this.detailStyle,
  });
  final IconData icon;
  final String text;
  final String? detail;
  final Color? tint;
  final TextStyle? style;
  final TextStyle? detailStyle;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = tint ?? t.action;
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: c.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 15, color: c),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
              if (detail != null)
                Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: detailStyle,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
