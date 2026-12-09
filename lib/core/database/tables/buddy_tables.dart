import 'package:drift/drift.dart';

/// Something the person said they'd do ("call the bank tomorrow", "finish
/// chapter 3 tonight") that the buddy asks about later. Sync-ready per
/// CLAUDE.md §7: uuid key, timestamps and a soft-delete column.
@DataClassName('BuddyFollowUpRow')
class BuddyFollowUpTable extends Table {
  @override
  String get tableName => 'buddy_follow_ups';
  TextColumn get id => text()();

  /// In their words, short: "Call the bank".
  TextColumn get what => text()();

  /// When to ask how it went.
  DateTimeColumn get dueAt => dateTime()();

  /// The to-do it belongs to, when there is one.
  IntColumn get taskId => integer().nullable()();

  /// 'open', 'done', 'notYet' (moved on) or 'dropped'.
  TextColumn get status => text().withDefault(const Constant('open'))();

  /// What they said when asked ("did half"), if anything.
  TextColumn get answer => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A plan made with Buddy and added to the day: what it was, when it runs,
/// and the things it made (a receipt of task, reminder and routine ids), so
/// Home can show its progress and Things can mark its rows. Sync-ready per
/// CLAUDE.md §7.
@DataClassName('BuddyPlanRow')
class BuddyPlanTable extends Table {
  @override
  String get tableName => 'buddy_plans';
  TextColumn get id => text()();

  /// "Your evening", "Tomorrow".
  TextColumn get title => text()();

  /// The first and the end of the last timed item.
  DateTimeColumn get startsAt => dateTime()();
  DateTimeColumn get endsAt => dateTime()();

  /// The plan as added (JSON), for showing it again in Buddy.
  TextColumn get plan => text()();

  /// What adding it made (JSON: tasks, reminders, routines).
  TextColumn get receipt => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
