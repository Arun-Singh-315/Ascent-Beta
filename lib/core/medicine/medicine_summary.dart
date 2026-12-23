import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../occurrences/occurrence.dart' as occ;
import 'medicine_moments.dart';

/// Time window for the Medicine adherence summary.
enum MedicineSummaryRange {
  week('7 days', 7),
  month('30 days', 30),
  all('All', null);

  const MedicineSummaryRange(this.label, this.days);
  final String label;
  final int? days;
}

/// One calendar day's status for a medicine.
enum DayAdherence { taken, partial, skipped, missed, none }

/// Per-medicine adherence summary across the chosen range.
class MedicineAdherence {
  const MedicineAdherence({
    required this.medicine,
    required this.daysTaken,
    required this.daysScheduled,
    required this.dosesTaken,
    required this.dosesScheduled,
    required this.dosesSkipped,
    required this.dosesMissed,
    required this.streakDays,
    required this.recentDays,
    required this.ended,
  });

  final Medicine medicine;
  final int daysTaken;
  final int daysScheduled;
  final int dosesTaken;
  final int dosesScheduled;
  final int dosesSkipped;
  final int dosesMissed;
  final int streakDays;
  final List<(DateTime day, DayAdherence state)> recentDays;
  final bool ended;

  bool get isPaused => !medicine.isActive;
  int get percent =>
      dosesScheduled == 0 ? 0 : ((dosesTaken / dosesScheduled) * 100).round();
}

/// Overall care summary across all medicines for a selected range.
class CareSummary {
  const CareSummary({
    required this.range,
    required this.items,
    required this.totalDaysTaken,
    required this.totalDaysScheduled,
    required this.totalDosesTaken,
    required this.totalDosesScheduled,
    required this.totalSkipped,
    required this.totalMissed,
  });

  final MedicineSummaryRange range;
  final List<MedicineAdherence> items;
  final int totalDaysTaken;
  final int totalDaysScheduled;
  final int totalDosesTaken;
  final int totalDosesScheduled;
  final int totalSkipped;
  final int totalMissed;

  int get adherencePercent => totalDosesScheduled == 0
      ? 0
      : ((totalDosesTaken / totalDosesScheduled) * 100).round();
}

