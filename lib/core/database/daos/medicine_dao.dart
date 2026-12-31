part of '../app_database.dart';

@DriftAccessor(
  tables: [MedicineTable, MedicineLogTable, TaskTable, ReminderTable],
)
class MedicineDao extends DatabaseAccessor<AppDatabase>
    with _$MedicineDaoMixin {
  MedicineDao(super.db);

  /// Watch all active medicines ordered by creation time descending.
  Stream<List<Medicine>> watchActiveMedicines() {
    return (select(medicineTable)
          ..where((m) => m.isActive.equals(true))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]))
        .watch();
  }

  /// Watch all medicines (both active and completed).
  Stream<List<Medicine>> watchAllMedicines() {
    return (select(
      medicineTable,
    )..orderBy([(m) => OrderingTerm.desc(m.createdAt)])).watch();
  }

  /// Single fetch medicine by ID.
  Future<Medicine?> getMedicineById(int id) {
    return (select(
      medicineTable,
    )..where((m) => m.id.equals(id))).getSingleOrNull();
  }

  /// Insert a new medicine.
  Future<int> insertMedicine(MedicineTableCompanion entry) {
    return into(medicineTable).insert(entry);
  }

  /// Update an existing medicine (supports partial field updates).
  Future<bool> updateMedicine(MedicineTableCompanion entry) {
    if (entry.id.present) {
      return (update(medicineTable)..where((m) => m.id.equals(entry.id.value)))
          .write(entry)
          .then((count) => count > 0);
    }
    return update(medicineTable).replace(entry);
  }

  /// Watch today's medicine logs ordered by time slot.
  Stream<List<MedicineLog>> watchTodayMedicineLogs() {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return watchLogsForDate(todayStr);
  }

  /// Watch logs for a specific calendar date.
  Stream<List<MedicineLog>> watchLogsForDate(String dateStr) {
    return (select(medicineLogTable)
          ..where((l) => l.dateStr.equals(dateStr))
          ..orderBy([(l) => OrderingTerm.asc(l.timeSlot)]))
        .watch();
  }

  /// Watch all logs for a specific medicine across all days.
  Stream<List<MedicineLog>> watchLogsForMedicine(int medicineId) {
    return (select(medicineLogTable)
          ..where((l) => l.medicineId.equals(medicineId))
          ..orderBy([
            (l) => OrderingTerm.asc(l.dateStr),
            (l) => OrderingTerm.asc(l.timeSlot),
          ]))
        .watch();
  }

  /// Watch all medicine dose logs across all days, newest first.
  Stream<List<MedicineLog>> watchAllLogs() {
    return (select(medicineLogTable)..orderBy([
          (l) => OrderingTerm.desc(l.dateStr),
          (l) => OrderingTerm.desc(l.timeSlot),
        ]))
        .watch();
  }

  /// Doses not taken between [from] (inclusive) and [before] (exclusive),
  /// both `yyyy-MM-dd`, for medicines still being taken; oldest first.
  Stream<List<MedicineLog>> watchMissedLogs(String from, String before) {
    final q =
        select(medicineLogTable).join([
            innerJoin(
              medicineTable,
              medicineTable.id.equalsExp(medicineLogTable.medicineId),
            ),
          ])
          ..where(
            medicineLogTable.isTaken.equals(false) &
                medicineLogTable.dateStr.isBiggerOrEqualValue(from) &
                medicineLogTable.dateStr.isSmallerThanValue(before) &
                medicineTable.isActive.equals(true),
          )
          ..orderBy([
            OrderingTerm.asc(medicineLogTable.dateStr),
            OrderingTerm.asc(medicineLogTable.timeSlot),
          ]);
    return q.watch().map(
      (rows) => [for (final r in rows) r.readTable(medicineLogTable)],
    );
  }

  /// Insert a single medicine dose log.
  Future<int> insertMedicineLog(MedicineLogTableCompanion entry) {
    return into(medicineLogTable).insert(entry);
  }

  /// Mark or unmark a dose as taken, syncing with the linked Task in TaskTable.
  /// Guards refill stock so toggling a skipped dose back to open never adds
  /// phantom stock.
  Future<void> setDoseTaken(int logId, bool taken) => db.transaction(() async {
    final log = await (select(
      medicineLogTable,
    )..where((l) => l.id.equals(logId))).getSingleOrNull();
    if (log == null) throw StateError('This dose no longer exists');
    final wasActuallyTaken = log.isTaken && log.skipReason == null;
    if (wasActuallyTaken == taken && (taken || log.skipReason == null)) return;
    await (update(medicineLogTable)..where((l) => l.id.equals(logId))).write(
      MedicineLogTableCompanion(
        isTaken: Value(taken),
        takenAt: Value(taken ? DateTime.now() : null),
        snoozedUntil: const Value(null),
        skipReason: const Value(null),
      ),
    );
    // Refill tracking: only decrement when entering true taken state, and only
    // restore stock when leaving true taken state (never when un-skipping).
    if (wasActuallyTaken != taken) {
      final med = await (select(
        medicineTable,
      )..where((m) => m.id.equals(log.medicineId))).getSingleOrNull();
      final stock = med?.stockCount;
      if (med != null && stock != null) {
        final change = taken ? -med.unitsPerDose : med.unitsPerDose;
        await (update(medicineTable)..where((m) => m.id.equals(med.id))).write(
          MedicineTableCompanion(
            stockCount: Value((stock + change).clamp(0, 100000)),
          ),
        );
      }
    }
    if (log.linkedTaskId != null) {
      if (!await db.taskDao.syncCompletionFromMedicineDose(
        log.linkedTaskId!,
        completed: taken,
      )) {
        throw StateError('The linked dose task cannot be updated');
      }
    }
    await _syncDoseAlert(log, taken);
  });

  /// Atomically sets a dose to skipped without decrementing medicine stock
  /// (and restores stock if transitioning from true taken -> skipped).
  Future<void> setDoseSkipped(int logId, {required String reason}) =>
      db.transaction(() async {
        final log = await (select(
          medicineLogTable,
        )..where((l) => l.id.equals(logId))).getSingleOrNull();
        if (log == null) throw StateError('This dose no longer exists');
        final wasActuallyTaken = log.isTaken && log.skipReason == null;
        await (update(medicineLogTable)..where((l) => l.id.equals(logId)))
            .write(
              MedicineLogTableCompanion(
                isTaken: const Value(true),
                takenAt: Value(DateTime.now()),
                skipReason: Value(reason),
                snoozedUntil: const Value(null),
              ),
            );
        if (wasActuallyTaken) {
          final med = await (select(
            medicineTable,
          )..where((m) => m.id.equals(log.medicineId))).getSingleOrNull();
          final stock = med?.stockCount;
          if (med != null && stock != null) {
            await (update(medicineTable)..where((m) => m.id.equals(med.id)))
                .write(
                  MedicineTableCompanion(
                    stockCount: Value(
                      (stock + med.unitsPerDose).clamp(0, 100000),
                    ),
                  ),
                );
          }
          if (log.linkedTaskId != null) {
            await db.taskDao.syncCompletionFromMedicineDose(
              log.linkedTaskId!,
              completed: false,
            );
          }
        }
        await _syncDoseAlert(log, true);
      });

  /// Old doses still have a mirror reminder. Its alarm is replaced by the
  /// one read from the log, so the mirror only ever gets switched off.
  Future<void> _syncDoseAlert(MedicineLog log, bool taken) async {
    if (log.linkedReminderId == null) return;
    await (db.update(db.reminderTable)..where(
          (r) => r.id.equals(log.linkedReminderId!) & r.isActive.equals(true),
        ))
        .write(
          const ReminderTableCompanion(
            isActive: Value(false),
            alertSyncPending: Value(true),
          ),
        );
  }

  /// Sync dose status when task is updated from outside.
  Future<void> syncDoseFromTask(int taskId, bool completed) async {
    final log = await (select(
      medicineLogTable,
    )..where((l) => l.linkedTaskId.equals(taskId))).getSingleOrNull();
    if (log != null && log.isTaken != completed) {
      await (update(medicineLogTable)..where((l) => l.id.equals(log.id))).write(
        MedicineLogTableCompanion(
          isTaken: Value(completed),
          takenAt: Value(completed ? DateTime.now() : null),
        ),
      );
      await _syncDoseAlert(log, completed);
    }
  }

  /// Cascading Deletion (User Rule 8):
  /// Deleting a medicine cancels all scheduled notifications, deletes linked reminders,
  /// deletes linked tasks, deletes all medicine logs, and deletes the medicine record.
  Future<void> deleteMedicine(int id) => db.transaction(() async {
    final logs = await (select(
      medicineLogTable,
    )..where((l) => l.medicineId.equals(id))).get();
    await (delete(
      medicineLogTable,
    )..where((l) => l.medicineId.equals(id))).go();
    for (final log in logs) {
      if (log.linkedReminderId != null) {
        await db.reminderDao.deleteReminder(log.linkedReminderId!);
      }
      if (log.linkedTaskId != null) {
        await db.taskDao.deleteTask(log.linkedTaskId!);
      }
    }
    await (delete(medicineTable)..where((m) => m.id.equals(id))).go();
    await (db.delete(db.historyEventTable)..where(
          (e) =>
              (e.module.equals('medicines') & e.entityId.equals('$id')) |
              (e.module.equals('medicine_doses') &
                  e.entityId.isIn(logs.map((l) => '${l.id}'))) |
              (e.module.equals('tasks') &
                  e.entityId.isIn(
                    logs
                        .where((l) => l.linkedTaskId != null)
                        .map((l) => '${l.linkedTaskId}'),
                  )),
        ))
        .go();
  });
}
