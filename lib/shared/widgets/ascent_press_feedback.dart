import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Observes contact without competing with taps, long presses, or swipes.
class AscentPressFeedback extends StatefulWidget {
  const AscentPressFeedback({
    super.key,
    required this.child,
    this.enabled = true,
  });
  final Widget child;
  final bool enabled;
  @override
  State<AscentPressFeedback> createState() => _AscentPressFeedbackState();
}

class _AscentPressFeedbackState extends State<AscentPressFeedback> {
  int? _pointer;
  Offset? _origin;
  bool _pressed = false;
  void _release() {
    _pointer = null;
    _origin = null;
    if (mounted && _pressed) setState(() => _pressed = false);
  }

  @override
  void didUpdateWidget(AscentPressFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _release();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.deferToChild,
    onPointerDown: (event) {
      if (!widget.enabled ||
          _pointer != null ||
          event.buttons != kPrimaryButton) {
        return;
      }
      _pointer = event.pointer;
      _origin = event.position;
      setState(() => _pressed = true);
    },
    onPointerMove: (event) {
      if (event.pointer == _pointer &&
          _origin != null &&
          (event.position - _origin!).distance > kTouchSlop) {
        _release();
      }
    },
    onPointerUp: (event) {
      if (event.pointer == _pointer) _release();
    },
    onPointerCancel: (event) {
      if (event.pointer == _pointer) _release();
    },
    // Cards and tiles press in a touch deeper and spring back.
    child: AnimatedScale(
      scale: _pressed && !MediaQuery.disableAnimationsOf(context) ? .97 : 1,
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context)
            ? 0
            : (_pressed ? 90 : 280),
      ),
      curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}

/// The 3D press for filled buttons: raised at rest (a soft coloured shadow
/// below and a faint light along the top edge), it sinks 2 pt and the
/// shadow tucks in while pressed, then springs back up on release.
/// Reduce-motion keeps the look but drops the movement.
class AscentDepth extends StatelessWidget {
  const AscentDepth({
    super.key,
    required this.child,
    required this.pressed,
    required this.color,
    this.radius,
    this.circle = false,
  });

  final Widget child;
  final bool pressed;

  /// The fill; the shadow is a deeper shade of it.
  final Color color;
  final BorderRadius? radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final down = pressed && !still;
    final shape = circle ? BoxShape.circle : BoxShape.rectangle;
    return AnimatedContainer(
      duration: Duration(milliseconds: still ? 0 : (down ? 90 : 260)),
      curve: down ? Curves.easeOut : Curves.easeOutBack,
      transform: Matrix4.translationValues(0, down ? 2 : 0, 0),
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: circle ? null : radius,
        boxShadow: [
          BoxShadow(
            color: Color.alphaBlend(
              Colors.black.withValues(alpha: .35),
              color,
            ).withValues(alpha: dark ? (down ? .30 : .55) : (down ? .18 : .34)),
            blurRadius: down ? 3 : 12,
            offset: Offset(0, down ? 1 : 5),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        shape: shape,
        borderRadius: circle ? null : radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: down ? .04 : .16),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, .55],
        ),
      ),
      child: child,
    );
  }
}
