import 'package:flutter/foundation.dart';

import 'home_day.dart';

/// One of Home's ring cards: label, value, unit and progress (0–1).
@immutable
class SummaryLine {
  const SummaryLine({
    required this.label,
    required this.value,
    required this.unit,
    required this.progress,
  });
  final String label, value, unit;
  final double progress;

  @override
  bool operator ==(Object other) =>
      other is SummaryLine &&
      other.label == label &&
      other.value == value &&
      other.unit == unit &&
      other.progress == progress;
  @override
  int get hashCode => Object.hash(label, value, unit, progress);
}

/// The day in numbers: the share done and three lines (things, water,
/// focus).
@immutable
class DaySummary {
  const DaySummary({required this.percent, required this.lines});

  /// Share of today's plan that is done (0–100), or null with no plan.
  final int? percent;
  final List<SummaryLine> lines;

  @override
  bool operator ==(Object other) =>
      other is DaySummary &&
      other.percent == percent &&
      listEquals(other.lines, lines);
  @override
  int get hashCode => Object.hash(percent, Object.hashAll(lines));
}

String _litres(int ml) {
  final l = ml / 1000;
  return l == l.roundToDouble() ? l.toStringAsFixed(0) : l.toStringAsFixed(1);
}

/// Builds the summary. Pure; see `day_summary_test.dart`.
DaySummary buildDaySummary(HomeDay day) {
  final t = day.today, v = day.vitals;
  return DaySummary(
    percent: t.total == 0 ? null : (t.done * 100 / t.total).round(),
    lines: [
      SummaryLine(
        label: 'Things',
        value: t.total == 0 ? '–' : '${t.done}',
        unit: t.total == 0 ? '' : '/${t.total}',
        progress: t.total == 0 ? 0 : t.done / t.total,
      ),
      SummaryLine(
        label: 'Water',
        value: v.waterMl == 0 ? '–' : _litres(v.waterMl),
        unit: v.waterMl == 0 ? '' : ' L',
        progress: v.waterProgress,
      ),
      SummaryLine(
        label: 'Focus',
        value: v.focusMinutes == 0 ? '–' : '${v.focusMinutes}',
        unit: v.focusMinutes == 0 ? '' : ' min',
        progress: v.focusProgress,
      ),
    ],
  );
}
