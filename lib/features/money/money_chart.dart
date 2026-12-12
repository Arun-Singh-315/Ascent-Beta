import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/services/haptics.dart';
import 'money_activity.dart' show money;
import 'money_data.dart';

/// Money's line, the way a trading app shows a price: what has gone out so
/// far this period as a rising line, last period dashed behind it, and the
/// budget as a level. Drag along it to read any day; the line is green
/// while you're spending less than last time and amber when more.
class MoneyChart extends StatefulWidget {
  const MoneyChart({
    super.key,
    required this.o,
    required this.labelOf,
    required this.lastWord,
  });
  final MoneyOverview o;

  /// The name of bucket i ("7 Dec", "Wed", "Mar").
  final String Function(int i) labelOf;

  /// "last month", "last week", "last year".
  final String lastWord;

  @override
  State<MoneyChart> createState() => _MoneyChartState();
}

class _MoneyChartState extends State<MoneyChart>
    with SingleTickerProviderStateMixin {
  int? _at;
  late final _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_draw.isAnimating || _draw.value > 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _draw.value = 1;
    } else {
      _draw.forward();
    }
  }

  @override
  void didUpdateWidget(MoneyChart old) {
    super.didUpdateWidget(old);
    // A new period draws in again.
    if (old.o.range != widget.o.range &&
        !MediaQuery.disableAnimationsOf(context)) {
      _draw.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  void _scrub(Offset p, double width) {
    final n = widget.o.bars.length;
    if (n < 2) return;
    final i = (p.dx / width * (n - 1)).round().clamp(0, n - 1);
    if (i != _at) {
      AscentHaptics.selectionClick();
      setState(() => _at = i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = widget.o;
    final cur = runningTotal(o.bars);
    final prev = runningTotal(o.prevBars);
    final today = o.today.clamp(0, cur.length - 1);
    final spent = cur.isEmpty ? 0 : cur[today];
    final prevSame = prev.isEmpty ? 0 : prev[math.min(today, prev.length - 1)];
    final over =
        (o.budgetMinor != null && spent > o.budgetMinor!) || spent > prevSame;
    final line = over ? t.warning : t.success;
    final at = _at;
    final read = at == null
        ? null
        : [
            widget.labelOf(at),
            if (at <= today) '${money(cur[at])} so far' else 'Not yet',
            if (at < prev.length && prev[at] > 0)
              '${widget.lastWord} ${money(prev[at])}',
          ].join(' · ');
    final summary = [
      '${money(spent)} spent so far',
      if (prevSame > 0) '${widget.lastWord} ${money(prevSame)} by now',
      if (o.budgetMinor != null) 'budget ${money(o.budgetMinor!)}',
    ].join(', ');
    return Semantics(
      label: 'Spending chart: $summary',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 20,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              child: Text(
                read ?? 'Drag along the line to see any day',
                key: ValueKey(read),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.tabular(AscentTextStyles.meta).copyWith(
                  color: read == null ? t.labelTertiary : t.label,
                  fontWeight: read == null ? null : FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, box) => GestureDetector(
              key: const ValueKey('money_chart'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) =>
                  _scrub(d.localPosition, box.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _scrub(d.localPosition, box.maxWidth),
              onHorizontalDragEnd: (_) => setState(() => _at = null),
              onTapDown: (d) => _scrub(d.localPosition, box.maxWidth),
              onTapUp: (_) => Future<void>.delayed(
                const Duration(milliseconds: 1600),
                () => mounted ? setState(() => _at = null) : null,
              ),
              child: AnimatedBuilder(
                animation: _draw,
                builder: (_, _) => CustomPaint(
                  size: Size(box.maxWidth, 116),
                  painter: _Line(
                    cur: cur,
                    prev: prev,
                    today: today,
                    budget: o.budgetMinor,
                    line: line,
                    ghost: t.labelTertiary,
                    level: t.danger,
                    grid: t.separator,
                    at: at,
                    progress: Curves.easeOutCubic.transform(_draw.value),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final (i, align) in [
                (0, TextAlign.left),
                (cur.length ~/ 2, TextAlign.center),
                (cur.length - 1, TextAlign.right),
              ])
                Expanded(
                  child: Text(
                    widget.labelOf(i),
                    textAlign: align,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Line extends CustomPainter {
  _Line({
    required this.cur,
    required this.prev,
    required this.today,
    required this.budget,
    required this.line,
    required this.ghost,
    required this.level,
    required this.grid,
    required this.at,
    required this.progress,
  });
  final List<int> cur, prev;
  final int today;
  final int? budget, at;
  final Color line, ghost, level, grid;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final n = cur.length;
    if (n < 2) return;
    final top = [
      if (cur.isNotEmpty) cur[today],
      if (prev.isNotEmpty) prev.last,
      ?budget,
    ].fold<int>(1, math.max);
    const pad = 6.0;
    final h = size.height - pad * 2;
    double x(int i) => size.width * i / (n - 1);
    double y(num v) => pad + h - h * (v / (top * 1.08));

    // Faint guides.
    final guide = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, .5, 1.0]) {
      final gy = pad + h * f;
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), guide);
    }

    // Budget level, dotted.
    if (budget != null) {
      final by = y(budget!);
      final dot = Paint()
        ..color = level.withValues(alpha: .7)
        ..strokeWidth = 1.2;
      for (var dx = 0.0; dx < size.width; dx += 6) {
        canvas.drawLine(Offset(dx, by), Offset(dx + 2.5, by), dot);
      }
    }

    // Last period, dashed, stretched to this period's width.
    if (prev.length > 1) {
      final pm = prev.length - 1;
      final pts = [
        for (var i = 0; i <= pm; i++) Offset(size.width * i / pm, y(prev[i])),
      ];
      final dash = Paint()
        ..color = ghost.withValues(alpha: .8)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      _dashed(canvas, pts, dash);
    }

    // This period, up to today, drawing in.
    final last = today * progress;
    final path = Path()..moveTo(x(0), y(cur[0]));
    for (var i = 1; i <= today; i++) {
      if (i > last + 1) break;
      final f = (last - (i - 1)).clamp(0.0, 1.0);
      final px = x(i - 1) + (x(i) - x(i - 1)) * f;
      final py = y(cur[i - 1]) + (y(cur[i]) - y(cur[i - 1])) * f;
      path.lineTo(px, py);
    }
    final end = path.getBounds().isEmpty
        ? Offset(x(0), y(cur[0]))
        : _lastPoint(path) ?? Offset(x(0), y(cur[0]));
    final fill = Path.from(path)
      ..lineTo(end.dx, pad + h)
      ..lineTo(0, pad + h)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: .16), line.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(end, 7, Paint()..color = line.withValues(alpha: .18));
    canvas.drawCircle(end, 3.5, Paint()..color = line);

    // The day being read.
    if (at != null) {
      final ax = x(at!);
      canvas.drawLine(
        Offset(ax, 0),
        Offset(ax, size.height),
        Paint()
          ..color = ghost
          ..strokeWidth = 1,
      );
      if (at! <= today) {
        canvas.drawCircle(Offset(ax, y(cur[at!])), 4.5, Paint()..color = line);
      }
      if (prev.length > 1) {
        final pi = (at! * (prev.length - 1) / (n - 1)).round();
        canvas.drawCircle(Offset(ax, y(prev[pi])), 3.5, Paint()..color = ghost);
      }
    }
  }

  static Offset? _lastPoint(Path p) {
    Offset? last;
    for (final m in p.computeMetrics()) {
      final t = m.getTangentForOffset(m.length);
      if (t != null) last = t.position;
    }
    return last;
  }

  static void _dashed(Canvas canvas, List<Offset> pts, Paint paint) {
    const on = 4.0, off = 4.0;
    var draw = true;
    var left = on;
    for (var i = 1; i < pts.length; i++) {
      var a = pts[i - 1];
      final b = pts[i];
      var seg = (b - a).distance;
      final dir = seg == 0 ? Offset.zero : (b - a) / seg;
      while (seg > 0) {
        final step = math.min(left, seg);
        final next = a + dir * step;
        if (draw) canvas.drawLine(a, next, paint);
        a = next;
        seg -= step;
        left -= step;
        if (left <= 0) {
          draw = !draw;
          left = draw ? on : off;
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Line o) =>
      o.progress != progress ||
      o.at != at ||
      o.line != line ||
      o.today != today ||
      !identical(o.cur, cur);
}
