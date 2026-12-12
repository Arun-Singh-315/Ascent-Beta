import 'package:drift/drift.dart';
import 'task_table.dart';

/// Represents a scheduled reminder with local push notifications.
@DataClassName('Reminder')
class ReminderTable extends Table {
  @override
  String get tableName => 'reminders';

  IntColumn get id => integer().autoIncrement()();

  /// The text content/label of the reminder.
  TextColumn get title => text().withLength(min: 1, max: 300)();

  /// Optional FK to linked [TaskTable] for cascading cleanup and zero ghost notifications.
  IntColumn get linkedTaskId =>
      integer().nullable().references(TaskTable, #id)();

  /// Scheduled date & time for the reminder notification.
  DateTimeColumn get scheduledAt => dateTime()();

  /// Whether notification is active.
  /// Explicit opt-in; existing and new reminders remain quiet by default.
  BoolColumn get alarmEnabled => boolean().withDefault(const Constant(false))();

  BoolColumn get alertSyncPending => boolean().withDefault(const Constant(false))();

  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// How it repeats ("daily", "weekdays", "weekly:3", "monthly:10",
  /// "every:3"; see `reminder_repeat.dart`), or null for once.
  TextColumn get repeatRule => text().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
}
