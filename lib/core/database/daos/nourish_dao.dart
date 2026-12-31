part of '../app_database.dart';

@DriftAccessor(tables: [NourishHabitTable, NourishLogTable, WaterLogTable])
class NourishDao extends DatabaseAccessor<AppDatabase> with _$NourishDaoMixin {
  NourishDao(super.db);

  Stream<List<NourishHabit>> watchHabits() =>
      (select(nourishHabitTable)
            ..where((h) => h.deletedAt.isNull())
            ..orderBy([
              (h) => OrderingTerm.desc(h.isActive),
              (h) => OrderingTerm.asc(h.timeSlot),
              (h) => OrderingTerm.asc(h.id),
            ]))
          .watch();

  Stream<List<NourishLog>> watchLogsForDate(String dateStr) =>
      (select(nourishLogTable)
            ..where((l) => l.deletedAt.isNull() & l.dateStr.equals(dateStr))
            ..orderBy([(l) => OrderingTerm.desc(l.loggedAt)]))
          .watch();

  Stream<List<NourishLog>> watchAllLogs() =>
      (select(nourishLogTable)
            ..where((l) => l.deletedAt.isNull())
            ..orderBy([
              (l) => OrderingTerm.desc(l.dateStr),
              (l) => OrderingTerm.desc(l.loggedAt),
            ]))
          .watch();

