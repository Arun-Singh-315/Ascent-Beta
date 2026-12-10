import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/promises/promise_service.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../promise_copy.dart';

/// A promise's days as a real calendar: Monday-first columns, each day a
/// square with its date, green with a tick when kept, amber for a grace
/// day, red for missed, outlined when it still needs an answer, faint
/// when it is still ahead. A legend with counts sits underneath.
class PromiseCalendar extends StatelessWidget {
  const PromiseCalendar({
    super.key,
    required this.view,
    this.recentDays,
    this.legend = true,
  });

  final PromiseView view;

  /// Only the weeks covering the last this-many days; null for the run.
  final int? recentDays;
  final bool legend;

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = view.progress;
    final weeks = promiseWeeks(
      view.promise.startDay,
      p,
      DateTime.now(),
      recentDays: recentDays,
    );
    final kept = p.days.where((d) => d == DayMark.kept).length;
    final grace = p.days.where((d) => d == DayMark.grace).length;
    final missed = p.days.where((d) => d == DayMark.missed).length;
    return Semantics(
      label:
          'Calendar: $kept kept, $grace grace, $missed missed '
          'out of ${p.days.length} days',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final cell = ((box.maxWidth - 6 * 6) / 7).clamp(24.0, 44.0);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final d in _weekdays)
                    SizedBox(
                      width: cell,
                      child: Text(
                        d,
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (final w in weeks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [for (final c in w) _Cell(c: c, size: cell)],
                  ),
                ),
              if (legend) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _Key(color: t.success, label: 'Kept $kept'),
                    _Key(color: t.warning, label: 'Grace $grace', soft: true),
                    _Key(color: t.danger, label: 'Missed $missed', soft: true),
                    _Key(color: t.action, label: 'To answer', ring: true),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.c, required this.size});
  final PromiseCell c;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final mark = c.mark;
    final (Color fill, Color? ring, Color ink) = switch (mark) {
      null => (Colors.transparent, null, t.labelTertiary.withValues(alpha: .5)),
      DayMark.kept => (t.success.withValues(alpha: .18), t.success, t.success),
      DayMark.grace => (t.warning.withValues(alpha: .16), t.warning, t.warning),
      DayMark.missed => (t.danger.withValues(alpha: .12), null, t.danger),
      DayMark.open => (Colors.transparent, t.action, t.action),
      DayMark.future => (t.lineFaint, null, t.labelTertiary),
      DayMark.rest => (Colors.transparent, null, t.labelTertiary),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(size * .3),
        border: ring == null
            ? (c.isToday
                  ? Border.all(color: t.label.withValues(alpha: .5), width: 1.5)
                  : null)
            : Border.all(color: ring, width: c.isToday ? 2 : 1.5),
      ),
      child: mark == DayMark.kept
          ? AscentIcon(AscentGlyph.check, size: size * .45, color: ink)
          : Text(
              '${c.day.day}',
              style: AscentTextStyles.meta.copyWith(
                color: ink,
                fontSize: (size * .36).clamp(10, 14),
                fontWeight: c.isToday ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.color,
    required this.label,
    this.soft = false,
    this.ring = false,
  });
  final Color color;
  final String label;
  final bool soft, ring;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: ring
              ? Colors.transparent
              : soft
              ? color.withValues(alpha: .2)
              : color,
          borderRadius: BorderRadius.circular(4),
          border: ring || soft ? Border.all(color: color, width: 1.5) : null,
        ),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: AscentTextStyles.meta.copyWith(
          color: context.tokens.labelSecondary,
        ),
      ),
    ],
  );
}
