import '../../core/database/app_database.dart';

/// How long after its scheduled minute a dose stays actively due before it
/// becomes missed ("lost") in real time.
const doseRealTimeWindow = Duration(minutes: 30);

/// Rich status for UI rendering and safe post-hoc editing.
enum DoseStatus {
  /// Still ahead of its scheduled time.
  upcoming,

  /// Currently inside the real-time window (0–30 min past scheduled/snoozed).
  due,

  /// Marked taken (crossed in black/primary ink).
  taken,

  /// Past the 30-minute real-time window and not taken (crossed in red).
  missed,

  /// Explicitly skipped with a reason (not counted as taken).
  skipped,
}

/// Where a dose stands right now (legacy coarse bucket kept for callers).
enum DoseState {
  /// Taken (or skipped — check [resolveDoseStatus] when distinguishing).
  taken,

  /// More than 30 minutes past its time and not taken (missed).
  late,

  /// Its time has come (within the 30-minute real-time window).
  due,

  /// Still ahead.
  later,
}

int _minutes(String slot) {
  final parts = slot.split(':');
  return (int.tryParse(parts.first) ?? 0) * 60 +
      (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
}

/// Scheduled local [DateTime] for [log] using `dateStr` ("YYYY-MM-DD") and `timeSlot` ("HH:mm").
DateTime doseScheduledAt(MedicineLog log, {DateTime? fallbackDay}) {
  final day = DateTime.tryParse(log.dateStr) ?? fallbackDay ?? DateTime.now();
  final parts = log.timeSlot.split(':');
  final h = int.tryParse(parts.first) ?? 0;
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return DateTime(day.year, day.month, day.day, h, m);
}

/// Single source of truth for a dose's real-time status (30-min cutoff).
DoseStatus resolveDoseStatus(MedicineLog log, DateTime now) {
  if (log.skipReason != null) return DoseStatus.skipped;
  if (log.isTaken) return DoseStatus.taken;
  final scheduled = doseScheduledAt(log, fallbackDay: now);
  final effective =
      log.snoozedUntil != null && log.snoozedUntil!.isAfter(scheduled)
      ? log.snoozedUntil!
      : scheduled;
  if (now.isBefore(effective)) return DoseStatus.upcoming;
  if (now.isAfter(effective.add(doseRealTimeWindow))) return DoseStatus.missed;
  return DoseStatus.due;
}

DoseState doseState(MedicineLog log, DateTime now) =>
    switch (resolveDoseStatus(log, now)) {
      DoseStatus.taken || DoseStatus.skipped => DoseState.taken,
      DoseStatus.missed => DoseState.late,
      DoseStatus.due => DoseState.due,
      DoseStatus.upcoming => DoseState.later,
    };

/// "in 3 h", "in 1 h 20 min", "in 20 min" until [slot] ("HH:mm"); "now"
/// once it has come.
String doseIn(String slot, DateTime now) {
  final m = _minutes(slot) - (now.hour * 60 + now.minute);
  if (m <= 0) return 'now';
  if (m < 60) return 'in $m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 || h >= 3 ? 'in $h h' : 'in $h h $r min';
}

/// Minutes left in the 30-min real-time window for a currently-due dose.
String? doseWindowLeft(MedicineLog log, DateTime now) {
  if (resolveDoseStatus(log, now) != DoseStatus.due) return null;
  final scheduled = doseScheduledAt(log, fallbackDay: now);
  final effective =
      log.snoozedUntil != null && log.snoozedUntil!.isAfter(scheduled)
      ? log.snoozedUntil!
      : scheduled;
  final left = effective.add(doseRealTimeWindow).difference(now).inMinutes;
  if (left <= 0) return '<1 min left';
  return '$left min left';
}

/// Doses that are actively due RIGHT NOW (inside the 30-minute window only).
/// Missed (>30 min) and future doses are intentionally excluded from bulk Take.
List<MedicineLog> dueDoses(List<MedicineLog> logs, DateTime now) => [
  for (final l in logs)
    if (resolveDoseStatus(l, now) == DoseStatus.due) l,
];

/// Doses from today that have passed the 30-minute window without being taken
/// or skipped. Always surfaced separately from [dueDoses].
List<MedicineLog> missedDosesToday(List<MedicineLog> logs, DateTime now) => [
  for (final l in logs)
    if (resolveDoseStatus(l, now) == DoseStatus.missed) l,
];

/// Doses scheduled later today.
List<MedicineLog> upcomingDosesToday(List<MedicineLog> logs, DateTime now) => [
  for (final l in logs)
    if (resolveDoseStatus(l, now) == DoseStatus.upcoming) l,
];

/// Clean top-level bucket for a time slot on Today's Medicine screen so missed
/// doses never sit disguised inside "Due now" or active upcoming slots.
enum DoseSlotCategory { due, missed, upcoming, done }

/// Categorizes one time slot's logs into a single visual bucket.
DoseSlotCategory categorizeSlot(List<MedicineLog> logs, DateTime now) {
  final statuses = [for (final l in logs) resolveDoseStatus(l, now)];
  if (statuses.any((s) => s == DoseStatus.due)) return DoseSlotCategory.due;
  if (statuses.any((s) => s == DoseStatus.missed)) {
    return DoseSlotCategory.missed;
  }
  if (statuses.any((s) => s == DoseStatus.upcoming)) {
    return DoseSlotCategory.upcoming;
  }
  return DoseSlotCategory.done;
}

/// Title-cased first name for warm personal copy, or null when unset.
String? firstNameOf(String? rawName) {
  final trimmed = rawName?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final first = trimmed.split(RegExp(r'\s+')).first;
  if (first.isEmpty) return null;
  return '${first[0].toUpperCase()}${first.substring(1)}';
}

/// Warm, personal time-of-day heading for the Medicine Today hero card.
String personalMedicineGreeting(
  DateTime now, {
  String? firstName,
  required bool allDone,
  required bool hasDue,
  required bool hasMissed,
}) {
  final name = firstName == null ? '' : ', $firstName';
  if (allDone) return 'All set for today$name';
  if (hasDue) return 'Time for your care$name';
  final h = now.hour;
  if (h >= 5 && h < 12) return 'Good morning$name';
  if (h >= 12 && h < 17) return 'Afternoon check-in$name';
  if (h >= 17 && h < 21) return 'Evening care$name';
  return 'Night wind-down$name';
}

/// Calm, human subline explaining today's rhythm without robotic counters.
String personalMedicineSubline({
  required bool allDone,
  required int dueCount,
  required int missedCount,
  required int skippedCount,
  required int totalCount,
  String? nextTimeLabel,
}) {
  if (totalCount == 0) return 'Nothing scheduled for today.';
  if (allDone) {
    return skippedCount > 0
        ? 'Today is wrapped up — take it easy.'
        : 'Every dose taken. Nice work looking after yourself.';
  }
  if (dueCount > 0) {
    return dueCount == 1
        ? '1 dose is ready right now.'
        : '$dueCount doses are ready right now.';
  }
  if (nextTimeLabel != null && missedCount > 0) {
    return 'Next at $nextTimeLabel. Earlier ones can wait below.';
  }
  if (nextTimeLabel != null) {
    return 'You’re on track. Next up at $nextTimeLabel.';
  }
  if (missedCount > 0) {
    return 'No stress — check off anything you took earlier.';
  }
  return 'Take it one moment at a time.';
}

/// Human day-part name for an `"HH:mm"` slot.
String dayPartOf(String slot) {
  final h = int.tryParse(slot.split(':').first) ?? 0;
  if (h >= 5 && h < 12) return 'Morning';
  if (h >= 12 && h < 17) return 'Afternoon';
  if (h >= 17 && h < 21) return 'Evening';
  return 'Night';
}
