import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/medicine/medicine_service.dart';
import '../../../core/providers/database_provider.dart';

/// Dots under a day in the week strip: none, one (1–2 open things), two
/// (3–5) or three (6+), so a glance shows which days are full.
int loadDots(int openThings) => openThings <= 0
    ? 0
    : openThings <= 2
    ? 1
    : openThings <= 5
    ? 2
    : 3;

/// Open, dated to-dos per day ("2026-12-07" → 3) for the week starting
/// [monday]. Doses are not things, so they are not counted.
final weekLoadProvider = StreamProvider.autoDispose
    .family<Map<String, int>, DateTime>((ref, monday) {
      final db = ref.watch(databaseProvider);
      final start = DateTime(monday.year, monday.month, monday.day);
      final end = start.add(const Duration(days: 7));
      final fmt = DateFormat('yyyy-MM-dd');
      return (db.select(db.taskTable)..where(
            (t) =>
                t.plannedDate.isBiggerOrEqualValue(start) &
                t.plannedDate.isSmallerThanValue(end) &
                t.actualCompletedDate.isNull() &
                t.isArchived.equals(false),
          ))
          .watch()
          .map((rows) {
            final out = <String, int>{};
            for (final t in rows) {
              if (MedicineService.isDoseTask(t.title, t.notes)) continue;
              final key = fmt.format(t.plannedDate!);
              out[key] = (out[key] ?? 0) + 1;
            }
            return out;
          });
    });