  Future<int> saveHabit({
    int? id,
    required String title,
    required String category,
    String servingNote = '',
    String timeSlot = '11:00',
    int? fluidMl,
    String daysOfWeek = '1,2,3,4,5,6,7',
    bool isActive = true,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw ArgumentError('Give this habit a name.');
    final now = DateTime.now();
    if (id == null) {
      return into(nourishHabitTable).insert(
        NourishHabitTableCompanion.insert(
          uuid: newUuid(),
          title: cleanTitle,
          category: Value(category),
          servingNote: Value(servingNote.trim()),
          timeSlot: Value(timeSlot),
          fluidMl: Value(fluidMl != null && fluidMl > 0 ? fluidMl : null),
          daysOfWeek: Value(daysOfWeek),
          isActive: Value(isActive),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    }
    await (update(nourishHabitTable)..where((h) => h.id.equals(id))).write(
      NourishHabitTableCompanion(
        title: Value(cleanTitle),
        category: Value(category),
        servingNote: Value(servingNote.trim()),
        timeSlot: Value(timeSlot),
        fluidMl: Value(fluidMl != null && fluidMl > 0 ? fluidMl : null),
        daysOfWeek: Value(daysOfWeek),
        isActive: Value(isActive),
        updatedAt: Value(now),
      ),
    );
    return id;
  }

  Future<void> setHabitActive(int id, bool active) async {
    await (update(nourishHabitTable)..where((h) => h.id.equals(id))).write(
      NourishHabitTableCompanion(
        isActive: Value(active),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<Future<void> Function()> deleteHabitWithUndo(int id) async {
    final now = DateTime.now();
    await (update(nourishHabitTable)..where((h) => h.id.equals(id))).write(
      NourishHabitTableCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
    return () async {
      await (update(nourishHabitTable)..where((h) => h.id.equals(id))).write(
        NourishHabitTableCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(DateTime.now()),
        ),
      );
    };
  }

  /// Logs a habit or quick-add nourishment entry. When [fluidMl] > 0 and
  /// [logToWater] is true (and [status] == 'done'), adds a linked Water log
  /// atomically so deleting/undoing this entry cleans up Water too.
  Future<int> logEntry({
    int? habitId,
    required String title,
    required String category,
    String status = 'done',
    String note = '',
    int? fluidMl,
    bool logToWater = true,
    DateTime? at,
  }) => db.transaction(() async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw ArgumentError('Enter what you had.');
    final now = at ?? DateTime.now();
    final dayStr = DateFormat('yyyy-MM-dd').format(now);
    int? waterId;
    final ml = fluidMl != null && fluidMl > 0 ? fluidMl : null;
    if (status == 'done' && logToWater && ml != null) {
      final dateOnly = DateTime(now.year, now.month, now.day);
      waterId = await into(waterLogTable).insert(
        WaterLogTableCompanion.insert(
          amountMl: ml,
          timestamp: Value(now),
          date: dateOnly,
        ),
      );
    }
    return into(nourishLogTable).insert(
      NourishLogTableCompanion.insert(
        uuid: newUuid(),
        habitId: Value(habitId),
        title: cleanTitle,
        category: Value(category),
        dateStr: dayStr,
        status: Value(status),
        note: Value(note.trim()),
        fluidMl: Value(ml),
        linkedWaterLogId: Value(waterId),
        loggedAt: Value(now),
        createdAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  });

  /// Updates an existing log entry and keeps its linked Water entry in sync.
  Future<void> updateLog({
    required int id,
    required String title,
    required String category,
    required String status,
    String note = '',
    int? fluidMl,
  }) => db.transaction(() async {
    final existing = await (select(
      nourishLogTable,
    )..where((l) => l.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    final now = DateTime.now();
    final ml = fluidMl != null && fluidMl > 0 ? fluidMl : null;
    var waterId = existing.linkedWaterLogId;

    if (status != 'done' || ml == null) {
      if (waterId != null) {
        await (delete(waterLogTable)..where((w) => w.id.equals(waterId!))).go();
        waterId = null;
      }
    } else if (waterId != null) {
      await (update(waterLogTable)..where((w) => w.id.equals(waterId!))).write(
        WaterLogTableCompanion(amountMl: Value(ml)),
      );
    } else {
      final dateOnly = DateTime(
        existing.loggedAt.year,
        existing.loggedAt.month,
        existing.loggedAt.day,
      );
      waterId = await into(waterLogTable).insert(
        WaterLogTableCompanion.insert(
          amountMl: ml,
          timestamp: Value(existing.loggedAt),
          date: dateOnly,
        ),
      );
    }

    await (update(nourishLogTable)..where((l) => l.id.equals(id))).write(
      NourishLogTableCompanion(
        title: Value(title.trim()),
        category: Value(category),
        status: Value(status),
        note: Value(note.trim()),
        fluidMl: Value(ml),
        linkedWaterLogId: Value(waterId),
        updatedAt: Value(now),
      ),
    );
  });

  /// Deletes a nourishment log entry and cascades deletion of its linked
  /// Water log. Returns an Undo closure that restores both cleanly.
  Future<Future<void> Function()> deleteLogWithUndo(int id) async {
    late NourishLog row;
    WaterLog? waterRow;
    await db.transaction(() async {
      final found = await (select(
        nourishLogTable,
      )..where((l) => l.id.equals(id))).getSingleOrNull();
      if (found == null) throw StateError('Entry not found');
      row = found;
      if (found.linkedWaterLogId != null) {
        waterRow = await (select(
          waterLogTable,
        )..where((w) => w.id.equals(found.linkedWaterLogId!)))
            .getSingleOrNull();
        if (waterRow != null) {
          await (delete(waterLogTable)
                ..where((w) => w.id.equals(waterRow!.id)))
              .go();
        }
      }
      final now = DateTime.now();
      await (update(nourishLogTable)..where((l) => l.id.equals(id))).write(
        NourishLogTableCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    });
    return () => db.transaction(() async {
      int? restoredWaterId;
      if (waterRow != null) {
        restoredWaterId = await into(waterLogTable).insert(
          WaterLogTableCompanion.insert(
            amountMl: waterRow!.amountMl,
            timestamp: Value(waterRow!.timestamp),
            date: waterRow!.date,
          ),
        );
      }
      await (update(nourishLogTable)..where((l) => l.id.equals(row.id))).write(
        NourishLogTableCompanion(
          deletedAt: const Value(null),
          linkedWaterLogId: Value(restoredWaterId ?? row.linkedWaterLogId),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }
}
