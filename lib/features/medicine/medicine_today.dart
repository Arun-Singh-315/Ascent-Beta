import '../../core/database/app_database.dart';

/// Where a dose stands right now.
enum DoseState {
  /// Taken.
  taken,

  /// More than an hour past its time and not taken.
  late,

  /// Its time has come (within the last hour).
  due,

  /// Still ahead.
  later,
}

int _minutes(String slot) {
  final parts = slot.split(':');
  return (int.tryParse(parts.first) ?? 0) * 60 +
      (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
}

DoseState doseState(MedicineLog log, DateTime now) {
  if (log.isTaken) return DoseState.taken;
  final diff = now.hour * 60 + now.minute - _minutes(log.timeSlot);
  if (diff < 0) return DoseState.later;
  return diff > 60 ? DoseState.late : DoseState.due;
}

/// "in 3 h", "in 1 h 20 min", "in 20 min" until [slot] ("HH:mm"); "now"
/// once it has come.
String doseIn(String slot, DateTime now) {
  final m = _minutes(slot) - (now.hour * 60 + now.minute);
  if (m <= 0) return 'now';
  if (m < 60) return 'in $m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 || h >= 3 ? 'in $h h' : 'in $h h $r min';
}

/// Doses that are due or late now (what "Take all" takes).
List<MedicineLog> dueDoses(List<MedicineLog> logs, DateTime now) => [
  for (final l in logs)
    if (doseState(l, now) == DoseState.due ||
        doseState(l, now) == DoseState.late)
      l,
];
