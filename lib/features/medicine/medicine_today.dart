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

/// Doses that are due or late now (what "Take all" takes).
List<MedicineLog> dueDoses(List<MedicineLog> logs, DateTime now) => [
  for (final l in logs)
    if (doseState(l, now) == DoseState.due ||
        doseState(l, now) == DoseState.late)
      l,
];
