import 'package:drift/drift.dart';

/// A promise to yourself: "I promise to ___ for N days" (docs/PRODUCT.md §7:
/// uuid key, timestamps and a soft-delete column so sync can follow).
@DataClassName('PromiseRow')
class PromiseTable extends Table {
  @override
  String get tableName => 'promises';
  TextColumn get id => text()();
  TextColumn get title => text()();

  /// Optional "because …" the person can add later.
  TextColumn get why => text().nullable()();

  /// Local midnight of day 1.
  DateTimeColumn get startDay => dateTime()();

  /// 7, 21, 30, 66 … or null for an ongoing promise.
  IntColumn get lengthDays => integer().nullable()();

  /// Daily nudge, minutes after midnight (e.g. 1260 = 9 pm), or null.
  IntColumn get nudgeMinute => integer().nullable()();

  /// 'active', 'done' (ran its full length) or 'released' (ended early).
  TextColumn get status => text().withDefault(const Constant('active'))();

  /// daily (do it every day), avoid (stay clean of it), weekly (X times a
  /// week) or byTime (by a time each day). Null reads as daily.
  TextColumn get kind => text().nullable()();

  /// Times a week, for a weekly promise.
  IntColumn get target => integer().nullable()();

  /// Forgiven days per week (0–2); null keeps the default of one a week.
  IntColumn get gracePerWeek => integer().nullable()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One answer for one day: kept or missed.
@DataClassName('PromiseCheckInRow')
class PromiseCheckInTable extends Table {
  @override
  String get tableName => 'promise_check_ins';
  TextColumn get id => text()();
  TextColumn get promiseId => text()();

  /// Local midnight of the day answered.
  DateTimeColumn get day => dateTime()();

  /// 'kept' or 'missed'.
  TextColumn get result => text()();

  /// Why a day was missed (tired, busy, forgot, social, other), if given.
  TextColumn get reason => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {promiseId, day},
  ];
}
