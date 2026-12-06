import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../shared/icons/app_icons.dart';
import '../../app/theme/text_styles.dart';
import '../../shared/widgets/ascent_button.dart';

/// The You row that replays the tour (not a real route).
const youTourRoute = 'tour';

/// Set once the tour has been seen (finished or skipped).
const featureTourSeenKey = 'feature_tour_seen_v1';

/// One stop on the tour: what to light up and what to say about it.
class TourStep {
  const TourStep(this.target, this.title, this.body);

  /// The [TourTarget.id] to spotlight.
  final String target;
  final String title, body;
}

/// The guided first-run tour, stop by stop.
List<TourStep> ascentTourSteps(String assistant) => [
  const TourStep(
    'home_date',
    'Your calendar',
    'Tap the date any time to see your whole month: things, reminders and '
        'thoughts, day by day.',
  ),
  const TourStep(
    'home_summary',
    'Today at a glance',
    'Things done, water and focus, with one line on what to do next.',
  ),
  const TourStep(
    'tab_things',
    'Things',
    'Plan your day. Type naturally, like “gym 7am 45m”, and it fills in the '
        'time and length. Calendar, reminders and routines are under ⋯.',
  ),
  TourStep(
    'tab_assistant',
    assistant,
    'Ask anything, or tap Brief me to hear your day out loud.',
  ),
  const TourStep(
    'tab_mind',
    'Mind',
    'Catch a thought in a second. Highlight, make lists, turn it into a '
        'to-do.',
  ),
  const TourStep(
    'tab_you',
    'You',
    'Focus, Vault, Library, Travel, Money and settings live here. You can '
        'replay this tour from here too.',
  ),
];

/// Marks a widget the tour can spotlight. While it is on screen its
/// context is known by [id].
class TourTarget extends StatefulWidget {
  const TourTarget({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  static final Map<String, BuildContext> _live = {};

  /// Where [id] is on screen now, or null when it is not shown.
  static Rect? rectOf(String id) {
    final ctx = _live[id];
    if (ctx == null || !ctx.mounted) return null;
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final at = box.localToGlobal(Offset.zero);
    return at & box.size;
  }

  @override
  State<TourTarget> createState() => _TourTargetState();
}

class _TourTargetState extends State<TourTarget> {
  @override
  Widget build(BuildContext context) {
    TourTarget._live[widget.id] = context;
    return widget.child;
  }

  @override
  void dispose() {
    if (TourTarget._live[widget.id] == context) {
      TourTarget._live.remove(widget.id);
    }
    super.dispose();
  }
}

/// Starts the tour over the whole app (root overlay). Steps whose target
/// is not on screen are skipped. Calls [onDone] when finished or skipped.
void startFeatureTour(
  BuildContext context, {
  required List<TourStep> steps,
  SharedPreferences? prefs,
  VoidCallback? onDone,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _TourOverlay(
      steps: steps,
      onClose: () {
        entry.remove();
        prefs?.setBool(featureTourSeenKey, true);
        onDone?.call();
      },
    ),
  );
  overlay.insert(entry);
}

class _TourOverlay extends StatefulWidget {
  const _TourOverlay({required this.steps, required this.onClose});
  final List<TourStep> steps;
  final VoidCallback onClose;

  @override
  State<_TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<_TourOverlay>
    with SingleTickerProviderStateMixin {
  late final List<TourStep> _steps = [
    for (final s in widget.steps)
      if (TourTarget.rectOf(s.target) != null) s,
  ];
  int _i = 0;
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  Rect? _from, _to;

  @override
  void initState() {
    super.initState();
    if (_steps.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onClose());
      return;
    }
    _to = _hole(_steps.first);
    _from = _to!.inflate(240);
    _move.forward();
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  Rect _hole(TourStep s) =>
      (TourTarget.rectOf(s.target) ?? Rect.zero).inflate(6);

  void _next() {
    HapticFeedback.selectionClick();
    if (_i >= _steps.length - 1) return widget.onClose();
    setState(() {
      _i++;
      _from = _current;
      _to = _hole(_steps[_i]);
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
    }
  }

  Rect get _current {
    final v = Curves.easeOutCubic.transform(_move.value);
    return Rect.lerp(_from, _to, v) ?? _to!;
  }

  @override
  Widget build(BuildContext context) {
    if (_steps.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final step = _steps[_i];
    final size = MediaQuery.sizeOf(context);
    final last = _i == _steps.length - 1;
    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: _move,
        builder: (context, _) {
          final hole = _current;
          // The card sits under the spotlight, or above it when the target
          // is in the lower half (the tab bar).
          final below = hole.center.dy < size.height / 2;
          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('tour_scrim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _next,
                  child: CustomPaint(painter: _ScrimPainter(hole: hole)),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                top: below
                    ? math.min(hole.bottom + 14, size.height - 260)
                    : null,
                bottom: below ? null : size.height - hole.top + 14,
                child: Opacity(
                  opacity: Curves.easeOut.transform(_move.value),
                  child: Container(
                    key: const ValueKey('tour_card'),
                    padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
                    decoration: BoxDecoration(
                      color: t.raised,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [
                        BoxShadow(
                          color: CalmBluePalette.tourShadow,
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.title,
                          style: AscentTextStyles.homeTitle.copyWith(
                            color: t.label,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          step.body,
                          style: AscentTextStyles.row.copyWith(
                            color: t.labelSecondary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (var k = 0; k < _steps.length; k++)
                              Container(
                                margin: const EdgeInsets.only(right: 4),
                                width: k == _i ? 16 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: k <= _i ? t.action : t.separator,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            const Spacer(),
                            if (!last)
                              AscentButton.ghost(
                                key: const ValueKey('tour_skip'),
                                label: 'Skip',
                                compact: true,
                                onPressed: widget.onClose,
                              ),
                            const SizedBox(width: 6),
                            AscentButton.primary(
                              key: const ValueKey('tour_next'),
                              label: last ? 'Done' : 'Next',
                              icon: last ? null : AppIcons.arrowForward,
                              iconAtEnd: true,
                              compact: true,
                              onPressed: _next,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A dark veil with a rounded hole over the feature being shown.
class _ScrimPainter extends CustomPainter {
  _ScrimPainter({required this.hole});
  final Rect hole;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      hole,
      Radius.circular(math.min(18, hole.shortestSide / 2)),
    );
    final path = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRRect(r),
    );
    canvas.drawPath(path, Paint()..color = CalmBluePalette.tourScrim);
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = CalmBluePalette.tourRim,
    );
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.hole != hole;
}