String _dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Pure adherence calculation across [medicines] and [logs].
///
/// Only counts doses already taken/skipped or scheduled in the past up to
/// [now]. Skipped doses (`skipReason != null`) never count as taken, matching
/// [MedicineDetailScreen].
CareSummary computeCareSummary({
  required List<Medicine> medicines,
  required List<MedicineLog> logs,
  required MedicineSummaryRange range,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final fromKey = range.days == null
      ? null
      : _dayKey(today.subtract(Duration(days: range.days! - 1)));
  final todayKey = _dayKey(today);

  final logsByMed = <int, List<MedicineLog>>{};
  for (final l in logs) {
    if (l.dateStr.compareTo(todayKey) > 0) continue;
    if (fromKey != null && l.dateStr.compareTo(fromKey) < 0) continue;
    final scheduledAt = occ.doseTime(l.dateStr, l.timeSlot);
    final isPastOrHandled =
        l.isTaken || (scheduledAt != null && !scheduledAt.isAfter(now));
    if (!isPastOrHandled) continue;
    (logsByMed[l.medicineId] ??= []).add(l);
  }

  final overallDaysTaken = <String>{};
  final overallDaysScheduled = <String>{};
  var overallDosesTaken = 0;
  var overallDosesScheduled = 0;
  var overallSkipped = 0;
  var overallMissed = 0;

  final items = <MedicineAdherence>[];
  for (final m in medicines) {
    final medLogs = logsByMed[m.id] ?? const <MedicineLog>[];
    final byDay = <String, List<MedicineLog>>{};
    var dosesTaken = 0;
    var dosesSkipped = 0;
    var dosesMissed = 0;
    for (final l in medLogs) {
      (byDay[l.dateStr] ??= []).add(l);
      if (l.isTaken && l.skipReason == null) {
        dosesTaken++;
      } else if (l.skipReason != null) {
        dosesSkipped++;
      } else {
        dosesMissed++;
      }
    }

    var daysTaken = 0;
    final dayStates = <String, DayAdherence>{};
    for (final entry in byDay.entries) {
      final list = entry.value;
      final taken = list.where((l) => l.isTaken && l.skipReason == null).length;
      final skipped = list.where((l) => l.skipReason != null).length;
      overallDaysScheduled.add(entry.key);
      if (taken > 0) {
        daysTaken++;
        overallDaysTaken.add(entry.key);
      }
      if (taken == list.length) {
        dayStates[entry.key] = DayAdherence.taken;
      } else if (taken > 0) {
        dayStates[entry.key] = DayAdherence.partial;
      } else if (skipped == list.length) {
        dayStates[entry.key] = DayAdherence.skipped;
      } else {
        dayStates[entry.key] = DayAdherence.missed;
      }
    }

    overallDosesTaken += dosesTaken;
    overallDosesScheduled += medLogs.length;
    overallSkipped += dosesSkipped;
    overallMissed += dosesMissed;

    // Last 7 days strip (oldest -> today).
    final recent = <(DateTime, DayAdherence)>[];
    for (var i = 6; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      recent.add((d, dayStates[_dayKey(d)] ?? DayAdherence.none));
    }

    // Current consecutive taken-day streak ending today (or yesterday if today
    // has no dose yet).
    var streak = 0;
    var cursor = today;
    if (!dayStates.containsKey(_dayKey(cursor)) ||
        dayStates[_dayKey(cursor)] == DayAdherence.none) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    while (true) {
      final state = dayStates[_dayKey(cursor)];
      if (state == DayAdherence.taken || state == DayAdherence.partial) {
        streak++;
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }

    items.add(
      MedicineAdherence(
        medicine: m,
        daysTaken: daysTaken,
        daysScheduled: byDay.length,
        dosesTaken: dosesTaken,
        dosesScheduled: medLogs.length,
        dosesSkipped: dosesSkipped,
        dosesMissed: dosesMissed,
        streakDays: streak,
        recentDays: recent,
        ended: lastDay(m)?.isBefore(today) ?? false,
      ),
    );
  }

  // Active first, then paused, then ended; alphabetical within each group.
  int rank(MedicineAdherence a) => a.isPaused ? 1 : (a.ended ? 2 : 0);
  items.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    return a.medicine.name.toLowerCase().compareTo(
      b.medicine.name.toLowerCase(),
    );
  });

  return CareSummary(
    range: range,
    items: items,
    totalDaysTaken: overallDaysTaken.length,
    totalDaysScheduled: overallDaysScheduled.length,
    totalDosesTaken: overallDosesTaken,
    totalDosesScheduled: overallDosesScheduled,
    totalSkipped: overallSkipped,
    totalMissed: overallMissed,
  );
}

/// Crisp doctor/family-ready text version of [summary].
String careSummaryShareText(CareSummary summary) {
  final b = StringBuffer()
    ..writeln('Medicine summary (${summary.range.label})')
    ..writeln(
      'Days taken: ${summary.totalDaysTaken} of ${summary.totalDaysScheduled}',
    )
    ..writeln(
      'Doses taken: ${summary.totalDosesTaken} of ${summary.totalDosesScheduled} (${summary.adherencePercent}%)',
    );
  if (summary.totalSkipped > 0 || summary.totalMissed > 0) {
    b.writeln(
      'Skipped: ${summary.totalSkipped} · Missed: ${summary.totalMissed}',
    );
  }
  b.writeln();
  for (final item in summary.items) {
    final status = item.isPaused
        ? ' (paused)'
        : item.ended
        ? ' (ended)'
        : '';
    b.writeln(
      '• ${item.medicine.name}$status: ${item.daysTaken}/${item.daysScheduled} days · ${item.dosesTaken}/${item.dosesScheduled} doses',
    );
  }
  b
    ..writeln()
    ..write('— shared from Ascent');
  return b.toString();
}
