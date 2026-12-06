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
