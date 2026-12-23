import 'package:flutter/material.dart';

/// Softens where a scrolling list meets a bar below it (an input, a dock):
/// the last [extent] pixels fade out while more content sits below, so a card
/// passing under the edge dissolves instead of looking sliced off. Once the
/// user reaches the end of the list, the fade disappears so the final item
/// stays crisp.
class ScrollEdgeFade extends StatefulWidget {
  const ScrollEdgeFade({super.key, required this.child, this.extent = 28});
  final Widget child;
  final double extent;

  @override
  State<ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

class _ScrollEdgeFadeState extends State<ScrollEdgeFade> {
  bool _hasMoreBelow = false;

  void _update(ScrollMetrics m) {
    if (m.axis != Axis.vertical) return;
    final more = m.extentAfter > 1.0;
    if (more != _hasMoreBelow && mounted) {
      setState(() => _hasMoreBelow = more);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0) _update(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0) _update(n.metrics);
          return false;
        },
        child: widget.child,
      ),
    );
    // Keep ShaderMask mounted unconditionally so toggling the fade never
    // unmounts/remounts the scrollable child or resets its scroll position.
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) {
        if (!_hasMoreBelow) {
          return const LinearGradient(
            colors: [Color(0xFF000000), Color(0xFF000000)],
          ).createShader(rect);
        }
        final stop = rect.height <= 0
            ? 1.0
            : (1 - widget.extent / rect.height).clamp(0.0, 1.0);
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFF000000),
            Color(0xFF000000),
            Color(0x00000000),
          ],
          stops: [0, stop, 1],
        ).createShader(rect);
      },
      child: child,
    );
  }
}
