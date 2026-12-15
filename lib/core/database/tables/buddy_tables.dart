import 'package:drift/drift.dart';

/// Something the person said they'd do ("call the bank tomorrow", "finish
/// chapter 3 tonight") that the buddy asks about later. Sync-ready per
/// docs/PRODUCT.md §7: uuid key, timestamps and a soft-delete column.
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
/// docs/PRODUCT.md §7.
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

/// How one day went when it didn't go to plan: a rest day (fever, tired,
/// something came up) or "I'm on it". One row per day, kept so the calendar
/// remembers. Sync-ready per docs/PRODUCT.md §7.
@DataClassName('DayStateRow')
class DayStateTable extends Table {
  @override
  String get tableName => 'day_states';
  TextColumn get id => text()();

  /// Local midnight of the day it is about.
  DateTimeColumn get day => dateTime()();

  /// A `DayKind` name: fever, unwell, tired, busy, off or ok.
  TextColumn get kind => text()();

  /// What was moved off the day (JSON: tasks as id → original time, plans as
  /// plan id → step ids), so it can come back.
  TextColumn get moved => text().withDefault(const Constant('{}'))();

  /// When they said they feel better and started the day again.
  DateTimeColumn get endedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
