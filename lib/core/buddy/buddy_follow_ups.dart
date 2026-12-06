import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/uuid.dart';

/// How a follow-up ended.
enum FollowUpStatus { open, done, notYet, dropped }

/// The one write path for buddy follow-ups (CLAUDE.md §2.10, §7).
class BuddyFollowUps {
  BuddyFollowUps(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;

  $BuddyFollowUpTableTable get _t => db.buddyFollowUpTable;

  Future<BuddyFollowUpRow> add(
    String text,
    DateTime dueAt, {
    int? taskId,
  }) async {
    final now = clock();
    final row = BuddyFollowUpRow(
      id: newUuid(),
      what: text.trim(),
      dueAt: dueAt,
      taskId: taskId,
      status: FollowUpStatus.open.name,
      createdAt: now,
      updatedAt: now,
    );
    await db.into(_t).insert(row);
    return row;
  }

  /// Open follow-ups, earliest first. [dueBy] keeps only those due by then.
  Future<List<BuddyFollowUpRow>> open({DateTime? dueBy}) =>
      (db.select(_t)
            ..where(
              (f) =>
                  f.deletedAt.isNull() &
                  f.status.equals(FollowUpStatus.open.name) &
                  (dueBy == null
                      ? const Constant(true)
                      : f.dueAt.isSmallerOrEqualValue(dueBy)),
            )
            ..orderBy([(f) => OrderingTerm.asc(f.dueAt)]))
          .get();

  Stream<List<BuddyFollowUpRow>> watchOpen() =>
      (db.select(_t)
            ..where(
              (f) =>
                  f.deletedAt.isNull() &
                  f.status.equals(FollowUpStatus.open.name),
            )
            ..orderBy([(f) => OrderingTerm.asc(f.dueAt)]))
          .watch();

  /// Records how it went. Returns the row as it was, for Undo.
  Future<BuddyFollowUpRow?> answer(
    String id,
    FollowUpStatus status, {
    String? note,
    DateTime? askAgainAt,
  }) async {
    final before = await (db.select(
      _t,
    )..where((f) => f.id.equals(id))).getSingleOrNull();
    if (before == null) return null;
    // "Not yet" with a new time stays open and asks again then.
    final again = status == FollowUpStatus.notYet && askAgainAt != null;
    await (db.update(_t)..where((f) => f.id.equals(id))).write(
      BuddyFollowUpTableCompanion(
        status: Value(again ? FollowUpStatus.open.name : status.name),
        dueAt: again ? Value(askAgainAt) : const Value.absent(),
        answer: Value(note?.trim().isEmpty ?? true ? before.answer : note),
        updatedAt: Value(clock()),
      ),
    );
    return before;
  }

  /// Puts a row back exactly as it was (Undo).
  Future<void> restore(BuddyFollowUpRow row) =>
      db.into(_t).insertOnConflictUpdate(row.copyWith(updatedAt: clock()));

  Future<void> remove(String id) =>
      (db.update(_t)..where((f) => f.id.equals(id))).write(
        BuddyFollowUpTableCompanion(
          deletedAt: Value(clock()),
          updatedAt: Value(clock()),
        ),
      );

  /// A to-do was deleted: its follow-ups go too (no orphans, §2.10).
  Future<void> removeForTask(int taskId) =>
      (db.update(_t)..where((f) => f.taskId.equals(taskId))).write(
        BuddyFollowUpTableCompanion(
          deletedAt: Value(clock()),
          updatedAt: Value(clock()),
        ),
      );
}
