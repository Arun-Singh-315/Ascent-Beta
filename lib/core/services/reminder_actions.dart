import 'package:drift/drift.dart';
import '../database/app_database.dart';
import '../reminders/reminder_repeat.dart';

/// The database transition used by Home, reminder dialogs and alarm receipts.
/// Device effects are retriable and never roll back a saved user action.
class ReminderActions {
  ReminderActions(this.db, {this.sync});
  final AppDatabase db;
  final Future<void> Function(int id)? sync;

  /// Done. A repeating reminder moves to its next time instead of ending.
  Future<Reminder?> complete(int id, {DateTime? now}) async {
    final row = await db.reminderDao.getReminderById(id);
    final next = row == null
        ? null
        : nextRepeat(row.repeatRule, row.scheduledAt, now ?? DateTime.now());
    if (row != null && row.isActive && next != null) {
      return _change(id, active: true, at: next);
    }
    return _change(id, active: false);
  }

  Future<Reminder?> snooze(int id, DateTime at) =>
      _change(id, active: true, at: at);

  Future<Reminder?> _change(
    int id, {
    required bool active,
    DateTime? at,
  }) async {
    final before = await db.transaction(() async {
      final row = await db.reminderDao.getReminderById(id);
      if (row == null || (!active && !row.isActive)) return null;
      await (db.update(db.reminderTable)..where((r) => r.id.equals(id))).write(
        ReminderTableCompanion(
          isActive: Value(active),
          scheduledAt: at == null ? const Value.absent() : Value(at),
          alertSyncPending: const Value(true),
        ),
      );
      return row;
    });
    if (before != null) await _sync(id);
    return before;
  }

  Future<void> delete(int id) async {
    await db.reminderDao.deleteReminder(id);
    await _sync(id);
  }

  Future<bool> restoreDeleted(Reminder row) async {
    final restored = await db.reminderDao.restoreDeletedReminder(row, const []);
    if (restored) await _sync(row.id);
    return restored;
  }

  /// Undo only our completion. A subsequent edit or snooze takes precedence.
  Future<bool> undoCompletion(Reminder before) async {
    // A repeating one moved on: it goes back to the time it was done at.
    if (parseRepeat(before.repeatRule) != null) {
      final count =
          await (db.update(
                db.reminderTable,
              )..where((r) => r.id.equals(before.id) & r.isActive.equals(true)))
              .write(
                ReminderTableCompanion(
                  scheduledAt: Value(before.scheduledAt),
                  alertSyncPending: const Value(true),
                ),
              );
      if (count == 1) await _sync(before.id);
      return count == 1;
    }
    final count = await db.transaction(() async {
      if (before.linkedTaskId != null) {
        final task = await db.taskDao.getTaskById(before.linkedTaskId!);
        if (task == null || task.actualCompletedDate != null) return 0;
      }
      return (db.update(db.reminderTable)..where(
            (r) =>
                r.id.equals(before.id) &
                r.createdAt.equals(before.createdAt) &
                r.isActive.equals(false) &
                r.scheduledAt.equals(before.scheduledAt) &
                r.title.equals(before.title) &
                r.alarmEnabled.equals(before.alarmEnabled) &
                (before.linkedTaskId == null
                    ? r.linkedTaskId.isNull()
                    : r.linkedTaskId.equals(before.linkedTaskId!)),
          ))
          .write(
            ReminderTableCompanion(
              isActive: Value(before.isActive),
              alertSyncPending: const Value(true),
            ),
          );
    });
    if (count == 1) await _sync(before.id);
    return count == 1;
  }

  Future<void> _sync(int id) async {
    try {
      await sync?.call(id);
    } catch (_) {
      // alertSyncPending (or the deletion receipt) retains the retry intent.
    }
  }
}

/// Repeating reminders whose time went by on an earlier day without being
/// done move to their next time (a missed one never sits there for good).
/// Returns how many moved.
Future<int> rollRepeatingReminders(AppDatabase db, DateTime now) async {
  final today = DateTime(now.year, now.month, now.day);
  final rows =
      await (db.select(db.reminderTable)..where(
            (r) =>
                r.isActive.equals(true) &
                r.repeatRule.isNotNull() &
                r.scheduledAt.isSmallerThanValue(today),
          ))
          .get();
  var moved = 0;
  for (final r in rows) {
    final next = nextRepeat(r.repeatRule, r.scheduledAt, now);
    if (next == null) continue;
    await (db.update(db.reminderTable)..where((x) => x.id.equals(r.id))).write(
      ReminderTableCompanion(
        scheduledAt: Value(next),
        alertSyncPending: const Value(true),
      ),
    );
    moved++;
  }
  return moved;
}
