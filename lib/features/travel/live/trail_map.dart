import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/travel/nearby_finder.dart' show metersBetween;
import '../booking/travel_look.dart';

/// The day drawn as a small map: the way planned in dots, the way walked as
/// a line, places as numbers, and you. It needs no map tiles, so it looks
/// the same with no signal.
class TrailMap extends StatelessWidget {
  const TrailMap({
    super.key,
    required this.path,
    required this.stops,
    this.base,
    this.here,
    this.top = 0,
  });
  final List<TripPointRow> path;

  /// The day's places in order.
  final List<TripStopRow> stops;
  final (double, double)? base;

  /// Where you are now.
  final (double, double)? here;

  /// Room kept clear above (status bar, buttons).
  final double top;

  /// Whether there is enough to draw.
  static bool has(List<TripPointRow> path, List<TripStopRow> stops) =>
      stops.where((s) => s.lat != null).length + path.length >= 2;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final done = stops.where((s) => s.doneAt != null).length;
    return Semantics(
      image: true,
      label: stops.isEmpty
          ? 'Map of your path today'
          : 'Map of the day: ${stops.map((s) => s.name).join(', ')}. $done seen.',
      child: ColoredBox(
        color: p.leafTint,
        child: CustomPaint(
          size: Size.infinite,
          painter: _Trail(
            path: path,
            stops: [
              for (final s in stops)
                if (s.lat != null && s.lon != null) s,
            ],
            base: base,
            here: here,
            top: top,
            p: p,
            number: travelStrong(context).copyWith(fontSize: 13),
            name: travelStrong(context).copyWith(fontSize: 13, color: p.ink),
          ),
        ),
      ),
    );
  }
}

class _Trail extends CustomPainter {
  _Trail({
    required this.path,
    required this.stops,
    required this.base,
    required this.here,
    required this.top,
    required this.p,
    required this.number,
    required this.name,
  });
  final List<TripPointRow> path;
  final List<TripStopRow> stops;
  final (double, double)? base, here;
  final double top;
  final TravelPalette p;
  final TextStyle number, name;

  @override
  void paint(Canvas canvas, Size size) {
    // Quiet contour lines, only to give the ground some depth.
    final ground = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = p.leafInk.withValues(alpha: .1);
    for (var i = 0; i < 6; i++) {
      final y = size.height * (.12 + i * .17);
      canvas.drawPath(
        Path()
          ..moveTo(-10, y)
          ..cubicTo(
            size.width * .3,
            y - 46 + i * 9,
            size.width * .55,
            y + 40 - i * 6,
            size.width + 10,
            y - 22,
          ),
        ground,
      );
    }

    final all = <(double, double)>[
      for (final s in stops) (s.lat!, s.lon!),
      ?here,
    ];
    if (all.isEmpty) return;
    // Today's ground only: the train ride in would shrink it to a dot.
    final mid = all.first;
    final walked = [
      for (final x in path)
        if (metersBetween(mid.$1, mid.$2, x.lat, x.lon) < 60000) (x.lat, x.lon),
    ];
    if (base case final b?
        when metersBetween(mid.$1, mid.$2, b.$1, b.$2) < 60000) {
      all.add(b);
    }
    all.addAll(walked);
    final squash = math.cos(mid.$1 * math.pi / 180);
    final xs = all.map((a) => a.$2 * squash), ys = all.map((a) => -a.$1);
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max);
    final minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    final box = Rect.fromLTRB(
      44,
      top + 26,
      size.width - 44,
      math.max(top + 60, size.height - 78),
    );
    final scale = math.min(
      box.width / math.max(maxX - minX, .002),
      box.height / math.max(maxY - minY, .002),
    );
    final center = Offset((minX + maxX) / 2, (minY + maxY) / 2);
    Offset at((double, double) a) =>
        box.center + (Offset(a.$2 * squash, -a.$1) - center) * scale;

    final route = [
      ?base != null && all.contains(base) ? at(base!) : null,
      for (final s in stops) at((s.lat!, s.lon!)),
    ];
    if (route.length > 1) {
      final line = Path()..moveTo(route.first.dx, route.first.dy);
      for (var i = 1; i < route.length; i++) {
        final a = route[i - 1], b = route[i];
        final bend = Offset(-(b - a).dy, (b - a).dx) * (i.isEven ? .14 : -.14);
        final c = (a + b) / 2 + bend;
        line.quadraticBezierTo(c.dx, c.dy, b.dx, b.dy);
      }
      final dots = Paint()..color = p.soft.withValues(alpha: .7);
      for (final m in line.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 9) {
          canvas.drawCircle(m.getTangentForOffset(d)!.position, 1.7, dots);
        }
      }
    }
    if (walked.length > 1) {
      final first = at(walked.first);
      final line = Path()..moveTo(first.dx, first.dy);
      for (final w in walked.skip(1)) {
        final o = at(w);
        line.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = p.leaf,
      );
    }
    void words(String t, TextStyle style, Offset o, {bool label = false}) {
      final tp = TextPainter(
        text: TextSpan(text: t, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: label ? 150 : 40);
      if (!label) return tp.paint(canvas, o - tp.size.center(Offset.zero));
      final x = (o.dx - tp.width / 2)
          .clamp(8.0, math.max(8.0, size.width - tp.width - 8))
          .toDouble();
      final r = Rect.fromLTWH(x - 7, o.dy + 17, tp.width + 14, tp.height + 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(9)),
        Paint()..color = p.card.withValues(alpha: .92),
      );
      tp.paint(canvas, Offset(x, o.dy + 19));
    }

    final nextAt = stops.indexWhere((s) => s.doneAt == null);
    for (final (i, s) in stops.indexed) {
      final o = at((s.lat!, s.lon!));
      final done = s.doneAt != null, next = i == nextAt;
      canvas
        ..drawCircle(o, 14, Paint()..color = p.card)
        ..drawCircle(
          o,
          12,
          Paint()
            ..color = done
                ? p.leaf
                : next
                ? p.honey
                : p.skyTint,
        );
      words(
        done ? '✓' : '${i + 1}',
        number.copyWith(
          color: done
              ? TravelPalette.onLeaf
              : next
              ? TravelPalette.onHoney
              : p.skyInk,
        ),
        o,
      );
    }
    if (nextAt >= 0) {
      final s = stops[nextAt];
      words(s.name, name, at((s.lat!, s.lon!)), label: true);
    }
    if (here case final h?) {
      final o = at(h);
      canvas
        ..drawCircle(o, 17, Paint()..color = p.clay.withValues(alpha: .22))
        ..drawCircle(o, 9, Paint()..color = p.card)
        ..drawCircle(o, 6.5, Paint()..color = p.clay);
    }
  }

  @override
  bool shouldRepaint(_Trail old) =>
      old.path.length != path.length ||
      old.here != here ||
      old.p != p ||
      old.top != top ||
      old.stops.length != stops.length ||
      [for (final (i, s) in stops.indexed) old.stops[i] != s].contains(true);
}
