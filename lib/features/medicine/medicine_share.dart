import 'dart:convert';

import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';

/// The medicine list as a short message, grouped by time, for family or a
/// doctor: what is taken when, and how today went.
String medicineShareText({
  required List<Medicine> medicines,
  required List<MedicineLog> today,
  String? whose,
}) {
  final active = medicines.where((m) => m.isActive).toList();
  final bySlot = <String, List<Medicine>>{};
  for (final m in active) {
    List<String> times = [];
    try {
      times = (jsonDecode(m.scheduledTimes) as List).cast<String>();
    } catch (_) {}
    for (final t in times) {
      (bySlot[t] ??= []).add(m);
    }
  }
  final b = StringBuffer()
    ..writeln(whose == null ? '💊 My medicines' : '💊 Medicines for $whose')
    ..writeln();
  for (final slot in bySlot.keys.toList()..sort()) {
    final meds = bySlot[slot]!;
    final notes = {for (final m in meds) m.instructions.trim()};
    final shared = notes.length == 1 && notes.first.isNotEmpty
        ? ' (${notes.first.toLowerCase()})'
        : '';
    b.writeln('${MedicineService.formatTimeSlot(slot).toLowerCase()}$shared');
    for (final m in meds) {
      final own = shared.isEmpty && m.instructions.trim().isNotEmpty
          ? ', ${m.instructions.trim().toLowerCase()}'
          : '';
      b.writeln('• ${m.name} ${m.dosage}$own');
    }
    b.writeln();
  }
  if (bySlot.isEmpty) b.writeln('No medicines right now.\n');
  if (today.isNotEmpty) {
    final taken = today.where((l) => l.isTaken).length;
    b.writeln('Today: $taken of ${today.length} taken');
  }
  b.write('— shared from Ascent');
  return b.toString();
}
