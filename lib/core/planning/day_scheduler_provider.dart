import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/database_provider.dart';
import 'day_scheduler.dart';

/// Builds a live [DayScheduleAnalysis] for a calendar day from real local
/// Drift records: open timed Tasks, active Medicine doses, and standalone
/// Reminders. Zero network, instant, offline-first.
final dayScheduleProvider = FutureProvider.autoDispose
    .family<DayScheduleAnalysis, DateTime>((ref, rawDay) async {
      final db = ref.watch(databaseProvider);
      final day = DateTime(rawDay.year, rawDay.month, rawDay.day);
      final nextDay = DateTime(day.year, day.month, day.day + 1);
      final dateStr = DateFormat('yyyy-MM-dd').format(day);
      final now = DateTime.now();

      final blocks = <BusyBlock>[];

      // 1. Open timed Tasks on this day.
      final tasks =
          await (db.select(db.taskTable)..where(
                (t) =>
                    t.isArchived.equals(false) &
                    t.actualCompletedDate.isNull() &
                    t.plannedDate.isNotNull(),
              ))
              .get();
      for (final t in tasks) {
        final pd = t.plannedDate;
        if (pd == null) continue;
        if (pd.isBefore(day) || !pd.isBefore(nextDay)) continue;
        // Skip untimed (00:00) tasks — they don't occupy a clock slot.
        if (pd.hour == 0 && pd.minute == 0) continue;
        final mins = (t.estimatedMinutes ?? 0) > 0 ? t.estimatedMinutes! : 30;
        blocks.add(
          BusyBlock(
            id: 'task:${t.id}',
            taskId: t.id,
            title: t.title,
            start: pd,
            end: pd.add(Duration(minutes: mins)),
            kind: BusyKind.task,
          ),
        );
      }

      // 2. Active Care Plan doses scheduled on this day (15 min quiet buffer).
      final logs =
          await (db.select(db.medicineLogTable)..where(
                (l) => l.dateStr.equals(dateStr) & l.isTaken.equals(false),
              ))
              .get();
      final meds = {
        for (final m in await db.select(db.medicineTable).get()) m.id: m,
      };
      for (final l in logs) {
        final med = meds[l.medicineId];
        if (med == null || !med.isActive) continue;
        final parts = l.timeSlot.split(':');
        if (parts.length < 2) continue;
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h == null || m == null) continue;
        final at = DateTime(day.year, day.month, day.day, h, m);
        blocks.add(
          BusyBlock(
            id: 'care:${l.id}',
            title: med.name,
            start: at,
            end: at.add(const Duration(minutes: 15)),
            kind: BusyKind.care,
          ),
        );
      }

      // 3. Standalone active Reminders on this day (15 min slot).
      final reminders = await (db.select(
        db.reminderTable,
      )..where((r) => r.isActive.equals(true))).get();
      for (final r in reminders) {
        if (r.linkedTaskId != null) continue;
        final at = r.scheduledAt;
        if (at.isBefore(day) || !at.isBefore(nextDay)) continue;
        blocks.add(
          BusyBlock(
            id: 'rem:${r.id}',
            title: r.title,
            start: at,
            end: at.add(const Duration(minutes: 15)),
            kind: BusyKind.reminder,
          ),
        );
      }

      return DayScheduleAnalysis.build(day: day, now: now, blocks: blocks);
    });
