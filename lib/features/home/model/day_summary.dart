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
    this.notes = const [],
  });
  final String label, value, unit;
  final double progress;

  /// More to say, shown in turn with [label] on the card's live line
  /// ("2 left", "0.5 L to go").
  final List<String> notes;

  @override
  bool operator ==(Object other) =>
      other is SummaryLine &&
      other.label == label &&
      other.value == value &&
      other.unit == unit &&
      other.progress == progress &&
      listEquals(other.notes, notes);
  @override
  int get hashCode =>
      Object.hash(label, value, unit, progress, Object.hashAll(notes));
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
  int pct(num a, num b) => b <= 0 ? 0 : (a * 100 / b).round();
  final left = t.total - t.done;
  return DaySummary(
    percent: t.total == 0 ? null : (t.done * 100 / t.total).round(),
    lines: [
      SummaryLine(
        label: 'Things',
        value: t.total == 0 ? '–' : '${t.done}',
        unit: t.total == 0 ? '' : '/${t.total}',
        progress: t.total == 0 ? 0 : t.done / t.total,
        notes: [
          if (t.total > 0) left == 0 ? 'All done' : '$left left',
          if (t.total > 0 && left > 0) '${pct(t.done, t.total)}% done',
        ],
      ),
      SummaryLine(
        label: 'Water',
        value: v.waterMl == 0 ? '–' : _litres(v.waterMl),
        unit: v.waterMl == 0 ? '' : ' L',
        progress: v.waterProgress,
        notes: [
          if (v.waterGoalMl > 0 && v.waterMl > 0)
            '${pct(v.waterMl, v.waterGoalMl)}% of goal',
          if (v.waterGoalMl > v.waterMl && v.waterMl > 0)
            '${_litres(v.waterGoalMl - v.waterMl)} L to go',
        ],
      ),
      SummaryLine(
        label: 'Focus',
        value: v.focusMinutes == 0 ? '–' : '${v.focusMinutes}',
        unit: v.focusMinutes == 0 ? '' : ' min',
        progress: v.focusProgress,
        notes: [
          if (v.focusGoalMinutes > 0 && v.focusMinutes > 0)
            v.focusMinutes >= v.focusGoalMinutes
                ? 'Goal reached'
                : '${v.focusGoalMinutes - v.focusMinutes} min to goal',
        ],
      ),
    ],
  );
}
