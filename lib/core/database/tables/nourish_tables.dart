import 'package:drift/drift.dart';

/// Recurring healthy nourishment habits (fruits, fresh juice, soaked nuts,
/// meals, herbal drinks). Sync-ready with uuid, timestamps & soft delete.
@DataClassName('NourishHabit')
class NourishHabitTable extends Table {
  @override
  String get tableName => 'nourish_habits';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text()();
  TextColumn get title => text().withLength(min: 1, max: 120)();

  /// One of: fruit, juice, nuts, meal, drink, greens.
  TextColumn get category => text().withDefault(const Constant('fruit'))();

  /// Serving / timing hint (e.g. "1 bowl seasonal", "No sugar").
  TextColumn get servingNote => text().withDefault(const Constant(''))();

  /// Scheduled time "HH:mm" (e.g. "07:30", "11:00", "16:30").
  TextColumn get timeSlot => text().withDefault(const Constant('11:00'))();

  /// Optional fluid contribution in mL (for juice, warm water, herbal tea,
  /// coconut water) that can automatically log into Water with cascade Undo.
  IntColumn get fluidMl => integer().nullable()();

  /// Days active as comma-separated weekday numbers "1,2,3,4,5,6,7"
  /// (DateTime.monday = 1 .. DateTime.sunday = 7).
  TextColumn get daysOfWeek =>
      text().withDefault(const Constant('1,2,3,4,5,6,7'))();

  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

/// Logged nourishment entries (linked to a [NourishHabitTable] or one-off
/// quick logs). Deleting a log cascades deletion of its linked Water entry.
@DataClassName('NourishLog')
class NourishLogTable extends Table {
  @override
  String get tableName => 'nourish_logs';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text()();
  IntColumn get habitId =>
      integer().nullable().references(NourishHabitTable, #id)();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  TextColumn get category => text().withDefault(const Constant('fruit'))();

  /// Local calendar day "YYYY-MM-DD".
  TextColumn get dateStr => text()();

  /// "done" or "skipped".
  TextColumn get status => text().withDefault(const Constant('done'))();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get fluidMl => integer().nullable()();
  IntColumn get linkedWaterLogId => integer().nullable()();
  DateTimeColumn get loggedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
