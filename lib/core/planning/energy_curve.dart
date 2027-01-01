import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'planner_models.dart';

/// Pure circadian energy baseline model used by the timeline curve and
/// smart slot warnings. Zero network, zero assumptions beyond user choice.
@immutable
class EnergyWindow {
  const EnergyWindow({required this.startMinute, required this.endMinute});
  final int startMinute;
  final int endMinute;

  String get label =>
      '${formatMinuteOfDay(startMinute)} – ${formatMinuteOfDay(endMinute)}';
}

/// Returns a smooth energy score (`0.18..1.0`) for [minuteOfDay] inside
/// `[wakeMinute, sleepMinute]`.
double energyScoreAt({
  required int minuteOfDay,
  required EnergyPeak peak,
  required int wakeMinute,
  required int sleepMinute,
}) {
  final span = (sleepMinute - wakeMinute).clamp(240, 20 * 60);
  final t = ((minuteOfDay - wakeMinute) / span).clamp(0.0, 1.0);

  return switch (peak) {
    // Classic morning peak with gentle post-lunch dip around t = 0.50.
    EnergyPeak.morning =>
      (0.62 +
              0.38 * math.exp(-math.pow((t - 0.22) / 0.20, 2)) -
              0.28 * math.exp(-math.pow((t - 0.55) / 0.16, 2)) +
              0.14 * math.exp(-math.pow((t - 0.78) / 0.18, 2)))
          .clamp(0.18, 1.0),
    // Smooth even baseline with slight taper late at night.
    EnergyPeak.steady =>
      (0.78 -
              0.12 * math.exp(-math.pow((t - 0.52) / 0.18, 2)) -
              0.32 * math.pow(math.max(0.0, t - 0.78) / 0.22, 1.6))
          .clamp(0.25, 0.92),
    // Gentle ramp morning → strong late-afternoon / evening peak.
    EnergyPeak.evening =>
      (0.48 +
              0.18 * math.exp(-math.pow((t - 0.28) / 0.20, 2)) -
              0.12 * math.exp(-math.pow((t - 0.48) / 0.12, 2)) +
              0.46 * math.exp(-math.pow((t - 0.74) / 0.20, 2)))
          .clamp(0.20, 1.0),
  };
}

/// Samples [points] evenly across the waking window for custom curve painting.
List<double> sampleEnergyCurve({
  required EnergyPeak peak,
  required int wakeMinute,
  required int sleepMinute,
  int points = 24,
}) {
  final n = points < 4 ? 4 : points;
  return [
    for (var i = 0; i < n; i++)
      energyScoreAt(
        minuteOfDay: wakeMinute + ((sleepMinute - wakeMinute) * i ~/ (n - 1)),
        peak: peak,
        wakeMinute: wakeMinute,
        sleepMinute: sleepMinute,
      ),
  ];
}

/// Returns the user's primary peak focus window (2–3 hours inside waking span).
EnergyWindow peakEnergyWindow({
  required EnergyPeak peak,
  required int wakeMinute,
  required int sleepMinute,
}) {
  final span = (sleepMinute - wakeMinute).clamp(240, 20 * 60);
  int round15(double raw) => ((raw / 15).round() * 15).clamp(0, 24 * 60 - 15);
  return switch (peak) {
    EnergyPeak.morning => EnergyWindow(
      startMinute: round15(wakeMinute + span * 0.10),
      endMinute: round15(wakeMinute + span * 0.32),
    ),
    EnergyPeak.steady => EnergyWindow(
      startMinute: round15(wakeMinute + span * 0.22),
      endMinute: round15(wakeMinute + span * 0.45),
    ),
    EnergyPeak.evening => EnergyWindow(
      startMinute: round15(wakeMinute + span * 0.60),
      endMinute: round15(wakeMinute + span * 0.84),
    ),
  };
}

/// Returns a gentle mismatch warning when a long focus block (`>= 45m`) is
/// placed inside a low-energy trough (`< 0.48`), or null when well-aligned.
String? energyFitWarning({
  required int startMinute,
  required int durationMinutes,
  required EnergyPeak peak,
  required int wakeMinute,
  required int sleepMinute,
}) {
  if (durationMinutes < 45) return null;
  final score = energyScoreAt(
    minuteOfDay: startMinute + durationMinutes ~/ 2,
    peak: peak,
    wakeMinute: wakeMinute,
    sleepMinute: sleepMinute,
  );
  if (score >= 0.48) return null;
  final best = peakEnergyWindow(
    peak: peak,
    wakeMinute: wakeMinute,
    sleepMinute: sleepMinute,
  );
  return 'Low energy window — peak focus is usually ${best.label}.';
}
