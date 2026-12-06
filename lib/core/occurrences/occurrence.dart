import 'package:flutter/foundation.dart';

import '../database/app_database.dart';

/// What kind of thing is due. Each kind has one source of truth:
/// doses come from `medicine_logs`; to-dos, timed activities and reminders
/// keep their own tables until they move onto this engine too.
enum OccurrenceKind { dose }

/// One moment something is due ("Iron at 8:00 AM on 6 Dec"). Generated from
/// a source row, never stored on its own: the engine reads it, every screen
/// shows it, and one write path changes it (CLAUDE.md §2.10).
@immutable
class Occurrence {
  const Occurrence({
    required this.kind,
    required this.sourceId,
    required this.title,
    required this.at,
    this.detail = '',
    this.note = '',
    this.done = false,
    this.skipReason,
    this.snoozedUntil,
    this.parentId,
    this.parentActive = true,
  });

  final OccurrenceKind kind;

  /// The source row's id (for a dose, the medicine log id).
  final int sourceId;

  /// What it is ("Iron"), and a short detail ("1 tablet").
  final String title, detail;

  /// Instructions or notes ("After food").
  final String note;

  /// When it is due.
  final DateTime at;
  final bool done;
  final String? skipReason;
  final DateTime? snoozedUntil;

  /// The owner (for a dose, the medicine id) and whether it is still active.
  final int? parentId;
  final bool parentActive;

  /// Stable across rebuilds: "dose_42".
  String get key => '${kind.name}_$sourceId';
  bool get skipped => skipReason != null;

  /// When it should ring: the snooze time if snoozed, otherwise when due.
  DateTime get alertAt {
    final s = snoozedUntil;
    return s != null && s.isAfter(at) ? s : at;
  }

  /// Still waiting for an answer, and its owner hasn't been stopped.
  bool get open => !done && parentActive;
}

/// "2026-12-06" + "08:30" → 6 Dec 2026, 8:30. Null when malformed.
DateTime? doseTime(String dateStr, String timeSlot) {
  final day = DateTime.tryParse(dateStr);
  final parts = timeSlot.split(':');
  if (day == null || parts.length != 2) return null;
  final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
  if (h == null || m == null || h > 23 || m > 59) return null;
  return DateTime(day.year, day.month, day.day, h, m);
}

/// Dose occurrences from medicine logs, earliest first. Logs whose medicine
/// is gone or whose time can't be read are left out.
List<Occurrence> doseOccurrences(
  Iterable<MedicineLog> logs,
  Map<int, Medicine> medicines,
) {
  final out = <Occurrence>[];
  for (final log in logs) {
    final med = medicines[log.medicineId];
    final at = doseTime(log.dateStr, log.timeSlot);
    if (med == null || at == null) continue;
    out.add(
      Occurrence(
        kind: OccurrenceKind.dose,
        sourceId: log.id,
        title: med.name.trim(),
        detail: med.dosage.trim(),
        note: med.instructions.trim(),
        at: at,
        done: log.isTaken,
        skipReason: log.skipReason,
        snoozedUntil: log.snoozedUntil,
        parentId: med.id,
        parentActive: med.isActive,
      ),
    );
  }
  out.sort((a, b) {
    final c = a.at.compareTo(b.at);
    return c != 0 ? c : a.sourceId.compareTo(b.sourceId);
  });
  return out;
}
